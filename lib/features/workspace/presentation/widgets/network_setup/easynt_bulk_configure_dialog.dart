import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_network_rules.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_network_rules.dart';
import '../../providers/workspace_provider.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'activation_key_guard.dart';
import 'configure_text_field.dart';
import 'current_login_card.dart';
import 'easynt_bulk_network_section.dart';
import 'easynt_bulk_result_dialog.dart';
import 'easynt_bulk_review.dart';
import 'field_message_popover.dart';
import 'field_visits.dart';
import 'new_account_fields.dart';
import 'press_lock.dart';

/// The two steps of the dialog: the settings, then the review of what they
/// make of every unit.
enum _Step { form, review }

/// Tools, Projector Network Setup, `Configure (N)`: one name pattern and one
/// login for every ticked unit, and optionally a new address for each. Review
/// shows the name and address each unit would get before anything is sent.
/// Pressing Configure N writes nothing itself: it hands the SETs to the result
/// dialog, which sends them one unit at a time.
class EasyntBulkConfigureDialog extends ConsumerStatefulWidget {
  const EasyntBulkConfigureDialog({
    super.key,
    required this.devices,
    this.interfaceAddress = '',
    this.foundUnits = const [],
    this.defaultMask = '255.255.255.0',
  });

  /// The ticked units, in table order.
  final List<EasyntDevice> devices;

  /// The address of this PC's interface the units were found on.
  final String interfaceAddress;

  /// Every unit the scan found (the ticked ones are among them): a new address
  /// that one of the others has is a conflict.
  final List<EasyntDevice> foundUnits;

  /// What Subnet mask starts as.
  final String defaultMask;

  /// Opens the form and, when Configure N is pressed, the result dialog on
  /// top of it; returns what the result dialog hands back, or null when the
  /// form was closed without sending. The barrier stays dismissible: a route
  /// whose barrier is not drops Escape too once a mouse click moved focus off
  /// the dialog. The dialog itself ignores a barrier click right after it
  /// opened.
  static Future<EasyntBulkResult?> run(
    BuildContext context, {
    required List<EasyntDevice> devices,
    required String interfaceAddress,
    List<EasyntDevice> foundUnits = const [],
  }) async {
    final jobs = await showDialog<List<EasyntBulkJob>>(
      context: context,
      builder: (_) => EasyntBulkConfigureDialog(
        devices: devices,
        interfaceAddress: interfaceAddress,
        foundUnits: foundUnits,
        defaultMask: easyntBulkDefaultMask(
          foundUnits: foundUnits.isEmpty ? devices : foundUnits,
          interfaceAddress: interfaceAddress,
        ),
      ),
    );
    if (jobs == null || !context.mounted) return null;
    return EasyntBulkResultDialog.show(
      context,
      jobs: jobs,
      interfaceAddress: interfaceAddress,
      foundUnits: foundUnits,
    );
  }

  @override
  ConsumerState<EasyntBulkConfigureDialog> createState() =>
      _EasyntBulkConfigureDialogState();
}

