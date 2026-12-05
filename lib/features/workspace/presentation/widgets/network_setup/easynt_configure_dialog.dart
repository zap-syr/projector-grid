import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/easynt_service.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_configure_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_packets.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/log_event.dart';
import '../../providers/easynt_service_provider.dart';
import '../../providers/event_log_provider.dart';
import '../common/dialog_parts.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'account_pill.dart';
import 'configure_text_field.dart';
import 'current_login_card.dart';
import 'field_visits.dart';
import 'network_settings_row.dart';
import 'new_account_fields.dart';
import 'press_lock.dart';
import 'stable_size.dart';

/// What Configure projector hands back when it closes after a SET went out.
/// A dialog closed without one returns null: nothing changed.
class EasyntConfigureResult {
  /// The SET was applied and the unit's fresh reply was seen: its row is
  /// replaced by [device]. [account] is the new login when the unit confirmed
  /// one (kept in memory by Projector Network Setup for Add selected);
  /// [accountUncertain] when one was sent and not confirmed.
  const EasyntConfigureResult.updated(
    EasyntDevice this.device, {
    this.account,
    this.accountUncertain = false,
  }) : rescan = false;

  /// The SET was applied but the unit was not seen again: scan again.
  const EasyntConfigureResult.rescan({this.accountUncertain = false})
    : device = null,
      account = null,
      rescan = true;

  final EasyntDevice? device;
  final bool rescan;

  /// The login the unit now has, set by this dialog and confirmed by the
  /// unit's own reply; null when none was sent or it was not confirmed.
  final EasyntAccount? account;

  /// A new login went out and the unit did not confirm it: whatever login was
  /// remembered for the unit may no longer be right.
  final bool accountUncertain;
}

/// Tools, Projector Network Setup, a row's pencil: renames one unit and sets
/// or changes its login. The only write path of the network setup; the SET
/// goes out when Configure is pressed, once, and never retries on its own.
class EasyntConfigureDialog extends ConsumerStatefulWidget {
  const EasyntConfigureDialog({
    super.key,
    required this.device,
    required this.interfaceAddress,
  });

  final EasyntDevice device;

  /// The address of the interface the unit was found on; the SET goes out
  /// through it, to the unit's MAC.
  final String interfaceAddress;

  /// Opens the dialog. The barrier stays dismissible: a route whose barrier
  /// is not drops Escape too once a mouse click moved focus off the dialog.
  /// The dialog itself ignores a barrier click right after it opened.
  static Future<EasyntConfigureResult?> show(
    BuildContext context, {
    required EasyntDevice device,
    required String interfaceAddress,
  }) => showDialog<EasyntConfigureResult>(
    context: context,
    builder: (_) => EasyntConfigureDialog(
      device: device,
      interfaceAddress: interfaceAddress,
    ),
  );

  @override
  ConsumerState<EasyntConfigureDialog> createState() =>
      _EasyntConfigureDialogState();
}

enum _Phase {
  idle,

  /// The SET is out and its answer is awaited: nothing may close the dialog.
  sending,

  /// Applied; looking for the unit's fresh reply.
  verifying,

  /// Finished with a message that stays; only Close is left.
  done,
}

enum _Tone { info, warning, error }

class _Notice {
  const _Notice(this.text, this.tone, {this.busy = false});

  final String text;
  final _Tone tone;

  /// A spinner takes the icon's place.
  final bool busy;
}

class _EasyntConfigureDialogState extends ConsumerState<EasyntConfigureDialog> {
  /// The unit misses discovery for a few seconds after a write, so the check
  /// asks again a few times before giving up.
  static const _verifyRounds = 4;
  static const _verifyWait = Duration(seconds: 3);

  /// The footer holds two lines of message (the footer is then as tall as
  /// any other), so a long one is cut and never changes the dialog's height.
  static const _messageLines = 2;
  static const _messageHeight = DialogFooter.heightWithButton - 21;

  late final _name = TextEditingController(text: _device.name);
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _currentLogin = TextEditingController();
  final _currentPassword = TextEditingController();

  /// The fields' focus and which of them were visited, by the names the
  /// messages use.
  late final FieldVisits _visits;

  Map<String, FocusNode> get _focus => _visits.focus;

  /// The field that had focus when the SET went out; it is disabled for the
  /// wait, so focus goes back to it when the dialog is usable again.
  FocusNode? _focusBeforeSend;

