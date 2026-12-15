import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/app_log_file.dart';
import '../../../domain/easynt_add_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_packets.dart';
import '../../../domain/log_event.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/event_log_provider.dart';
import '../../providers/protocol_service_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../dialog_title_bar.dart';
import 'activation_key_guard.dart';
import 'easynt_add_parts.dart';
import 'press_lock.dart';
import 'stable_size.dart';

enum _Phase { ready, checking, outcome }

/// Projector Network Setup, `Add selected`: the picked units go into the
/// project. Every unit that can be added gets a quick login check with its
/// own login (one set just now, one typed for it, or the card's), then all of
/// them are added in one step with the status the check found. The outcome
/// shows in this dialog before it closes.
///
/// Nothing here writes to a unit: the EASYNT SET stays with Configure.
class EasyntAddDialog extends ConsumerStatefulWidget {
  const EasyntAddDialog({
    super.key,
    required this.devices,
    required this.setJustNow,
  });

  /// The picked units that can be added, in table order.
  final List<EasyntDevice> devices;

  /// The logins set in this Network Setup session, by upper case MAC.
  final Map<String, EasyntAccount> setJustNow;

  /// Opens the dialog; resolves to the upper case MACs of the units that went
  /// into the project, or null when nothing was added. The barrier stays
  /// dismissible so Escape keeps working once a click moved focus off the
  /// dialog; the dialog decides what a pop request means.
  static Future<Set<String>?> show(
    BuildContext context, {
    required List<EasyntDevice> devices,
    required Map<String, EasyntAccount> setJustNow,
  }) => showDialog<Set<String>>(
    context: context,
    builder: (_) => EasyntAddDialog(devices: devices, setJustNow: setJustNow),
  );

  @override
  ConsumerState<EasyntAddDialog> createState() => _EasyntAddDialogState();
}

class _EasyntAddDialogState extends ConsumerState<EasyntAddDialog> {
  /// The dialog's size at the full window; a smaller window caps it.
  static const _width = 760.0;
  static const _height = 640.0;

  /// The popover hangs under its row (over it when the footer is in the way),
  /// this far from it and from the footer, flush with the table's right end.
  static const _popoverGap = 6.0;
  static const _popoverEdge = 8.0;
  static const _popoverWidth = 344.0;
  static const _popoverRight = 24.0;

  late final _login = TextEditingController(
    text: ref.read(appSettingsProvider).lastProjectorLogin,
  );
  late final _password = TextEditingController(
    text: ref.read(appSettingsProvider).lastProjectorPassword,
  );

  final _ownLogin = TextEditingController();
  final _ownPassword = TextEditingController();
  final _ownLoginFocus = FocusNode();
  final _ownPasswordFocus = FocusNode();

  /// The pencil of each row, so the focus goes back to it when its popover
  /// closes.
  final _pencils = <String, FocusNode>{};
  final _primaryFocus = FocusNode();

  /// The table's list, so its scrollbar can show a thumb.
  final _tableScroll = ScrollController();

  /// What the popover is placed against: the dialog's stack, the body between
  /// the title bar and the footer, and the table's rows.
  final _stackKey = GlobalKey();
  final _bodyKey = GlobalKey();
  final _footerKey = GlobalKey();
  final _listKey = GlobalKey();

  /// Keeps a key held from Add to project from pressing the Done that takes
  /// its place.
  final _keyGuard = ActivationKeyGuard();

  /// Locked for the double-click interval after the dialog opened: at 800 x 600
  /// Add to project opens exactly under Add selected, and at a larger window
  /// the barrier does, so the second click of a double click would add the
  /// units unseen or close the dialog again.
  final _openLock = PressLock(locked: true);

  /// Locked for the same interval once the outcome shows: Done takes the rect
  /// of Add to project, and a double click on it, with checks that end within
  /// the interval, would close the outcome before anyone has seen it.
  final _outcomeLock = PressLock();

  /// Logins typed for one unit, by upper case MAC.
  final _own = <String, ProjectorLogin>{};

  /// The upper case MAC whose popover is open.
  String? _editing;

  var _phase = _Phase.ready;

  /// The IPs the project holds: read when the dialog opens and again before
  /// the add, which is the one that counts.
  late Set<String> _projectIps = _currentIps();

  /// While and after the checks.
  final _phases = <String, AddRowPhase>{};
  final _words = <String, String>{};