class _EasyntBulkConfigureDialogState
    extends ConsumerState<EasyntBulkConfigureDialog> {
  final _pattern = TextEditingController();
  final _start = TextEditingController(text: '1');
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _currentLogin = TextEditingController();
  final _currentPassword = TextEditingController();

  /// Starting IP, Subnet mask and Gateway of `Assign new IP addresses`.
  late final Map<EasyntNetworkField, TextEditingController> _net = {
    EasyntNetworkField.ip: TextEditingController(),
    EasyntNetworkField.mask: TextEditingController(text: widget.defaultMask),
    EasyntNetworkField.gateway: TextEditingController(),
  };

  /// `Assign new IP addresses` is on: its fields are checked and sent. Off by
  /// default, and while off nothing about the network goes out.
  var _networkOn = false;

  final _networkKey = GlobalKey();

  /// The summary cell under the fields, scrolled into view when a click on the
  /// disabled Review shows what is wrong.
  final _summaryKey = GlobalKey();

  /// The dialog's own box, to tell a press on the barrier from one inside.
  final _boxKey = GlobalKey();

  /// Which field's message popover is open (Esc closes it first).
  final _popovers = FieldMessageController();

  /// The dialog was closed (or is closing): the focus the pop hands back to
  /// the window behind is no visit, and no message may paint during the fade.
  var _closed = false;

  late final FieldVisits _visits;

  /// Locked for the double-click interval after Review or Configure N was
  /// pressed: the second click of a double click on Review lands where
  /// Configure N is by then, and must not send.
  final _pressLock = PressLock();

  _Step _step = _Step.form;

  /// The buttons that take the focus on a change of step: Review when the
  /// operator comes Back (the button they pressed), Configure N or, with it
  /// off, Back when the review opens.
  final _reviewFocus = FocusNode();
  final _configureFocus = FocusNode();
  final _backFocus = FocusNode();

  /// Locked for the double-click interval after the dialog opened or the
  /// operator came Back from the review: the second click of a double click
  /// on Configure (N), or on the barrier that went Back, lands on this
  /// dialog's barrier again, and must not close a dialog that is meant to
  /// hold typed credentials.
  final _openLock = PressLock(locked: true);

  /// A key that is still down from before the review, or that repeats, never
  /// presses Configure N: the review is the look before a write to hardware,
  /// and a held Enter or Space reaches Configure N as soon as it has focus.
  /// Only a new press does.
  final _keyGuard = ActivationKeyGuard();

  List<EasyntDevice> get _devices => widget.devices;

  EasyntBulkCheck get _check => checkEasyntBulk(
    devices: _devices,
    pattern: _pattern.text,
    start: _start.text,
    login: _login.text,
    password: _password.text,
    currentLogin: _currentLogin.text,
    currentPassword: _currentPassword.text,
    network: _networkOn
        ? EasyntBulkNetworkInput(
            startIp: _net[EasyntNetworkField.ip]!.text,
            mask: _net[EasyntNetworkField.mask]!.text,
            gateway: _net[EasyntNetworkField.gateway]!.text,
          )
        : null,
    networkContext: _networkOn
        ? EasyntBulkNetworkContext(
            interfaceAddress: widget.interfaceAddress,
            foundUnits: widget.foundUnits,
            // Read, not watched: the dialog is modal, and a card moving under
            // it would only rebuild on every telemetry tick.
            projectIps: [
              for (final n in ref.read(workspaceProvider)) n.ipAddress,
            ],
          )
        : null,
  );

  @override
  void initState() {
    super.initState();
    _visits = FieldVisits(
      fields: [
        'pattern',
        'start',
        'login',
        'password',
        'currentLogin',
        'currentPassword',
        for (final f in EasyntBulkNetworkSection.fields) f.name,
      ],
      // The pop hands the focus back to the window behind, and the form is
      // hidden behind the review: neither is the user leaving a field, and a
      // message would flash while the dialog goes.
      isActive: () => _step == _Step.form && !_closed,
      onChanged: () => setState(() {}),
    );
    _keyGuard.attach();
  }

  @override
  void dispose() {
    _keyGuard.detach();
    _visits.dispose();
    _popovers.dispose();
    for (final c in _net.values) {
      c.dispose();
    }
    _reviewFocus.dispose();
    _configureFocus.dispose();
    _backFocus.dispose();
    _openLock.dispose();
    _pressLock.dispose();
    _pattern.dispose();
    _start.dispose();
    _login.dispose();
    _password.dispose();
    _currentLogin.dispose();
    _currentPassword.dispose();
    super.dispose();
  }

  void _edited(String field) => setState(() => _visits.edited(field));

  void _toggleNetwork(bool on) {
    setState(() => _networkOn = on);
    // The card opens below the fold at a small window: bring it into view
    // without animating, so nothing slides under the pointer. The focus stays
    // on the switch (a held Space must not type into the field it would move
    // to).
    if (on) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _networkKey.currentContext;
        if (mounted && context != null) {
          Scrollable.ensureVisible(context, duration: Duration.zero);
        }
      });
    }
  }

  /// Escape or a click on the barrier. On the review Escape steps back to the
  /// form, which keeps what was typed; closing is the cross or the barrier
  /// on the form. An open field message popover goes first: the next Escape
  /// closes the dialog.
  void _onPopRequest() {
    if (_step == _Step.review) {
      _back();
      return;
    }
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
  /// not judged as left for the frames the dialog takes to go, and an open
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
    _closed = true;
    Navigator.of(context).pop();
  }

  /// A network field's error as it shows now. A message that only says the
  /// address is not finished (a text that can still become one, `192.168.`)
  /// waits for the field to be left, or for an attempt; one that can never
  /// become valid (`192.168.0.1/24`, `300`, a space) and one about a complete
  /// address show at once.
  String? _netShown(EasyntNetworkField field, String? error) {
    if (error == null) return null;
    if (!isEasyntFormatError(error) ||
        !easyntTextCanBecomeValid(field, _net[field]!.text)) {
      return error;
    }
    return _visits.messageShowsAfterLeave(field.name, error) ? error : null;
  }

  /// Review, or Enter in a field.
  void _review() {
    if (_pressLock.locked) return;
    if (!_check.canReview) {
      setState(() => _visits.attempted = true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToFirstMessage(),
      );
      return;
    }
    _pressLock.lock();
    _keyGuard.record();
    setState(() => _step = _Step.review);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (_check.canConfigure ? _configureFocus : _backFocus).requestFocus();
    });
  }

  /// Back, Escape or the barrier on the review. Not within the double-click
  /// interval of the Review press: the dialog grows by 140 px, so the second
  /// click of a double click on Review lands on Back.
  void _back() {
    if (_pressLock.locked) return;
    // The same for what follows: a second click on the barrier that went Back
    // must not close the form.
    _openLock.lock();
    setState(() => _step = _Step.form);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reviewFocus.requestFocus();
    });
  }

  void _configure() {
    if (_pressLock.locked) return;
    final check = _check;
    if (!check.canConfigure) return;
    _pressLock.lock();
    _closed = true;
    Navigator.of(context).pop(check.jobs);
  }

  /// After an attempt that shows messages: the first field above the network
  /// card with one, in the order the fields are on screen, is brought into
  /// view; with none, the summary under the network fields, which says what
  /// is wrong there. Without an animation, and no focus moves.
  void _scrollToFirstMessage() {
    if (!mounted) return;
    final check = _check;
    final fields = [
      if (check.anySetUp) ...[
        ('currentLogin', check.currentLoginError, _currentLogin),
        ('currentPassword', check.currentPasswordError, _currentPassword),
      ],
      ('pattern', check.patternError, _pattern),
      ('start', check.startError, _start),
      ('login', check.loginError, _login),
      ('password', check.passwordError, _password),
    ];
    for (final (field, error, controller) in fields) {
      if (!_visits.messageShows(field, error, controller)) continue;
      _visits.scrollIntoView(field);
      return;
    }
    final net = check.network;
    final summaryContext = _summaryKey.currentContext;
    if (!_networkOn || net == null || summaryContext == null) return;
    final summaryShows =
        net.warnings.isNotEmpty ||
        EasyntBulkNetworkSection.fields.any(
          (f) => _netShown(f, net.errors[f]) != null,
        );
    if (!summaryShows) return;
    // To the end of the body: the card is its last part, and the summary then
    // clears the 24 px fade at the body's edge, which would wash out the line
    // that says what is wrong.
    final position = Scrollable.maybeOf(summaryContext)?.position;
    position?.jumpTo(position.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    final reviewing = _step == _Step.review;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The review is a table: it gets the room the form does not need.
          final width = math.min(
            reviewing ? 960.0 : 680.0,
            constraints.maxWidth,
          );
          return SizedBox(
            key: const ValueKey('easynt-bulk-dialog'),
            width: width,
            height: math.min(780, constraints.maxHeight),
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
                    // A direct pop (the cross, Cancel, Configure N) reports
                    // too, already done.
                    if (!didPop) _onPopRequest();
                  },
                  // Tab goes the title bar's cross, the body top to bottom,
                  // then the footer. The default reads the screen, where a
                  // control scrolled below the fold sorts after Cancel (and
                  // one scrolled above the top before the cross), so Tab from
                  // the last field above the network card would press Cancel.
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(0),
                          // A click on the cross is not a tap outside the
                          // field: it must not unfocus a half-typed address,
                          // whose message would show for the frames the
                          // dialog takes to go.
                          child: TextFieldTapRegion(
                            child: DialogTitleBar(
                              icon: Icons.tune,
                              title: easyntBulkTitle(_devices.length),
                              subtitle: reviewing
                                  ? kEasyntBulkReviewSubtitle
                                  : easyntBulkSubtitle(_devices),
                              plainSubtitle: true,
                              onClose: _close,
                            ),
                          ),
                        ),
                        Expanded(
                          child: FocusTraversalOrder(
                            order: const NumericFocusOrder(1),
                            // The form stays built, hidden, while the review
                            // is on: what was typed, the scroll and the focus
                            // order are still there on Back.
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Visibility(
                                  visible: !reviewing,
                                  maintainState: true,
                                  child: DialogScrollBody(
                                    padding: const EdgeInsets.fromLTRB(
                                      24,
                                      20,
                                      24,
                                      20,
                                    ),
                                    child: FocusClearOfFade(
                                      child: _form(context, check),
                                    ),
                                  ),
                                ),
                                if (reviewing)
                                  EasyntBulkReview(
                                    check: check,
                                    compact: width < kBulkReviewCompactBelow,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(2),
                          child: reviewing
                              ? _reviewFooter(context, check)
                              : _footer(check),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _form(BuildContext context, EasyntBulkCheck check) {
    // "Add {n}" is a not-finished-yet message like "Enter a login": typing
    // alone does not show it, leaving the field or an attempt does. The
    // format messages (letters, length) stay immediate.
    final patternError =
        _visits.attempted || _visits.touched.contains('pattern')
        ? check.patternError
        : null;
    final patternHasError = patternError != null || check.nameProblem != null;
    final startError = _visits.shown('start', check.startError, _start);
    final problem = patternError ?? startError ?? check.nameProblem;
    // Names are kept when empty, and a pattern without {n} has no counting.
    final startEnabled = easyntPatternUsesStart(_pattern.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The login the set-up units answer to comes first, like the single
        // dialog's: the dialog opens at the top with its field in focus.
        if (check.anySetUp) ...[
          CurrentLoginCard(
            subtitle: easyntBulkLoginSubtitle(
              setUp: check.setUpCount,
              total: _devices.length,
            ),
            login: _currentLogin,
            password: _currentPassword,
            loginFocus: _visits.focus['currentLogin']!,
            passwordFocus: _visits.focus['currentPassword']!,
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
            enabled: true,
            onEdited: _edited,
            onSubmitted: _review,
          ),
          const SizedBox(height: 16),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PatternField(
                controller: _pattern,
                focusNode: _visits.focus['pattern']!,
                hasError: patternHasError,
                // With no Current login card this is the first field.
                autofocus: !check.anySetUp,
                nameRules: easyntBulkNameRules(_devices),
                // Not [_edited]: typing is no visit, only leaving the field is.
                onChanged: () => setState(() {}),
                onSubmitted: _review,
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 128,
              child: _labeled(
                'Start number',
                error: startError != null,
                enabled: startEnabled,
                child: ConfigureTextField(
                  fieldKey: const ValueKey('bulk-start'),
                  controller: _start,
                  focusNode: _visits.focus['start']!,
                  enabled: startEnabled,
                  hasError: startError != null,
                  mono: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: () => _edited('start'),
                  onSubmitted: _review,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // The message replaces the name range, and one line is all it gets:
        // long names would wrap it and move every field below.
        problem != null
            ? FieldHelp(problem, tone: FieldHelpTone.error, maxLines: 1)
            : FieldHelp(
                easyntBulkPatternHelp(
                  pattern: _pattern.text,
                  start: _start.text,
                  count: _devices.length,
                ),
                maxLines: 1,
              ),
        const SizedBox(height: 16),
        NewAccountFields(
          login: _login,
          password: _password,
          loginFocus: _visits.focus['login']!,
          passwordFocus: _visits.focus['password']!,
          loginError: _visits.shown('login', check.loginError, _login),
          passwordError: _visits.shown(
            'password',
            check.passwordError,
            _password,
          ),
          help: check.anyNotSetUp
              ? 'The projectors will require this login for NTCONTROL '
                    'afterwards.'
              : 'Leave both empty to keep the current login.',
          enabled: true,
          // Name pattern, above, is the first field when no unit is set up.
          autofocusLogin: false,
          onEdited: _edited,
          onSubmitted: _review,
        ),
        const SizedBox(height: 16),
        KeyedSubtree(
          key: _networkKey,
          child: EasyntBulkNetworkSection(
            on: _networkOn,
            controllers: _net,
            focus: {
              for (final f in EasyntBulkNetworkSection.fields)
                f: _visits.focus[f.name]!,
            },
            errors: {
              for (final f in EasyntBulkNetworkSection.fields)
                f: _netShown(f, check.network?.errors[f]),
            },
            warnings: check.network?.warnings ?? const {},
            rangeHelp: check.network?.rangeHelp ?? kEasyntBulkRangeNeedsFields,
            popovers: _popovers,
            summaryKey: _summaryKey,
            onToggle: _toggleNetwork,
            onEdited: (f) => _edited(f.name),
            onSubmitted: _review,
          ),
        ),
      ],
    );
  }

  /// The same footer frame on both steps: only the buttons differ.
  Widget _footerFrame(BuildContext context, List<Widget> actions) {
    final t = AppText.of(context);
    return DialogFooter(
      minHeight: DialogFooter.heightWithButton,
      message: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: t.secondary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Written to each projector over the network',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      actions: actions,
    );
  }

  Widget _footer(EasyntBulkCheck check) => _footerFrame(context, [
    // Like the cross: a click here closes, so it is not a tap outside the
    // field (Tab to it still leaves the field).
    TextFieldTapRegion(
      child: RingFocus(
        radius: RingFocus.buttonRadius,
        child: TextButton(
          key: const ValueKey('bulk-cancel'),
          style: RingFocus.style(),
          onPressed: _close,
          child: const Text('Cancel'),
        ),
      ),
    ),
    // A click on Review while it cannot go on counts as an attempt: every
    // message shows, so the user who finishes with the mouse sees why it is
    // grey. Not a tap outside the field either: the caret stays in it and its
    // popover stays open.
    TextFieldTapRegion(
      child: GestureDetector(
        onTap: check.canReview ? null : _review,
        child: RingFocus(
          radius: RingFocus.buttonRadius,
          child: FilledButton.icon(
            key: const ValueKey('bulk-review'),
            focusNode: _reviewFocus,
            // No colour fade when the button turns on or off while typing: a
            // colour that animates is a flash.
            style: RingFocus.style(
              const ButtonStyle(animationDuration: Duration.zero),
            ),
            iconAlignment: IconAlignment.end,
            onPressed: check.canReview ? _review : null,
            icon: const Icon(Icons.chevron_right, size: 18),
            label: const Text('Review'),
          ),
        ),
      ),
    ),
  ]);

  Widget _reviewFooter(BuildContext context, EasyntBulkCheck check) =>
      _footerFrame(context, [
        RingFocus(
          radius: RingFocus.buttonRadius,
          child: TextButton(
            key: const ValueKey('bulk-back'),
            focusNode: _backFocus,
            style: RingFocus.style(),
            onPressed: _back,
            child: const Text('Back'),
          ),
        ),
        // Off while a generated name is refused: the review says which.
        ActivationKeyGuarded(
          guard: _keyGuard,
          child: RingFocus(
            radius: RingFocus.buttonRadius,
            child: FilledButton(
              key: const ValueKey('bulk-submit'),
              focusNode: _configureFocus,
              style: RingFocus.style(
                const ButtonStyle(animationDuration: Duration.zero),
              ),
              onPressed: check.canConfigure ? _configure : null,
              child: Text('Configure ${check.changeCount}'),
            ),
          ),
        ),
      ]);
}

/// A label above a field, on the one line height the pattern's label (with
/// its info icon) has, so the two fields of the row line up. The label dims
/// with its field when [enabled] is false.
Widget _labeled(
  String label, {
  required Widget child,
  bool error = false,
  bool enabled = true,
}) => Builder(
  builder: (context) {
    final t = AppText.of(context);
    final style = error
        ? t.label.copyWith(color: Theme.of(context).colorScheme.error)
        : enabled
        ? t.label
        : t.label.copyWith(color: t.disabled);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _labelRowHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(label, style: style),
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  },
);

const double _labelRowHeight = 18;

/// `Name pattern` with its info icon, and the field.
class _PatternField extends StatelessWidget {
  const _PatternField({
    required this.controller,
    required this.focusNode,
    required this.hasError,
    required this.autofocus,
    required this.nameRules,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasError;
  final bool autofocus;

  /// What the projector takes as a name, shown in the info tooltip so the
  /// rules are known before an error says them.
  final String nameRules;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _labelRowHeight,
          child: Row(
            children: [
              Text(
                'Name pattern',
                style: hasError ? t.label.copyWith(color: cs.error) : t.label,
              ),
              const SizedBox(width: 6),
              CustomTooltip(
                message:
                    "Leave empty to keep each projector's current name. A "
                    'pattern like PJ{n} renames them; {n} counts up from the '
                    'start number.',
                detail: nameRules,
                maxWidth: 320,
                child: Icon(
                  Icons.info_outline,
                  key: const ValueKey('bulk-pattern-info'),
                  size: 16,
                  color: t.secondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ConfigureTextField(
          fieldKey: const ValueKey('bulk-pattern'),
          controller: controller,
          focusNode: focusNode,
          hasError: hasError,
          autofocus: autofocus,
          hintText: 'Keep current names',
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      ],
    );
  }
}