  var _phase = _Phase.idle;
  _Notice? _notice;

  /// A SET went out and its outcome does not say it was refused (no answer,
  /// or an unknown code): the unit may have changed, so closing asks the list
  /// to scan again.
  var _maybeApplied = false;

  /// The SET that went out carried a new login. Only said to the list behind,
  /// which keeps a confirmed login in memory for Add selected.
  var _accountSent = false;

  /// Locked for the double-click interval after a press and after its
  /// outcome: a refusal can arrive within milliseconds, and a second click of
  /// the same double click must not send again.
  final _pressLock = PressLock();

  /// Locked for the double-click interval after the dialog opened: the second
  /// click of a double click on the pencil lands on this dialog's barrier,
  /// and must not close a dialog that is meant to hold typed credentials.
  final _openLock = PressLock(locked: true);

  @override
  void initState() {
    super.initState();
    _visits = FieldVisits(
      fields: const [
        'name',
        'login',
        'password',
        'currentLogin',
        'currentPassword',
      ],
      isActive: () => _phase == _Phase.idle,
      onChanged: () => setState(() {}),
    );
  }

  /// What Close returns once [_phase] is [_Phase.done].
  EasyntConfigureResult? _doneResult;

  StreamSubscription<EasyntDevice>? _roundSub;
  Completer<EasyntDevice?>? _round;

  EasyntDevice get _device => widget.device;
  bool get _setUp => _device.accountStatus == EasyntAccountStatus.setUp;

  EasyntConfigureCheck get _check => checkEasyntConfigure(
    setUp: _setUp,
    currentName: _device.name,
    name: _name.text,
    login: _login.text,
    password: _password.text,
    currentLogin: _currentLogin.text,
    currentPassword: _currentPassword.text,
  );

  @override
  void dispose() {
    _visits.dispose();
    _openLock.dispose();
    _pressLock.dispose();
    _roundSub?.cancel();
    final round = _round;
    if (round != null && !round.isCompleted) round.complete(null);
    _name.dispose();
    _login.dispose();
    _password.dispose();
    _currentLogin.dispose();
    _currentPassword.dispose();
    super.dispose();
  }

  void _edited(String field) => setState(() => _visits.edited(field));

  /// What Close hands back right now.
  EasyntConfigureResult? get _closeResult => switch (_phase) {
    _Phase.verifying => EasyntConfigureResult.rescan(
      accountUncertain: _accountSent,
    ),
    _Phase.done => _doneResult,
    _Phase.idle =>
      _maybeApplied
          ? EasyntConfigureResult.rescan(accountUncertain: _accountSent)
          : null,
    _Phase.sending => null,
  };

  /// Escape or a click on the barrier.
  void _onPopRequest() {
    if (_openLock.locked) return;
    _close();
  }

  void _close() {
    // The packet cannot be recalled and its answer is a few seconds away.
    if (_phase == _Phase.sending) return;
    Navigator.of(context).pop(_closeResult);
  }

  Future<void> _configure() async {
    // The phase flips before the first await, so a second press while the
    // button has not repainted yet finds the SET already out.
    if (_phase != _Phase.idle || _pressLock.locked) return;
    final check = _check;
    if (!check.canConfigure) {
      setState(() => _visits.attempted = true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToFirstMessage(),
      );
      return;
    }
    _pressLock.lock();
    _focusBeforeSend = _visits.focused;
    _accountSent = check.newAccount != null;
    setState(() {
      _phase = _Phase.sending;
      _notice = const _Notice(
        'Sending to the projector',
        _Tone.info,
        busy: true,
      );
    });
    final EasyntSetAttempt attempt;
    try {
      attempt = await ref
          .read(easyntServiceProvider)
          .set(
            interfaceAddress: widget.interfaceAddress,
            mac: _device.mac,
            currentAccount: check.currentAccount,
            newAccount: check.newAccount,
            newName: check.newName,
          );
    } catch (e, stack) {
      _thrown(check, e);
      // A SET is known to end in these three; anything else is a bug the
      // dialog survives (it is usable again) but the app's error handler must
      // still record.
      if (e is! SocketException &&
          e is! UnsupportedError &&
          e is! ArgumentError) {
        Error.throwWithStackTrace(e, stack);
      }
      return;
    }
    if (!mounted) return;
    _pressLock.lock();

    if (attempt.status == EasyntSetStatus.applied) {
      _log(LogSeverity.success, check, 'applied');
      unawaited(_verify(check));
      return;
    }
    final text = easyntSetOutcomeMessage(
      attempt,
      setUp: _setUp,
      accountSent: check.newAccount != null,
    );
    _log(
      attempt.status == EasyntSetStatus.noAck
          ? LogSeverity.warning
          : LogSeverity.error,
      check,
      text,
    );
    // Nobody can set the unit from this dialog any more once it has an
    // account: only Close is left, and it asks for a new scan.
    final nowSetUp = attempt.status == EasyntSetStatus.accountNowSetUp;
    setState(() {
      if (attempt.status == EasyntSetStatus.noAck ||
          attempt.status == EasyntSetStatus.unknownCode) {
        _maybeApplied = true;
      }
      _phase = nowSetUp ? _Phase.done : _Phase.idle;
      if (nowSetUp) _doneResult = const EasyntConfigureResult.rescan();
      // No answer is uncertain, not a refusal: it may have worked.
      _notice = _Notice(
        text,
        attempt.status == EasyntSetStatus.noAck ? _Tone.warning : _Tone.error,
      );
    });
    if (!nowSetUp) _refocus();
  }