  /// After the add: what each unit was by then, and which went in.
  Map<String, AddRowKind>? _finalKinds;
  final _added = <String>{};
  AddSummary? _summary;

  /// What the card shows under its title: the fields still hold the login
  /// saved from the last add.
  late var _lastUsedShown = _lastUsed;

  @override
  void initState() {
    super.initState();
    // The Enter that pressed Add selected may still be down when the card
    // takes the focus: it must not submit the card before anyone has seen it.
    _keyGuard
      ..attach()
      ..record();
    _login.addListener(_onCardText);
    _password.addListener(_onCardText);
  }

  void _onCardText() {
    if (_lastUsed != _lastUsedShown) {
      setState(() => _lastUsedShown = _lastUsed);
    }
  }

  @override
  void dispose() {
    _keyGuard.detach();
    _openLock.dispose();
    _outcomeLock.dispose();
    _login.dispose();
    _password.dispose();
    _ownLogin.dispose();
    _ownPassword.dispose();
    _ownLoginFocus.dispose();
    _ownPasswordFocus.dispose();
    _primaryFocus.dispose();
    _tableScroll.dispose();
    for (final node in _pencils.values) {
      node.dispose();
    }
    super.dispose();
  }

  Set<String> _currentIps() => {
    for (final n in ref.read(workspaceProvider)) n.ipAddress,
  };

  ProjectorLogin get _card => (login: _login.text, password: _password.text);

  FocusNode _pencilFocus(String key) =>
      _pencils.putIfAbsent(key, () => FocusNode());

  AddRowKind _kindOf(EasyntDevice d) =>
      _finalKinds?[addMacKey(d.mac)] ?? addRowKindOf(d, _projectIps);

  AddLoginChoice _choiceOf(EasyntDevice d) => resolveAddLogin(
    mac: d.mac,
    setJustNow: widget.setJustNow,
    own: _own,
    card: _card,
  );

  List<AddRowData> get _rows => [
    for (final d in widget.devices)
      () {
        final key = addMacKey(d.mac);
        final kind = _kindOf(d);
        return AddRowData(
          device: d,
          kind: kind,
          choice: kind == AddRowKind.addable ? _choiceOf(d) : null,
          phase: _phases[key] ?? AddRowPhase.ready,
          word: _words[key],
          added: _added.contains(key),
        );
      }(),
  ];

  int get _addableCount =>
      widget.devices.where((d) => _kindOf(d) == AddRowKind.addable).length;

  /// The card still holds the login saved from the last add.
  bool get _lastUsed {
    final s = ref.read(appSettingsProvider);
    return (s.lastProjectorLogin.isNotEmpty ||
            s.lastProjectorPassword.isNotEmpty) &&
        _login.text == s.lastProjectorLogin &&
        _password.text == s.lastProjectorPassword;
  }

  // The popover of a row's pencil.

