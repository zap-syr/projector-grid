import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/easynt_service.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_configure_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_network_rules.dart';
import '../../../domain/easynt_packets.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/log_event.dart';
import '../../providers/easynt_service_provider.dart';
import '../../providers/event_log_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'account_pill.dart';
import 'activation_key_guard.dart';
import 'configure_text_field.dart';
import 'current_login_card.dart';
import 'easynt_network_section.dart';
import 'field_message_popover.dart';
import 'field_visits.dart';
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

/// Tools, Projector Network Setup, a row's pencil: renames one unit, sets or
/// changes its login and, when asked, its network settings, all in one SET.
/// The only write path of the network setup; the SET goes out when Configure
/// is pressed, once, and never retries on its own.
class EasyntConfigureDialog extends ConsumerStatefulWidget {
  const EasyntConfigureDialog({
    super.key,
    required this.device,
    required this.interfaceAddress,
    this.foundUnits = const [],
  });

  final EasyntDevice device;

  /// The address of the interface the unit was found on; the SET goes out
  /// through it, to the unit's MAC.
  final String interfaceAddress;

  /// Every unit the scan found, to warn about an address another one has.
  final List<EasyntDevice> foundUnits;

  /// Opens the dialog. The barrier stays dismissible: a route whose barrier
  /// is not drops Escape too once a mouse click moved focus off the dialog.
  /// The dialog itself ignores a barrier click right after it opened.
  static Future<EasyntConfigureResult?> show(
    BuildContext context, {
    required EasyntDevice device,
    required String interfaceAddress,
    List<EasyntDevice> foundUnits = const [],
  }) => showDialog<EasyntConfigureResult>(
    context: context,
    builder: (_) => EasyntConfigureDialog(
      device: device,
      interfaceAddress: interfaceAddress,
      foundUnits: foundUnits,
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

enum _Tone { info, success, warning, error }

class _Notice {
  const _Notice(this.text, this.tone, {this.busy = false});

  final String text;
  final _Tone tone;

  /// A spinner takes the icon's place.
  final bool busy;
}

class _EasyntConfigureDialogState extends ConsumerState<EasyntConfigureDialog> {
  /// The unit misses discovery for a few seconds after a write, and may answer
  /// from its old state for a moment, so the check asks again every
  /// [_verifyWait] until [_verifyWindow] has passed (the unit gets one last
  /// look at the deadline). Time bounds it, not the number of replies: a
  /// unit that answers at once with its old state would otherwise use every
  /// round up in a fraction of a second.
  static const _verifyWait = Duration(seconds: 3);
  static const _verifyWindow = Duration(seconds: 12);

  /// The footer holds two lines of message (the footer is then as tall as
  /// any other), so a long one is cut and never changes the dialog's height.
  static const _messageLines = 2;
  static const _messageHeight = DialogFooter.heightWithButton - 21;

  late final _name = TextEditingController(text: _device.name);
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _currentLogin = TextEditingController();
  final _currentPassword = TextEditingController();

  /// The network fields, prefilled from the unit's own reply (empty for a
  /// field it has not set).
  late final Map<EasyntNetworkField, TextEditingController> _net = {
    EasyntNetworkField.ip: TextEditingController(
      text: _prefill(_device.ipAddress),
    ),
    EasyntNetworkField.mask: TextEditingController(
      text: _prefill(_device.subnetMask),
    ),
    EasyntNetworkField.gateway: TextEditingController(
      text: _prefill(_device.gateway),
    ),
    EasyntNetworkField.dns1: TextEditingController(
      text: _prefill(_device.dns1),
    ),
    EasyntNetworkField.dns2: TextEditingController(
      text: _prefill(_device.dns2),
    ),
  };

  /// `Network settings` is on: the section is open and its values are sent.
  /// Off by default, and while off nothing about the network goes out.
  var _networkOn = false;

  /// `Use DHCP`, starting as the unit reports it.
  late var _dhcp = _device.dhcp;

  final _networkKey = GlobalKey();

  /// The summary cell under the network fields, scrolled into view when a
  /// click on the disabled Configure shows what is wrong.
  final _summaryKey = GlobalKey();

  /// The dialog's own box, to tell a press on the barrier from one inside.
  final _boxKey = GlobalKey();

  /// Which field's message popover is open (Esc closes it first).
  final _popovers = FieldMessageController();

  /// An unset address (NUL in the reply, or all zeros) is an empty field.
  static String _prefill(String? address) =>
      address == null || address == '0.0.0.0' ? '' : address;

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

  /// The network change the unit answered OK to, until the check has seen it
  /// or its outcome is in the event log.
  EasyntNetworkChange? _pendingNet;

  /// The dialog was closed (or is closing): the check must not touch
  /// anything any more.
  var _closed = false;

  /// What the check waits on (its deadline and the pause between asks); all
  /// cancelled when the dialog goes.
  final _timers = <Timer>{};

  /// Close takes the focus once a result stays open, so Enter closes and Tab
  /// starts from there.
  final _closeFocus = FocusNode();

  /// A held Enter or Space (the one that pressed Configure) must not press
  /// the Close that takes the focus while it is still down.
  final _keyGuard = ActivationKeyGuard();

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
      fields: [
        'name',
        'login',
        'password',
        'currentLogin',
        'currentPassword',
        for (final f in EasyntNetworkField.values) f.name,
      ],
      // The pop hands the focus back to the window behind: that is not the
      // user leaving a field, and a message would flash while the dialog goes.
      isActive: () => _phase == _Phase.idle && !_closed,
      onChanged: () => setState(() {}),
    );
    _keyGuard.attach();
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

  EasyntNetworkInput get _netInput => EasyntNetworkInput(
    dhcp: _dhcp,
    ip: _net[EasyntNetworkField.ip]!.text,
    mask: _net[EasyntNetworkField.mask]!.text,
    gateway: _net[EasyntNetworkField.gateway]!.text,
    dns1: _net[EasyntNetworkField.dns1]!.text,
    dns2: _net[EasyntNetworkField.dns2]!.text,
  );

  /// The problems of the network fields; nothing while the section is off.
  EasyntNetworkCheck get _netCheck => _networkOn
      ? checkEasyntNetwork(
          _netInput,
          EasyntNetworkContext(
            device: _device,
            interfaceAddress: widget.interfaceAddress,
            foundUnits: widget.foundUnits,
            // Read, not watched: the dialog is modal, and a card moving
            // under it would only rebuild on every telemetry tick.
            projectIps: [
              for (final n in ref.read(workspaceProvider)) n.ipAddress,
            ],
          ),
        )
      : const EasyntNetworkCheck();

  /// What the SET carries for the network: null while the section is off,
  /// invalid, or asks for what the unit already has.
  EasyntNetworkChange? get _netChange {
    if (!_networkOn || !_netCheck.valid) return null;
    final change = easyntNetworkChange(_netInput);
    return easyntNetworkDiffers(change, _device) ? change : null;
  }

  /// Whether Configure may send: every field in order, and something to
  /// send (the network counts as one when it differs from the unit's).
  bool _canSend(EasyntConfigureCheck check) =>
      check.valid && _netCheck.valid && (check.hasChange || _netChange != null);

  @override
  void dispose() {
    _keyGuard.detach();
    _visits.dispose();
    _popovers.dispose();
    _closeFocus.dispose();
    _cancelTimers();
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
    for (final c in _net.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _edited(String field) => setState(() => _visits.edited(field));

  void _toggleNetwork(bool on) {
    setState(() => _networkOn = on);
    // The section opens below the fold: bring it into view without
    // animating, so nothing slides under the pointer.
    if (on) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _networkKey.currentContext;
        if (mounted && context != null) {
          Scrollable.ensureVisible(context, duration: Duration.zero);
        }
      });
    }
  }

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

  /// Escape or a click on the barrier. An open field message popover goes
  /// first: the next Escape closes the dialog.
  void _onPopRequest() {
    if (_openLock.locked) return;
    // The Escape that closed a popover is still down: its repeats are not a
    // second request to close the dialog.
    if (_keyGuard.escapeHeld) return;
    if (_popovers.dismissOpen()) {
      _keyGuard.recordEscape();
      return;
    }
    _close();
  }

  /// A press outside every field while one has the focus. One on the modal
  /// barrier closes the dialog: the focus stays, so a half-typed address is
  /// not judged as left for the frames the dialog takes to go (the focus
  /// loss of the close is no visit, like Cancel and the cross), and an open
  /// popover goes at once so the release closes the dialog in one click.
  /// Returns true when the press was on the barrier.
  bool _barrierPress(PointerDownEvent event) {
    final box = _boxKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    if (box.paintBounds.contains(box.globalToLocal(event.position))) {
      return false;
    }
    _popovers.dismissOpen();
    return true;
  }

  void _close() {
    // The packet cannot be recalled and its answer is a few seconds away.
    if (_phase == _Phase.sending) return;
    // Closed in the middle of the check: whether the unit moved is not known
    // here, and the cards stay where they are; the log says so.
    if (_phase == _Phase.verifying) _logUnconfirmed();
    _closed = true;
    _cancelTimers();
    Navigator.of(context).pop(_closeResult);
  }

  /// A timer that completes the returned future after [duration]; cancelled
  /// with the dialog, which leaves the future unfinished (nothing awaits it
  /// then).
  Future<void> _after(Duration duration) {
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(duration, () {
      _timers.remove(timer);
      done.complete();
    });
    _timers.add(timer);
    return done.future;
  }

  void _cancelTimers() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  /// One warning line for a network change (IP, DHCP or other settings) the
  /// unit answered OK to and that the check never saw: the success line of
  /// the SET alone would read as done. Once only.
  void _logUnconfirmed() {
    final net = _pendingNet;
    _pendingNet = null;
    if (net == null) return;
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: LogSeverity.warning,
            type: LogEventType.command,
            message: easyntNetworkUnconfirmedLogText(
              model: _device.model,
              change: net,
              currentIp: _device.ipAddress,
            ),
            projectorIp: _device.ipAddress,
            projectorName: _device.model,
          ),
        );
  }

  /// A network field's error as it shows now. Messages show only while the
  /// fields can be edited: after Configure was pressed the fields are
  /// disabled, and what the project looks like then (the unit's own card
  /// moving, say) is no news about the typed address. A message that only
  /// says the address is not finished (a text that can still become one,
  /// `192.168.`) waits for the field to be left; one that can never become
  /// valid (`192.168.0.1/24`, `300`, a space) and one about a complete
  /// address show at once.
  String? _netShown(EasyntNetworkField field, String? error) {
    if (error == null || !_enabled) return null;
    if (!isEasyntFormatError(error) ||
        !easyntTextCanBecomeValid(field, _net[field]!.text)) {
      return error;
    }
    return _visits.messageShowsAfterLeave(field.name, error) ? error : null;
  }

  Future<void> _configure() async {
    // The phase flips before the first await, so a second press while the
    // button has not repainted yet finds the SET already out.
    if (_phase != _Phase.idle || _pressLock.locked) return;
    final check = _check;
    if (!_canSend(check)) {
      setState(() => _visits.attempted = true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToFirstMessage(),
      );
      return;
    }
    // Fixed now: the fields are disabled for the SET and the check, and what
    // is verified afterwards is what went out.
    final net = _netChange;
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
            newIp: net?.ip,
            newSubnet: net?.mask,
            newGateway: net?.gateway,
            newDns1: net?.dns1,
            newDns2: net?.dns2,
            dhcp: net?.dhcp,
          );
    } catch (e, stack) {
      _thrown(check, net, e);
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
      _log(LogSeverity.success, check, net, 'applied');
      _pendingNet = net;
      unawaited(_verify(check, net));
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
      net,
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
    if (nowSetUp) {
      _resultShown();
    } else {
      _refocus();
    }
  }

  /// Gives focus back to the field the SET took it from, once it is enabled
  /// again.
  void _refocus() {
    final node = _focusBeforeSend;
    _focusBeforeSend = null;
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _phase == _Phase.idle) {
        _keyGuard.record();
        node.requestFocus();
      }
    });
  }

  /// After an attempt that shows messages: the first field above the network
  /// section with one, in the order the fields are on screen, is brought into
  /// view; with none, the summary under the network fields, which says what
  /// is wrong there. Without an animation, and no focus moves.
  void _scrollToFirstMessage() {
    if (!mounted) return;
    final check = _check;
    final net = _netCheck;
    final fields = [
      if (_setUp) ...[
        (
          'currentLogin',
          _visits.shown('currentLogin', check.currentLoginError, _currentLogin),
        ),
        (
          'currentPassword',
          _visits.shown(
            'currentPassword',
            check.currentPasswordError,
            _currentPassword,
          ),
        ),
      ],
      ('name', _visits.shown('name', check.nameError, _name)),
      ('login', _visits.shown('login', check.loginError, _login)),
      ('password', _visits.shown('password', check.passwordError, _password)),
    ];
    for (final (field, message) in fields) {
      if (message == null) continue;
      _visits.scrollIntoView(field);
      return;
    }
    final summaryContext = _summaryKey.currentContext;
    final summaryShows =
        _networkOn &&
        !_dhcp &&
        (net.warnings.isNotEmpty ||
            EasyntNetworkField.values.any(
              (f) => _netShown(f, net.errors[f]) != null,
            ));
    if (summaryContext == null || !summaryShows) return;
    // To the end of the body: the network card is its last part, and the
    // summary then clears the 24 px fade at the body's edge, which would
    // wash out the line that says what is wrong.
    final position = Scrollable.maybeOf(summaryContext)?.position;
    position?.jumpTo(position.maxScrollExtent);
  }

  void _thrown(
    EasyntConfigureCheck check,
    EasyntNetworkChange? net,
    Object error,
  ) {
    if (!mounted) return;
    _pressLock.lock();
    final text = easyntThrownMessage(error);
    _log(LogSeverity.error, check, net, text);
    setState(() {
      _phase = _Phase.idle;
      _notice = _Notice(text, _Tone.error);
    });
    _refocus();
  }

  /// One entry per SET outcome: which unit, what was asked for and how it
  /// ended. The login and password never reach it.
  void _log(
    LogSeverity severity,
    EasyntConfigureCheck check,
    EasyntNetworkChange? net,
    String result,
  ) {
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
              networkText: net == null
                  ? null
                  : easyntNetworkChangeText(net, _device.ipAddress),
            ),
            projectorIp: _device.ipAddress,
            projectorName: _device.model,
          ),
        );
  }

  /// The unit's own answer says the SET went in; its next reply says what it
  /// now shows. The reply is what the row gets, so nothing is claimed beyond
  /// it.
  ///
  /// A network change is confirmed the same way, but only a reply that shows
  /// it (the new addresses, or DHCP with an address a server gave) counts.
  /// One that still shows the old state, name and account included, is not
  /// held against the unit: it may answer from its old state for a moment
  /// after the SET, so it is ignored and the unit is asked again until the
  /// window has passed. The project cards follow the unit only once it was
  /// seen at the new address. A move of the address counts once the IP and
  /// mask show; a gateway or DNS that does not is said, not held against it
  /// ([easyntNetworkSeen]).
  ///
  /// Never leaves the dialog in the checking phase: a check that throws ends
  /// in a result that says so and asks for a scan, and an error that is not
  /// one a socket gives is still handed to the app.
  Future<void> _verify(
    EasyntConfigureCheck check,
    EasyntNetworkChange? net,
  ) async {
    try {
      await _checkUnit(check, net);
    } catch (e, stack) {
      _cancelTimers();
      if (mounted && !_closed) _checkFailed(check, net, e);
      if (e is! SocketException &&
          e is! UnsupportedError &&
          e is! ArgumentError) {
        Error.throwWithStackTrace(e, stack);
      }
    }
  }

  /// The check could not run: the change went in, so the result says that
  /// and a scan is asked for; one line in the event log.
  void _checkFailed(
    EasyntConfigureCheck check,
    EasyntNetworkChange? net,
    Object error,
  ) {
    final text = easyntCheckFailedMessage(error);
    _pendingNet = null;
    _log(LogSeverity.error, check, net, text);
    setState(() {
      _phase = _Phase.done;
      _doneResult = EasyntConfigureResult.rescan(
        accountUncertain: check.newAccount != null,
      );
      _notice = _Notice(text, _Tone.error);
    });
    _resultShown();
  }

  Future<void> _checkUnit(
    EasyntConfigureCheck check,
    EasyntNetworkChange? net,
  ) async {
    setState(() {
      _phase = _Phase.verifying;
      _notice = const _Notice(
        'Applied. Checking the projector',
        _Tone.info,
        busy: true,
      );
    });
    final service = ref.read(easyntServiceProvider);
    var expired = false;
    unawaited(_after(_verifyWindow).then((_) => expired = true));
    // The latest reply that did not show the network change yet.
    EasyntDevice? lastSeen;
    var lastLook = false;
    while (true) {
      // A round lasts at least [_verifyWait], however fast the replies come.
      final roundOver = _after(_verifyWait);
      final fresh = await _findOnce(service);
      if (!mounted || _closed) return;
      if (fresh != null) {
        final still = easyntStillReports(
          fresh,
          requestedName: check.newName,
          accountSent: check.newAccount != null,
          wasSetUp: _setUp,
        );
        final seenAs = net == null
            ? EasyntNetworkSeen.confirmed
            : easyntNetworkSeen(fresh, net, _device);
        final shown = seenAs != EasyntNetworkSeen.notYet;
        if (shown && still != null) {
          _cancelTimers();
          setState(() {
            _phase = _Phase.done;
            _doneResult = EasyntConfigureResult.updated(
              fresh,
              accountUncertain: check.newAccount != null,
            );
            _notice = _Notice(easyntMismatchMessage(still), _Tone.error);
          });
          _resultShown();
          return;
        }
        if (shown) {
          _cancelTimers();
          if (net == null) {
            Navigator.of(context).pop(
              EasyntConfigureResult.updated(fresh, account: check.newAccount),
            );
          } else {
            _networkConfirmed(
              check,
              net,
              fresh,
              otherNotShown: seenAs == EasyntNetworkSeen.confirmedOtherSettings,
            );
          }
          return;
        }
        lastSeen = fresh;
      }
      if (lastLook) break;
      await roundOver;
      if (!mounted || _closed) return;
      if (expired) {
        // The deadline: a unit that was heard gets one last look, a silent
        // one has had its time.
        if (lastSeen == null) break;
        lastLook = true;
      }
    }
    _cancelTimers();
    _logUnconfirmed();
    final seen = lastSeen;
    setState(() {
      _phase = _Phase.done;
      // A unit seen at an address other than the asked one is shown as it
      // reports itself; one never seen again asks for a scan.
      _doneResult = seen != null
          ? EasyntConfigureResult.updated(
              seen,
              accountUncertain: check.newAccount != null,
            )
          : EasyntConfigureResult.rescan(
              accountUncertain: check.newAccount != null,
            );
      _notice = net == null
          ? const _Notice(kEasyntNotSeenMessage, _Tone.warning)
          : _Notice(easyntNetworkNotShownMessage(net, seen), _Tone.warning);
    });
    _resultShown();
  }

  /// A result that stays open is on screen: Close is in the rect of Configure
  /// and ignores presses for the double-click interval (the second click of a
  /// double click on Configure lands on it when the answer is fast), and it
  /// takes the focus, which the field that had it lost when it was disabled.
  /// A held Enter or Space is noted first, so its repeats do not press Close.
  void _resultShown() {
    _pressLock.lock();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closed && _phase == _Phase.done) {
        _keyGuard.record();
        _closeFocus.requestFocus();
      }
    });
  }

  /// Close ignores a press inside the double-click interval after the result
  /// appeared; it is not disabled, so it does not blink.
  void _closePressed() {
    if (_pressLock.locked) return;
    _close();
  }

  /// The unit was seen as asked: the result says where it is now, and when
  /// its address changed the project cards that pointed at the old address
  /// follow it (one undo step) and the event log says so once. A card does
  /// not follow on a guess: not when another unit had the old address too
  /// (which of them the card meant is unknown), and not when another card
  /// already has the new one (two cards would poll one projector); the result
  /// and the log say so.
  ///
  /// [otherNotShown]: the unit is at the new IP and mask but its gateway or a
  /// DNS reads other than sent. The move counts; the result is a warning and
  /// says so, and so does the log line.
  void _networkConfirmed(
    EasyntConfigureCheck check,
    EasyntNetworkChange net,
    EasyntDevice fresh, {
    bool otherNotShown = false,
  }) {
    _pendingNet = null;
    final oldIp = _device.ipAddress;
    final newIp = fresh.ipAddress!;
    final moved = oldIp != null && oldIp != newIp;
    final decision = moved
        ? easyntCardMove(
            device: _device,
            newIp: newIp,
            foundUnits: widget.foundUnits,
            projectIps: [
              for (final n in ref.read(workspaceProvider)) n.ipAddress,
            ],
          )
        : EasyntCardMove.none;
    final cards = decision == EasyntCardMove.move
        ? ref.read(workspaceProvider.notifier).retargetIp(oldIp!, newIp)
        : 0;
    final notMoved = moved
        ? easyntCardNotMovedReason(decision, oldIp: oldIp, newIp: newIp)
        : null;
    if (moved) {
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: notMoved == null && !otherNotShown
                  ? LogSeverity.success
                  : LogSeverity.warning,
              type: LogEventType.command,
              message: easyntIpChangedLogText(
                model: _device.model,
                oldIp: oldIp,
                newIp: newIp,
                cardsUpdated: cards,
                cardNotMovedReason: notMoved,
                otherNotShown: otherNotShown,
              ),
              projectorIp: newIp,
              projectorName: _device.model,
            ),
          );
    } else {
      // Gateway, DNS, mask or DHCP with the address as it was: no address
      // moved, so the IP line above is not written, and the log would show
      // only the SET going out.
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: otherNotShown
                  ? LogSeverity.warning
                  : LogSeverity.success,
              type: LogEventType.command,
              message: easyntNetworkSettingsConfirmedLogText(
                model: _device.model,
                otherNotShown: otherNotShown,
              ),
              projectorIp: newIp,
              projectorName: _device.model,
            ),
          );
    }
    setState(() {
      _phase = _Phase.done;
      _doneResult = EasyntConfigureResult.updated(
        fresh,
        account: check.newAccount,
      );
      _notice = _Notice(
        easyntNetworkAppliedMessage(
          dhcp: net.dhcp,
          newIp: newIp,
          moved: moved,
          cardsUpdated: cards,
          cardNotMovedReason: notMoved,
          otherNotShown: otherNotShown,
        ),
        notMoved == null && !otherNotShown ? _Tone.success : _Tone.warning,
      );
    });
    _resultShown();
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
          child: FieldTapOutsidePolicy(
            handler: _barrierPress,
            child: KeyedSubtree(
              key: _boxKey,
              child: PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  // A direct pop (the cross, Cancel, a finished check) reports
                  // too, already done.
                  if (!didPop) _onPopRequest();
                },
                // Tab goes the title bar's cross, the body top to bottom, then
                // the footer. The default reads the screen, where a control
                // scrolled below the fold sorts after Cancel (and one scrolled
                // above the top before the cross), so Tab, Space meant for
                // Network settings would press Cancel. Inside the body the
                // screen order is right (the scroll shifts every control alike),
                // and the three parts are ordered here. Not the widget-order
                // policy: it follows the order focus nodes were attached in, and
                // the section opens after the footer was built.
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(0),
                        // A click on the cross is not a tap outside the field: it
                        // must not unfocus a half-typed address, whose message
                        // would show for the frames the dialog takes to go.
                        child: TextFieldTapRegion(
                          child: DialogTitleBar(
                            icon: _setUp ? Icons.tune : Icons.key_outlined,
                            title: 'Configure projector',
                            onClose: _close,
                          ),
                        ),
                      ),
                      Expanded(
                        child: FocusTraversalOrder(
                          order: const NumericFocusOrder(1),
                          child: DialogScrollBody(
                            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                            // A control that takes keyboard focus scrolls clear
                            // of the fades with its ring unclipped.
                            child: FocusClearOfFade(
                              child: _body(context, check),
                            ),
                          ),
                        ),
                      ),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(2),
                        child: _footer(context, check),
                      ),
                    ],
                  ),
                ),
              ),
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
    final netCheck = _netCheck;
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
        KeyedSubtree(
          key: _networkKey,
          child: EasyntNetworkSection(
            on: _networkOn,
            dhcp: _dhcp,
            controllers: _net,
            focus: {
              for (final f in EasyntNetworkField.values) f: _focus[f.name]!,
            },
            errors: {
              for (final f in EasyntNetworkField.values)
                f: _netShown(f, netCheck.errors[f]),
            },
            warnings: _enabled ? netCheck.warnings : const {},
            enabled: _enabled,
            ipChanged:
                _net[EasyntNetworkField.ip]!.text !=
                _prefill(_device.ipAddress),
            popovers: _popovers,
            summaryKey: _summaryKey,
            onToggle: _toggleNetwork,
            onDhcp: (on) => setState(() => _dhcp = on),
            onEdited: (f) => _edited(f.name),
            onSubmitted: _configure,
          ),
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
            // Like the cross: a click here closes, so it is not a tap outside
            // the field (Tab to it still leaves the field).
            child: TextFieldTapRegion(
              child: RingFocus(
                radius: RingFocus.buttonRadius,
                child: TextButton(
                  key: const ValueKey('configure-cancel'),
                  style: RingFocus.style(),
                  onPressed: _phase == _Phase.sending ? null : _close,
                  child: Text(_phase == _Phase.verifying ? 'Close' : 'Cancel'),
                ),
              ),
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
              ? ActivationKeyGuarded(
                  guard: _keyGuard,
                  child: RingFocus(
                    radius: RingFocus.buttonRadius,
                    child: FilledButton(
                      key: const ValueKey('configure-close'),
                      focusNode: _closeFocus,
                      style: RingFocus.style(_noFade),
                      onPressed: _closePressed,
                      child: const Text('Close'),
                    ),
                  ),
                )
              // A click on Configure while it cannot send counts as an
              // attempt: every message shows, so the user who finishes with
              // the mouse sees why it is grey. Nothing is sent.
              //
              // Not a tap outside the field, like Cancel: the caret stays
              // in the field and its popover stays open.
              : TextFieldTapRegion(
                  child: GestureDetector(
                    onTap: _phase == _Phase.idle && !_canSend(check)
                        ? _configure
                        : null,
                    child: RingFocus(
                      radius: RingFocus.buttonRadius,
                      child: FilledButton(
                        key: const ValueKey('configure-submit'),
                        style: RingFocus.style(_noFade),
                        onPressed: _phase == _Phase.idle && _canSend(check)
                            ? _configure
                            : null,
                        child: Text(
                          _phase == _Phase.idle ? 'Configure' : 'Configuring',
                        ),
                      ),
                    ),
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
      _Tone.success => AppStatusColors.of(context).success,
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
          (_, _Tone.success) => Icons.check_circle_outline,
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