  /// Gives focus back to the field the SET took it from, once it is enabled
  /// again.
  void _refocus() {
    final node = _focusBeforeSend;
    _focusBeforeSend = null;
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _phase == _Phase.idle) node.requestFocus();
    });
  }

  /// After an attempt that shows messages: the first field with one, in the
  /// order the fields are on screen, is brought into view.
  void _scrollToFirstMessage() {
    if (!mounted) return;
    final check = _check;
    final fields = [
      if (_setUp) ...[
        ('currentLogin', check.currentLoginError, _currentLogin),
        ('currentPassword', check.currentPasswordError, _currentPassword),
      ],
      ('name', check.nameError, _name),
      ('login', check.loginError, _login),
      ('password', check.passwordError, _password),
    ];
    for (final (field, error, controller) in fields) {
      if (!_visits.messageShows(field, error, controller)) continue;
      _visits.scrollIntoView(field);
      return;
    }
  }

  void _thrown(EasyntConfigureCheck check, Object error) {
    if (!mounted) return;
    _pressLock.lock();
    final text = easyntThrownMessage(error);
    _log(LogSeverity.error, check, text);
    setState(() {
      _phase = _Phase.idle;
      _notice = _Notice(text, _Tone.error);
    });
    _refocus();
  }

  /// One entry per SET outcome: which unit, what was asked for and how it
  /// ended. The login and password never reach it.
  void _log(LogSeverity severity, EasyntConfigureCheck check, String result) {
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: severity,
            type: LogEventType.command,
            message: easyntConfigureLogText(
              device: _device,
              newName: check.newName,
              accountSent: check.newAccount != null,
              wasSetUp: _setUp,
              result: result,
            ),
            projectorIp: _device.ipAddress,
            projectorName: _device.model,
          ),
        );
  }

  /// The unit's own answer says the SET went in; its next reply says what it
  /// now shows. The reply is what the row gets, so nothing is claimed beyond
  /// it.
  Future<void> _verify(EasyntConfigureCheck check) async {
    setState(() {
      _phase = _Phase.verifying;
      _notice = const _Notice(
        'Applied. Checking the projector',
        _Tone.info,
        busy: true,
      );
    });
    final service = ref.read(easyntServiceProvider);
    for (var round = 0; round < _verifyRounds; round++) {
      final fresh = await _findOnce(service);
      if (!mounted) return;
      if (fresh == null) continue;
      final still = easyntStillReports(
        fresh,
        requestedName: check.newName,
        accountSent: check.newAccount != null,
        wasSetUp: _setUp,
      );
      if (still == null) {
        Navigator.of(
          context,
        ).pop(EasyntConfigureResult.updated(fresh, account: check.newAccount));
        return;
      }
      setState(() {
        _phase = _Phase.done;
        _doneResult = EasyntConfigureResult.updated(
          fresh,
          accountUncertain: check.newAccount != null,
        );
        _notice = _Notice(easyntMismatchMessage(still), _Tone.error);
      });
      return;
    }
    setState(() {
      _phase = _Phase.done;
      _doneResult = EasyntConfigureResult.rescan(
        accountUncertain: check.newAccount != null,
      );
      _notice = const _Notice(kEasyntNotSeenMessage, _Tone.warning);
    });
  }

  /// One discovery round: the first reply with the unit's MAC, or null when
  /// the round ends without it.
  Future<EasyntDevice?> _findOnce(EasyntService service) {
    final round = _round = Completer<EasyntDevice?>();
    void finish(EasyntDevice? device) {
      if (!round.isCompleted) round.complete(device);
      _roundSub?.cancel();
    }

    _roundSub = service
        .discover(interfaceAddress: widget.interfaceAddress, wait: _verifyWait)
        .listen(
          (d) {
            if (d.mac.toUpperCase() == _device.mac.toUpperCase()) finish(d);
          },
          onError: (Object _) => finish(null),
          onDone: () => finish(null),
        );
    return round.future;
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          key: const ValueKey('easynt-configure-dialog'),
          width: math.min(560, constraints.maxWidth),
          height: math.min(650, constraints.maxHeight),
          // Escape and a click on the barrier end here, whatever has focus
          // (with a mouse, focus is on the route's scope, above this
          // widget): every such pop is held back and decided in
          // [_onPopRequest]. The title bar cross and Cancel call [_close]
          // directly.
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              // A direct pop (the cross, Cancel, a finished check) reports
              // too, already done.
              if (!didPop) _onPopRequest();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogTitleBar(
                  icon: _setUp ? Icons.tune : Icons.key_outlined,
                  title: 'Configure projector',
                  onClose: _close,
                ),
                Expanded(
                  child: DialogScrollBody(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                    child: _body(context, check),
                  ),
                ),
                _footer(context, check),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The fields are disabled for the SET, the check and once finished.
  bool get _enabled => _phase == _Phase.idle;

  Widget _body(BuildContext context, EasyntConfigureCheck check) {
    final nameError = _visits.shown('name', check.nameError, _name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _IdentityCard(device: _device),
        // A set-up unit is authenticated first: its login right under the
        // unit, so the dialog opens at the top with the field that has focus
        // in view, and Tab goes on from there to the changes.
        if (_setUp) ...[
          const SizedBox(height: 16),
          CurrentLoginCard(
            subtitle: 'The login this projector uses now',
            login: _currentLogin,
            password: _currentPassword,
            loginFocus: _focus['currentLogin']!,
            passwordFocus: _focus['currentPassword']!,
            loginError: _visits.shown(
              'currentLogin',
              check.currentLoginError,
              _currentLogin,
            ),
            passwordError: _visits.shown(
              'currentPassword',
              check.currentPasswordError,
              _currentPassword,
            ),
            enabled: _enabled,
            onEdited: _edited,
            onSubmitted: _configure,
          ),
        ],
        if (!_setUp) ...[const SizedBox(height: 16), const _NoAccountHint()],
        const SizedBox(height: 16),
        LabeledField(
          label: 'New name',
          error: nameError != null,
          // The rule stands in the reserved line until a message replaces it.
          help: FieldHelp(
            nameError ?? easyntNameHelp(_device.name),
            tone: nameError == null ? FieldHelpTone.muted : FieldHelpTone.error,
          ),
          child: ConfigureTextField(
            fieldKey: const ValueKey('configure-name'),
            controller: _name,
            focusNode: _focus['name']!,
            enabled: _enabled,
            hasError: nameError != null,
            onChanged: () => _edited('name'),
            onSubmitted: _configure,
          ),
        ),
        const SizedBox(height: 16),
        NewAccountFields(
          login: _login,
          password: _password,
          loginFocus: _focus['login']!,
          passwordFocus: _focus['password']!,
          loginError: _visits.shown('login', check.loginError, _login),
          passwordError: _visits.shown(
            'password',
            check.passwordError,
            _password,
          ),
          help: _setUp
              ? 'Leave both empty to keep the current login.'
              : 'The projector will require this login for NTCONTROL '
                    'afterwards.',
          enabled: _enabled,
          autofocusLogin: !_setUp,
          onEdited: _edited,
          onSubmitted: _configure,
        ),
        const SizedBox(height: 16),
        const NetworkSettingsRow(
          title: 'Network settings',
          subtitle: 'IP address, subnet, gateway, DNS',
          switchKey: ValueKey('configure-network-switch'),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context, EasyntConfigureCheck check) {
    final done = _phase == _Phase.done;
    // The footer is as tall with the lock line as with a failure.
    return DialogFooter(
      minHeight: DialogFooter.heightWithButton,
      message: _message(context),
      actions: [
        // Cancel may go; nothing else moves, so Close is the primary
        // button's own rect. Once the change is applied nothing is left to
        // cancel: the button closes and scans again, and says so.
        if (!done)
          StableSize(
            widest: const TextButton(onPressed: null, child: Text('Cancel')),
            child: TextButton(
              key: const ValueKey('configure-cancel'),
              onPressed: _phase == _Phase.sending ? null : _close,
              child: Text(_phase == _Phase.verifying ? 'Close' : 'Cancel'),
            ),
          ),
        StableSize(
          // `Configuring` is the longest of Configure, Configuring and
          // Close: the button keeps its width.
          widest: FilledButton(
            style: _noFade,
            onPressed: null,
            child: const Text('Configuring'),
          ),
          child: done
              ? FilledButton(
                  key: const ValueKey('configure-close'),
                  style: _noFade,
                  onPressed: _close,
                  child: const Text('Close'),
                )
              : FilledButton(
                  key: const ValueKey('configure-submit'),
                  style: _noFade,
                  onPressed: _phase == _Phase.idle && check.canConfigure
                      ? _configure
                      : null,
                  child: Text(
                    _phase == _Phase.idle ? 'Configure' : 'Configuring',
                  ),
                ),
        ),
      ],
    );
  }

  /// No colour fade when the button turns on or off while typing: a colour
  /// that animates is a flash.
  static const _noFade = ButtonStyle(animationDuration: Duration.zero);

  Widget _message(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final notice = _notice;
    final tone = notice?.tone ?? _Tone.info;
    final color = switch (tone) {
      _Tone.info => t.secondary,
      _Tone.warning => AppStatusColors.of(context).warning,
      _Tone.error => cs.error,
    };
    final Widget icon;
    if (notice?.busy ?? false) {
      // The spinner sits in the icon's 16 px box, so the text keeps its place.
      icon = SizedBox.square(
        dimension: 16,
        child: Center(
          child: SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
        ),
      );
    } else {
      icon = Icon(
        switch ((notice, tone)) {
          (null, _) => Icons.lock_outline,
          (_, _Tone.error) => Icons.error_outline,
          (_, _Tone.warning) => Icons.warning_amber_rounded,
          _ => Icons.info_outline,
        },
        size: 16,
        color: color,
      );
    }
    final text =
        notice?.text ??
        (_setUp
            ? 'Current login authenticates the change'
            : 'Sent to the projector over the network');
    final style = t.description.copyWith(color: color);
    return SizedBox(
      key: const ValueKey('configure-message'),
      height: _messageHeight,
      child: Row(
        children: [
          icon,
          const SizedBox(width: 8),
          Expanded(
            // A message cut at two lines gives its full text in a tooltip.
            child: LayoutBuilder(
              builder: (context, box) {
                final painter = TextPainter(
                  text: TextSpan(
                    text: text,
                    style: DefaultTextStyle.of(context).style.merge(style),
                  ),
                  maxLines: _messageLines,
                  textDirection: Directionality.of(context),
                )..layout(maxWidth: box.maxWidth);
                final cut = painter.didExceedMaxLines;
                painter.dispose();
                return CustomTooltip(
                  message: text,
                  maxWidth: 420,
                  enabled: cut,
                  child: Text(
                    text,
                    maxLines: _messageLines,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The unit being configured: model, its IP and MAC, and its account state.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.device});

  final EasyntDevice device;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return DialogCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const DialogIconTile(Icons.videocam_outlined, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.cardTitle,
                ),
                Text(
                  '${device.ipAddress ?? '-'}  ${formatMac(device.mac)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.monoSmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AccountPill(device: device),
        ],
      ),
    );
  }
}

/// Said once on a unit that has no account: why a login is asked for.
class _NoAccountHint extends StatelessWidget {
  const _NoAccountHint();

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    // Information, not state: a neutral fill, like the notice strip of the
    // list behind it.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline, size: 16, color: t.secondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'This projector has no account after a reset. Set a login and '
              'password so network control is protected.',
              style: t.description.copyWith(color: t.primary, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