  void _openEditor(AddRowData row) {
    if (_phase != _Phase.ready) return;
    final key = addMacKey(row.device.mac);
    final own = _own[key];
    _ownLogin.text = own?.login ?? '';
    _ownPassword.text = own?.password ?? '';
    // The Enter that pressed the pencil may still be down when the popover's
    // login takes the focus: its repeats must not use the login unseen.
    _keyGuard.record();
    // A row cut by the table's edge shows whole before the popover is placed
    // against it, and the jump is the same frame's: nothing paints in between.
    _showRow(key);
    setState(() => _editing = key);
    // The card's login field already has the focus, so the popover's own
    // autofocus would not take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing == key) _ownLoginFocus.requestFocus();
    });
  }

  int _rowIndex(String key) =>
      widget.devices.indexWhere((d) => addMacKey(d.mac) == key);

  /// Scrolls the row of [key] fully into the table's viewport, no animation.
  void _showRow(String key) {
    if (!_tableScroll.hasClients) return;
    final position = _tableScroll.position;
    final top = _rowIndex(key) * kAddRowHeight;
    final bottom = top + kAddRowHeight;
    if (top < position.pixels) {
      position.jumpTo(top);
    } else if (bottom > position.pixels + position.viewportDimension) {
      position.jumpTo(bottom - position.viewportDimension);
    }
  }

  void _closeEditor() {
    final key = _editing;
    if (key == null) return;
    // The Enter or Space that used or cancelled it may still be down: the
    // pencil that gets the focus must not take its repeats and open it again.
    _keyGuard.record();
    setState(() => _editing = null);
    // The popover's fields are gone: the pencil that opened it gets the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pencils[key]?.requestFocus();
    });
  }

  void _useOwn() {
    final key = _editing;
    if (key == null) return;
    final login = _ownLogin.text;
    final password = _ownPassword.text;
    // Nothing typed is the login above again, not a login of nothing.
    if (login.isEmpty && password.isEmpty) {
      _own.remove(key);
    } else {
      _own[key] = (login: login, password: password);
    }
    _closeEditor();
  }

  void _revertOwn() {
    final key = _editing;
    if (key == null) return;
    _own.remove(key);
    _closeEditor();
  }

  // The add.

  /// Enter in the card's fields presses Add to project, as it does in Add
  /// Projectors and Configure; `_add` ignores it while the button is off.
  void _addFromCard() => unawaited(_add());

  Future<void> _add() async {
    if (_openLock.locked || _phase != _Phase.ready || _editing != null) return;
    _projectIps = _currentIps();
    final addable = [
      for (final d in widget.devices)
        if (_kindOf(d) == AddRowKind.addable) d,
    ];
    if (addable.isEmpty) return;
    final choices = {for (final d in addable) addMacKey(d.mac): _choiceOf(d)};
    final protocol = ref.read(protocolServiceProvider);
    setState(() {
      _phase = _Phase.checking;
      for (final d in addable) {
        _phases[addMacKey(d.mac)] = AddRowPhase.waiting;
      }
    });
    final answers = <String, Map<String, dynamic>?>{};
    await runLimited<void>([
      for (final d in addable)
        () async {
          final key = addMacKey(d.mac);
          if (mounted) {
            setState(() => _phases[key] = AddRowPhase.checking);
          }
          final login = choices[key]!.login;
          Map<String, dynamic>? answer;
          try {
            answer = await protocol.probeProjector(
              d.ipAddress!,
              kAddPort,
              login.login,
              login.password,
            );
          } catch (e, stack) {
            // A unit that cannot be asked is added as offline, like one
            // that does not answer; the dialog must not wait on it for ever.
            AppLog.error('Add selected', e, stack);
          }
          answers[key] = answer;
          if (mounted) {
            setState(() {
              _phases[key] = AddRowPhase.checked;
              _words[key] = addStatusWord(answer);
            });
          }
        },
    ], kAddCheckConcurrency);
    if (!mounted) return;
    _finish(addable, choices);
  }

  /// Adds every unit that is still outside the project, in one step.
  void _finish(
    List<EasyntDevice> checked,
    Map<String, AddLoginChoice> choices,
  ) {
    // The project cannot change under a modal dialog, but an IP that is in it
    // by now is never added twice.
    _projectIps = _currentIps();
    final kinds = {
      for (final d in widget.devices) addMacKey(d.mac): _kindOf(d),
    };
    final configs = <Map<String, dynamic>>[];
    final added = <String>{};
    var usedCard = false;
    for (final d in checked) {
      final key = addMacKey(d.mac);
      if (kinds[key] != AddRowKind.addable) continue;
      final choice = choices[key]!;
      configs.add({
        'ip': d.ipAddress,
        'name': d.model,
        'port': kAddPort,
        'login': choice.login.login,
        'password': choice.login.password,
        'status': _words[key],
      });
      added.add(key);
      if (choice.source == AddLoginSource.card) usedCard = true;
    }
    if (configs.isNotEmpty) {
      ref.read(workspaceProvider.notifier).addProjectors(configs);
    }
    // The card's login is the "last used" one only when a unit took it.
    if (usedCard) {
      ref
          .read(appSettingsProvider.notifier)
          .setLastProjectorLogin(_login.text, _password.text);
    }
    final summary = addSummary(
      added: added.length,
      total: widget.devices.length,
      wrongLogin: [
        for (final k in added)
          if (_words[k] == 'auth_error') k,
      ].length,
      offline: [
        for (final k in added)
          if (_words[k] == 'offline') k,
      ].length,
      skipped: widget.devices.length - added.length,
    );
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: summary.problems
                ? LogSeverity.warning
                : LogSeverity.success,
            type: LogEventType.command,
            message: addLogText(summary),
          ),
        );
    // The Enter that pressed Add to project may still be down: it must not
    // press the Done that takes the focus now.
    _keyGuard.record();
    _outcomeLock.lock();
    setState(() {
      _finalKinds = kinds;
      _added.addAll(added);
      _summary = summary;
      _phase = _Phase.outcome;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _primaryFocus.requestFocus();
    });
  }

  // Closing.

  void _close() {
    if (_phase == _Phase.checking) return;
    Navigator.of(context).pop(_phase == _Phase.outcome ? {..._added} : null);
  }

  /// Done: the outcome stays up for the double-click interval.
  void _done() {
    if (_outcomeLock.locked) return;
    _close();
  }

  /// Escape or a click on the barrier: the popover first, then the dialog.
  void _onPopRequest() {
    if (_openLock.locked || _outcomeLock.locked) return;
    if (_phase == _Phase.checking) return;
    if (_editing != null) {
      _closeEditor();
      return;
    }
    _close();
  }

  // Layout.

  String get _message {
    final total = widget.devices.length;
    return switch (_phase) {
      _Phase.ready => addReadyMessage(_addableCount, total),
      _Phase.checking => addCheckingMessage(
        _phases.values.where((p) => p == AddRowPhase.checked).length,
        _phases.length,
      ),
      _Phase.outcome => kAddOutcomeMessage,
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final checking = _phase == _Phase.checking;
    final outcome = _phase == _Phase.outcome;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = math.min(_width, constraints.maxWidth);
          final compact = width < _width;
          return SizedBox(
            key: const ValueKey('easynt-add-dialog'),
            width: width,
            height: math.min(_height, constraints.maxHeight),
            // Escape and a click on the barrier end here, whatever has focus:
            // every such pop is held back and decided in [_onPopRequest].
            child: PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _onPopRequest();
              },
              child: Stack(
                key: _stackKey,
                children: [
                  // The popover holds the focus and the clicks while it is
                  // open: Tab cycles inside it, and nothing behind it (a
                  // pencil under it, the card, the footer) can be reached or
                  // pressed, so a typed login is never dropped by a click or
                  // key aimed at something it covers.
                  ExcludeFocus(
                    excluding: _editing != null,
                    child: IgnorePointer(
                      ignoring: _editing != null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DialogTitleBar(
                            icon: Icons.videocam_outlined,
                            title: addDialogTitle(widget.devices.length),
                            subtitle: 'Selected in Projector Network Setup',
                            plainSubtitle: true,
                            onClose: _close,
                            closeEnabled: !checking,
                          ),
                          Expanded(
                            child: Padding(
                              key: _bodyKey,
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                20,
                                24,
                                16,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  outcome
                                      ? AddSummaryCard(summary: _summary!)
                                      : AddLoginCard(
                                          login: _login,
                                          password: _password,
                                          guard: _keyGuard,
                                          lastUsed: _lastUsedShown,
                                          busy: checking,
                                          onSubmitted: _addFromCard,
                                        ),
                                  const SizedBox(height: 14),
                                  Expanded(
                                    child: AddTable(
                                      rows: _rows,
                                      results: checking || outcome,
                                      outcome: outcome,
                                      compact: compact,
                                      scroll: _tableScroll,
                                      listKey: _listKey,
                                      editing: _editing,
                                      pencilFocus: _pencilFocus,
                                      guard: _keyGuard,
                                      onEdit: _openEditor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          _footer(cs),
                        ],
                      ),
                    ),
                  ),
                  if (_editing != null)
                    // The layout reads the row's place while the stack lays
                    // out, so the first paint is already at its place and a
                    // resize puts it right again.
                    Positioned.fill(
                      child: CustomSingleChildLayout(
                        delegate: _PopoverLayout(
                          stack: _stackKey,
                          body: _bodyKey,
                          footer: _footerKey,
                          list: _listKey,
                          scroll: _tableScroll,
                          rowIndex: _rowIndex(_editing!),
                          width: _popoverWidth,
                          right: _popoverRight,
                          gap: _popoverGap,
                          edge: _popoverEdge,
                        ),
                        child: AddOwnLoginPopover(
                          unitName: widget.devices
                              .firstWhere((d) => addMacKey(d.mac) == _editing)
                              .name,
                          revertsToSetJustNow: widget.setJustNow.containsKey(
                            _editing,
                          ),
                          login: _ownLogin,
                          password: _ownPassword,
                          loginFocus: _ownLoginFocus,
                          passwordFocus: _ownPasswordFocus,
                          guard: _keyGuard,
                          onUse: _useOwn,
                          onCancel: _closeEditor,
                          onRevert: _revertOwn,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _footer(ColorScheme cs) {
    final checking = _phase == _Phase.checking;
    final outcome = _phase == _Phase.outcome;
    final canAdd = _phase == _Phase.ready && _editing == null && _hasAddable;
    // No colour fade when a button turns on or off: a colour that animates is
    // a flash.
    const noFade = ButtonStyle(animationDuration: Duration.zero);
    return DialogFooter(
      key: _footerKey,
      minHeight: DialogFooter.heightWithButton,
      message: Row(
        children: [
          if (checking) ...[
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: cs.primary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              _message,
              key: const ValueKey('add-message'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      actions: [
        if (!outcome)
          RingFocus(
            radius: RingFocus.buttonRadius,
            child: TextButton(
              key: const ValueKey('add-cancel'),
              style: RingFocus.style(),
              onPressed: checking ? null : _close,
              child: const Text('Cancel'),
            ),
          ),
        // Add to project and Done keep one width, so the button never moves.
        StableSize(
          key: const ValueKey('add-primary-slot'),
          widest: FilledButton.icon(
            onPressed: null,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add to project'),
          ),
          child: ActivationKeyGuarded(
            guard: _keyGuard,
            child: RingFocus(
              radius: RingFocus.buttonRadius,
              child: outcome
                  ? FilledButton(
                      key: const ValueKey('add-primary'),
                      focusNode: _primaryFocus,
                      style: RingFocus.style(noFade),
                      onPressed: _done,
                      child: const Text('Done'),
                    )
                  : FilledButton.icon(
                      key: const ValueKey('add-primary'),
                      focusNode: _primaryFocus,
                      style: RingFocus.style(noFade),
                      onPressed: canAdd ? _add : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add to project'),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  bool get _hasAddable => _addableCount > 0;
}

/// Puts the own login popover under its row, or over it when the footer is in
/// the way, inside the body between the title bar and the footer. It reads the
/// boxes the stack has laid out before it, so the row's place is this frame's.
class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout({
    required this.stack,
    required this.body,
    required this.footer,
    required this.list,
    required this.scroll,
    required this.rowIndex,
    required this.width,
    required this.right,
    required this.gap,
    required this.edge,
  });

  final GlobalKey stack;

  /// The body's top is the title bar's bottom; the footer's top is the body's
  /// bottom. Only offsets are read: a box's size is its parent's to read while
  /// the stack lays out.
  final GlobalKey body;
  final GlobalKey footer;
  final GlobalKey list;
  final ScrollController scroll;
  final int rowIndex;
  final double width;
  final double right;
  final double gap;

  /// The least the popover keeps from the dialog's top and bottom edges when
  /// it has to leave the body.
  final double edge;

  double _topOf(GlobalKey key) {
    final stackBox = stack.currentContext!.findRenderObject()! as RenderBox;
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero, ancestor: stackBox).dy;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: constraints.maxHeight - 2 * edge,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final areaTop = _topOf(body);
    final areaBottom = _topOf(footer);
    final rowTop =
        _topOf(list) + rowIndex * kAddRowHeight - scroll.position.pixels;
    final rowBottom = rowTop + kAddRowHeight;
    final lowest = math.max(areaTop, areaBottom - gap - childSize.height);
    final below = rowBottom + gap;
    final above = rowTop - gap - childSize.height;
    final double top;
    if (below <= lowest) {
      top = below;
    } else if (above >= areaTop) {
      top = above;
    } else {
      // The title bar and the footer are inert while the popover is open, so
      // it may lie over them rather than over its own row: the side of the row
      // with more room in the whole dialog, if the popover fits there.
      final roomBelow = size.height - edge - below;
      final roomAbove = rowTop - gap - edge;
      final fitsBelow = roomBelow >= childSize.height;
      final fitsAbove = roomAbove >= childSize.height;
      if (fitsBelow && (roomBelow >= roomAbove || !fitsAbove)) {
        top = below;
      } else if (fitsAbove) {
        top = above;
      } else {
        top = below.clamp(areaTop, lowest).toDouble();
      }
    }
    return Offset(size.width - right - width, top);
  }

  // The delegate is rebuilt with the dialog and the geometry it reads lives in
  // render objects, so there is nothing cheaper to compare.
  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) => true;
}
