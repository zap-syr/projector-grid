import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/panasonic_protocol_service.dart';
import '../../domain/alignment.dart';
import '../../domain/log_event.dart';
import '../../domain/projector_node.dart';
import '../../domain/shutter_commands.dart';
import '../../domain/shutter_settling.dart';
import '../../domain/test_patterns.dart';
import '../widgets/dialog_title_bar.dart' show projectorLabel;
import 'app_settings_provider.dart';
import 'event_log_provider.dart';
import 'protocol_service_provider.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'alignment_provider.g.dart';

class AlignmentState {
  final bool active;

  /// Entry (reading every projector's state) or exit (restoring it) is in
  /// progress.
  final bool busy;

  /// Projectors the mode manages: those in scope that answered on entry.
  final Set<String> scope;

  final String? focusedId;
  final AlignmentPreset preset;
  final String focusedPattern;

  /// Null = same as focused.
  final String? othersPattern;
  final bool showNeighbours;
  final bool includeDiagonals;
  final bool showAll;
  final AlignmentStepOrder stepOrder;
  final Set<String> manualNeighbours;
  final Map<String, AlignmentRole> roles;

  const AlignmentState({
    this.active = false,
    this.busy = false,
    this.scope = const {},
    this.focusedId,
    required this.preset,
    required this.focusedPattern,
    required this.othersPattern,
    required this.showNeighbours,
    required this.includeDiagonals,
    this.showAll = false,
    required this.stepOrder,
    this.manualNeighbours = const {},
    this.roles = const {},
  });

  AlignmentState copyWith({
    bool? active,
    bool? busy,
    Set<String>? scope,
    String? focusedId,
    AlignmentPreset? preset,
    String? focusedPattern,
    String? othersPattern,
    bool clearOthersPattern = false,
    bool? showNeighbours,
    bool? includeDiagonals,
    bool? showAll,
    AlignmentStepOrder? stepOrder,
    Set<String>? manualNeighbours,
    Map<String, AlignmentRole>? roles,
  }) => AlignmentState(
    active: active ?? this.active,
    busy: busy ?? this.busy,
    scope: scope ?? this.scope,
    focusedId: focusedId ?? this.focusedId,
    preset: preset ?? this.preset,
    focusedPattern: focusedPattern ?? this.focusedPattern,
    othersPattern: clearOthersPattern
        ? null
        : (othersPattern ?? this.othersPattern),
    showNeighbours: showNeighbours ?? this.showNeighbours,
    includeDiagonals: includeDiagonals ?? this.includeDiagonals,
    showAll: showAll ?? this.showAll,
    stepOrder: stepOrder ?? this.stepOrder,
    manualNeighbours: manualNeighbours ?? this.manualNeighbours,
    roles: roles ?? this.roles,
  );
}

/// What entry captured for one projector, so exit can put it back. The
/// connection details are copied too: a card deleted (or a project closed)
/// mid-mode must still be restorable.
class _Managed {
  /// The [WorkspaceNotifier.projectGeneration] the card belongs to: a copy of
  /// the project has cards with the same ids for other projectors.
  final int project;
  final String id;
  final String name;
  final String ip;
  final int port;
  final String login;
  final String password;
  final bool wasOpen;
  final String? pattern;

  /// Non-zero fade times that were zeroed for the mode; null if untouched.
  final ShutterFade? fade;

  const _Managed({
    required this.project,
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    required this.login,
    required this.password,
    required this.wasOpen,
    required this.pattern,
    required this.fade,
  });
}

/// Alignment mode: one focused projector open with
/// its pattern, neighbours or everyone optionally open with the Others
/// pattern, the rest of the scope closed. Holds no widget state so the web
/// API can drive the same methods.
@Riverpod(keepAlive: true)
class AlignmentNotifier extends _$AlignmentNotifier {
  // Entry reads 4 registers per projector; 8 projectors at a time keeps the
  // burst well inside the batch cap from the panasonic-ntcontrol skill.
  static const _captureConcurrency = 8;

  late PanasonicProtocolService _protocol;
  final Map<String, _Managed> _managed = {};

  /// What each managed projector shows, as far as the mode knows.
  final Map<String, KnownOutput> _applied = {};

  /// Projectors whose shutter was changed from outside the mode (keys,
  /// buttons, OSC, the Web page): left as they are until the mode changes.
  final Set<String> _byHand = {};

  /// Counts those changes per projector, so a shutter command of the mode's
  /// own that was under way during one is not taken for the last word.
  final Map<String, int> _outsideChanges = {};

  /// IPs whose fade restore belongs to the running session, and the writes of
  /// waiting fades that are out, per IP. The pending-restore sweep leaves both
  /// alone.
  final Set<String> _sessionIps = {};
  final Map<String, Future<void>> _restores = {};

  /// Tries of a waiting fade that good polls started in a row, per IP. A
  /// projector that keeps refusing (in standby, say) would otherwise get a
  /// send and a log line at every poll for as long as it does.
  final Map<String, int> _pollTries = {};
  static const _maxPollTries = 3;

  /// Projectors whose command loop is running (see [_reconcile]), and the
  /// loops themselves so exit can wait for them.
  final Set<String> _syncing = {};
  final Map<String, Future<void>> _syncs = {};

  /// The cards entry is reading, each with its project, and their addresses.
  /// Null once they are read, or when entry was stopped meanwhile.
  Map<(int project, String id), String>? _reading;

  /// The last entry or exit, for [leaveForClose] to wait for.
  Future<void>? _underWay;

  /// Completed by [leaveForClose] to stop the entry under way while it writes.
  Completer<void> _entryStop = Completer<void>();

  @override
  AlignmentState build() {
    _protocol = ref.read(protocolServiceProvider);
    ref.listen(workspaceProvider, (_, nodes) => _onNodesChanged(nodes));
    ref.listen(
      selectionProvider,
      (_, selected) => _keepFocusSelected(selected),
    );
    final workspace = ref.read(workspaceProvider.notifier);
    final outside = workspace.shutterCommands.listen(_onShutterCommand);
    ref.onDispose(outside.cancel);
    // A projector that answers again may have no change to show for it.
    final polls = workspace.goodPolls.listen(
      (poll) => _restorePendingFades(
        ref.read(workspaceProvider).where((n) => n.id == poll.nodeId),
        byPoll: true,
      ),
    );
    ref.onDispose(polls.cancel);
    final settings = ref.read(appSettingsProvider);
    return AlignmentState(
      preset: settings.alignmentPreset,
      focusedPattern: settings.alignmentFocusedPattern,
      othersPattern: settings.alignmentOthersPattern,
      showNeighbours: settings.alignmentShowNeighbours,
      includeDiagonals: settings.alignmentDiagonals,
      stepOrder: settings.alignmentStepOrder,
    );
  }

  // ── Enter / exit ─────────────────────────────────────────────────────────

  Future<void> toggle() => state.active ? exit() : enter();

  /// Scope is the selection when two or more cards are selected, otherwise
  /// every projector. The focused projector is the first selected one in
  /// step order, or the first overall. [selection] replaces the app's
  /// selection (the web page has its own).
  Future<void> enter({Set<String>? selection}) {
    if (state.active || state.busy) return Future.value();
    return _underWay = _enter(selection);
  }

  Future<void> _enter(Set<String>? selection) async {
    final stop = _entryStop = Completer<void>();
    final nodes = ref.read(workspaceProvider);
    final appSelection = ref.read(selectionProvider);
    final selected = selection ?? appSelection;
    final scopeNodes = selected.length >= 2
        ? nodes.where((n) => selected.contains(n.id)).toList()
        : nodes;
    final reachable = scopeNodes.where(_isReachable).toList();
    if (reachable.isEmpty) {
      _log(LogSeverity.warning, 'Alignment mode: no online projectors');
      return;
    }

    state = state.copyWith(busy: true);
    _pollTries.clear();
    final project = _project();
    final reading = _reading = {
      for (final n in reachable) (project, n.id): n.ipAddress,
    };
    final read = await _captureAll(reachable, reading);
    if (!ref.mounted || !identical(_reading, reading)) return;
    _reading = null;
    // A card deleted while it was read stays out of the mode.
    final present = {for (final n in ref.read(workspaceProvider)) n.id};
    final captured = read.where((m) => present.contains(m.id)).toList();
    if (captured.isEmpty) {
      state = state.copyWith(busy: false);
      _log(LogSeverity.error, 'Alignment mode: no projector answered');
      return;
    }
    for (final m in captured) {
      _managed[m.id] = m;
      _applied[m.id] = (open: m.wasOpen, pattern: m.pattern);
      _sessionIps.add(m.ip);
    }
    final writes = {
      for (final m in captured)
        if (m.fade != null) m.id: _zeroFade(m),
    };
    await Future.any([Future.wait(writes.values), stop.future]);
    if (!ref.mounted) return;
    // Only fades were written: a shutter changed meanwhile is not the mode's
    // to put back.
    if (stop.isCompleted) return _restoreAll(outputs: false, after: writes);

    final order = _order();
    if (order.isEmpty) return _restoreAll();
    final focusedId =
        order.where((n) => selected.contains(n.id)).firstOrNull?.id ??
        order.first.id;
    final scope = _managed.keys.toSet();
    state = state.copyWith(
      active: true,
      busy: false,
      scope: scope,
      focusedId: focusedId,
      showAll: false,
      manualNeighbours: const {},
    );
    ref.read(selectionProvider.notifier).selectOnly(focusedId);
    final skipped = scopeNodes.length - scope.length;
    _log(
      LogSeverity.info,
      'Alignment mode on, ${scope.length} projector(s)'
      '${skipped > 0 ? ', $skipped offline or not answering skipped' : ''}',
    );
    _updateRoles();
  }

  /// Puts every managed projector's shutter, pattern and shutter fade back
  /// to what entry captured.
  Future<void> exit() {
    if (!state.active) return Future.value();
    return _underWay = _exit();
  }

  Future<void> _exit() async {
    state = state.copyWith(active: false, busy: true, roles: const {});
    // Each projector follows its own loop only: a command one of them never
    // answers must not keep the others from being put back.
    final loops = Map.of(_syncs);
    _syncs.clear();
    await _restoreAll(after: loops);
  }

  /// Leaves the mode because the app is closing, however far it got. An
  /// active mode is left as by [exit] and an exit under way is waited for.
  /// An entry that still reads ends at once, as nothing is written yet. One
  /// that writes the fades sends no further one to 0 and puts back what it
  /// changed, each projector as soon as its own write has returned. Null when
  /// there is nothing to wait for; asked again about the same leave, the same
  /// future.
  Future<void>? leaveForClose() {
    if (state.active) return exit();
    if (!state.busy) return null;
    if (_reading != null) {
      _reading = null;
      state = state.copyWith(busy: false);
      return null;
    }
    if (!_entryStop.isCompleted) _entryStop.complete();
    return _underWay;
  }

  /// [outputs]: shutter and pattern too, not only the fade. [after]: per
  /// projector id, what is still sending to it and its restore has to
  /// follow.
  Future<void> _restoreAll({
    bool outputs = true,
    Map<String, Future<void>> after = const {},
  }) async {
    final managed = _managed.values.toList();
    final restored = await Future.wait(
      managed.map((m) async {
        await after[m.id];
        return _restore(m, outputs: outputs);
      }),
    );
    if (!ref.mounted) return;
    _managed.clear();
    _applied.clear();
    _byHand.clear();
    _outsideChanges.clear();
    _sessionIps.clear();
    state = AlignmentState(
      preset: state.preset,
      focusedPattern: state.focusedPattern,
      othersPattern: state.othersPattern,
      showNeighbours: state.showNeighbours,
      includeDiagonals: state.includeDiagonals,
      stepOrder: state.stepOrder,
    );
    final failed = [
      for (final (i, m) in managed.indexed)
        if (!restored[i]) projectorLabel(m.name, m.ip),
    ];
    if (failed.isEmpty) {
      _log(LogSeverity.info, 'Alignment mode off, projectors restored');
    } else {
      _log(
        LogSeverity.warning,
        'Alignment mode off, not restored: ${failed.join(', ')}',
      );
    }
  }

  // ── Navigation ───────────────────────────────────────────────────────────

  void focus(String id) {
    if (!state.active || !_managed.containsKey(id)) return;
    // Focus first: the selection guard (_keepFocusSelected) snaps any other
    // selection back to the focused projector.
    if (id != state.focusedId) {
      state = state.copyWith(focusedId: id);
      _updateRoles();
    }
    ref.read(selectionProvider.notifier).selectOnly(id);
  }

  void next() => _step(1);
  void previous() => _step(-1);

  void _step(int delta) {
    if (!state.active) return;
    final order = _order();
    if (order.isEmpty) return;
    final index = order.indexWhere((n) => n.id == state.focusedId);
    focus(order[(index + delta) % order.length].id);
  }

  List<ProjectorNode> _order() => alignmentOrder(
    ref.read(workspaceProvider).where(_manages),
    state.stepOrder,
  );

  /// Only reorders the steps: the focus, roles and shutters stay as they are.
  void setStepOrder(AlignmentStepOrder order) {
    if (order == state.stepOrder) return;
    state = state.copyWith(stepOrder: order);
    ref.read(appSettingsProvider.notifier).setAlignmentStepOrder(order);
  }

  // ── Toggles & patterns ───────────────────────────────────────────────────

  void toggleShowAll() {
    if (!state.active) return;
    state = state.copyWith(showAll: !state.showAll);
    _updateRoles();
  }

  void toggleNeighbours() {
    state = state.copyWith(showNeighbours: !state.showNeighbours);
    ref
        .read(appSettingsProvider.notifier)
        .setAlignmentShowNeighbours(state.showNeighbours);
    _updateRoles();
  }

  void toggleDiagonals() {
    state = state.copyWith(includeDiagonals: !state.includeDiagonals);
    ref
        .read(appSettingsProvider.notifier)
        .setAlignmentDiagonals(state.includeDiagonals);
    _updateRoles();
  }

  /// Ctrl+click: adds a card the geometry rule missed, or hides one it
  /// found. Kept until exit.
  void toggleManualNeighbour(String id) {
    if (!state.active || id == state.focusedId || !_managed.containsKey(id)) {
      return;
    }
    final next = Set<String>.of(state.manualNeighbours);
    if (!next.remove(id)) next.add(id);
    state = state.copyWith(manualNeighbours: next);
    _updateRoles();
  }

  /// Switches the task; its defaults replace the patterns, except Custom
  /// which keeps them.
  void setPreset(AlignmentPreset preset) {
    final focused = preset.defaultFocused ?? state.focusedPattern;
    final others = preset == AlignmentPreset.custom
        ? state.othersPattern
        : preset.defaultOthers;
    _setPatterns(preset, focused, others);
  }

  void setFocusedPattern(String code) =>
      _setPatterns(state.preset, code, state.othersPattern);

  /// [code] null = same as focused.
  void setOthersPattern(String? code) =>
      _setPatterns(state.preset, state.focusedPattern, code);

  void _setPatterns(AlignmentPreset preset, String focused, String? others) {
    state = state.copyWith(
      preset: preset,
      focusedPattern: focused,
      othersPattern: others,
      clearOthersPattern: others == null,
    );
    ref
        .read(appSettingsProvider.notifier)
        .setAlignmentPatterns(preset: preset, focused: focused, others: others);
    _byHand.clear();
    _reconcile();
  }

  // ── Roles & commands ─────────────────────────────────────────────────────

  void _onNodesChanged(List<ProjectorNode> nodes) {
    // At once: the reads can wait seconds for a projector that dropped off.
    if (_reading case final reading?
        when !nodes.any((n) => reading.containsKey((_project(), n.id)))) {
      _reading = null;
      state = state.copyWith(busy: false);
      _log(
        LogSeverity.warning,
        'Alignment mode not entered: its projectors are no longer open',
      );
    }
    // After that: an entry that is over holds no fade back.
    _restorePendingFades(nodes);
    if (!state.active) return;
    // A deleted focused card moves the focus on. The mode ends when nothing
    // managed is left, as when another project (or the same file) is opened.
    final present = nodes.where(_manages).toList();
    if (present.isEmpty) {
      unawaited(exit());
      return;
    }
    if (!present.any((n) => n.id == state.focusedId)) {
      state = state.copyWith(
        focusedId: alignmentOrder(present, state.stepOrder).first.id,
      );
    }
    _updateRoles(byNodes: true);
  }

  /// A shutter command from outside the mode. While it is under way, and when
  /// its outcome stays unknown, the shutter counts as unknown.
  void _onShutterCommand(({String nodeId, bool? open}) e) {
    final current = _applied[e.nodeId];
    if (current == null || _managed[e.nodeId]?.project != _project()) return;
    _applied[e.nodeId] = (open: e.open, pattern: current.pattern);
    _outsideChanges.update(e.nodeId, (n) => n + 1, ifAbsent: () => 1);
    if (e.open == null) {
      _byHand.add(e.nodeId);
    } else if (!_byHand.contains(e.nodeId)) {
      // The mode changed before the answer came: its word is the later one.
      _reconcile();
    }
  }

  /// The control bar acts on the selection, so in the mode the focused
  /// projector stays the one selected card: a click on empty canvas,
  /// Ctrl+D, Ctrl+A or a marquee drag snaps back to it.
  void _keepFocusSelected(Set<String> selected) {
    final focusedId = state.focusedId;
    if (!state.active || focusedId == null) return;
    if (selected.length == 1 && selected.contains(focusedId)) return;
    ref.read(selectionProvider.notifier).selectOnly(focusedId);
  }

  /// [byNodes]: the cards changed, not the mode. That ends a change by hand
  /// only where it gives the projector another role.
  void _updateRoles({bool byNodes = false}) {
    if (!state.active) return;
    final roles = alignmentRoles(
      nodes: ref.read(workspaceProvider),
      scope: state.scope,
      focusedId: state.focusedId!,
      showAll: state.showAll,
      showNeighbours: state.showNeighbours,
      includeDiagonals: state.includeDiagonals,
      manualNeighbours: state.manualNeighbours,
    );
    _byHand.removeWhere((id) => !byNodes || roles[id] != state.roles[id]);
    if (!_sameRoles(roles, state.roles)) {
      state = state.copyWith(roles: roles);
    }
    _reconcile();
  }

  static bool _sameRoles(
    Map<String, AlignmentRole> a,
    Map<String, AlignmentRole> b,
  ) => a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  /// Brings projectors in line with [AlignmentState.roles]. Each projector
  /// has its own loop, so one that stopped answering (a send can take ~9 s
  /// to time out) never holds up the others. A loop re-reads the target
  /// before every command: fast `<` / `>` presses only move the target, the
  /// loop sends at most the difference to wherever it ended up, and
  /// commands on one projector never interleave.
  void _reconcile() {
    for (final id in _managed.keys) {
      if (_syncing.add(id)) _syncs[id] = _syncLoop(id);
    }
  }

  Future<void> _syncLoop(String id) async {
    final m = _managed[id]!;
    // Every exit clears [_syncing] in the same synchronous step that decided
    // there's nothing more to send; any later change then starts a new loop.
    // Clearing it after an await instead would leave a gap where a change
    // finds the loop still marked running, is skipped, and never gets sent.
    while (ref.mounted) {
      final cmd = _nextCommand(id);
      if (cmd == null) {
        _syncing.remove(id);
        return;
      }
      final more = isShutterCommand(cmd)
          ? await _inShutterQueue(m, () => _sendNext(m))
          : await _sendNext(m);
      if (!more) return;
    }
  }

  /// What brings the projector closer to its role, or null when it is there.
  String? _nextCommand(String id) {
    final role = state.active ? state.roles[id] : null;
    if (role == null) return null;
    final target = outputFor(
      role,
      focusedPattern: state.focusedPattern,
      othersPattern: state.othersPattern,
    );
    final applied = _applied[id]!;
    return commandsFor(
      _byHand.contains(id)
          ? (open: target.open, pattern: applied.pattern)
          : applied,
      target,
    ).firstOrNull;
  }

  /// Sends [_nextCommand] as it is now: in the queue the change by hand before
  /// it has shown where it leads. False ends the loop of [m].
  Future<bool> _sendNext(_Managed m) async {
    final id = m.id;
    if (!ref.mounted) return false;
    final cmd = _nextCommand(id);
    if (cmd == null) return true;
    final outside = _outsideChanges[id];
    final ok = await _send(m, cmd);
    // A refused command leaves the output as it was known. After a call that
    // threw nobody knows it, so the next change or the exit says it outright.
    if (ok != false) {
      final current = _applied[id]!;
      final open = ok != null && outside == _outsideChanges[id]
          ? cmd == 'OSH:0'
          : null;
      _applied[id] = cmd.startsWith('OTS:')
          ? (open: current.open, pattern: ok == null ? null : cmd)
          : (open: open, pattern: current.pattern);
    }
    // A failure is logged by _send; stop rather than retry in a tight loop:
    // the next change to the mode tries again.
    if (ok != true) _syncing.remove(id);
    return ok ?? false;
  }

  Future<T> _inShutterQueue<T>(_Managed m, Future<T> Function() task) =>
      ref.read(workspaceProvider.notifier).inShutterQueue(m.ip, m.port, task);

  /// A call of the protocol service that throws, as every call that is out
  /// does when its worker dies, counts as one that failed: null. [again] makes
  /// it once more, which the new worker takes.
  Future<T?> _guarded<T>(
    Future<T> Function() call, {
    bool again = false,
  }) async {
    try {
      return await call();
    } catch (e, stack) {
      AppLog.error('Alignment mode', e, stack);
      return again && ref.mounted ? _guarded(call) : null;
    }
  }

  /// True when the projector took [cmd], false when it did not, null when the
  /// call threw: then nobody knows whether it arrived.
  Future<bool?> _send(_Managed m, String cmd, {bool again = false}) async {
    final ok = await _guarded(
      () => _protocol.sendCommand(m.ip, m.port, m.login, m.password, cmd),
      again: again,
    );
    // Also what keeps the callers' own follow-ups (state reads, log lines)
    // off a disposed container: they only run on a true result or after this.
    if (!ref.mounted) return false;
    if (ok ?? false) {
      if (m.project == _project()) {
        ref.read(workspaceProvider.notifier).noteCommandSent(m.id, cmd);
      }
    } else {
      _log(
        LogSeverity.error,
        'Failed: ${commandLabel(cmd)}',
        ip: m.ip,
        name: m.name,
      );
    }
    return ok;
  }

  // ── Capture / restore ────────────────────────────────────────────────────

  static bool _isReachable(ProjectorNode n) =>
      n.connectionStatus == ConnectionStatus.connected ||
      n.connectionStatus == ConnectionStatus.unprotected;

  Future<List<_Managed>> _captureAll(
    List<ProjectorNode> nodes,
    Map<(int project, String id), String> reading,
  ) async {
    final project = reading.keys.first.$1;
    final results = <_Managed>[];
    for (var i = 0; i < nodes.length; i += _captureConcurrency) {
      final batch = nodes.skip(i).take(_captureConcurrency);
      // A projector whose read threw could not be read: it stays out.
      final captured = await Future.wait(
        batch.map((n) => _guarded(() => _capture(n, project))),
      );
      // A stopped entry reads no further.
      if (!ref.mounted || project != _project()) break;
      if (!identical(_reading, reading)) break;
      results.addAll(captured.nonNulls);
    }
    return results;
  }

  /// Null when the shutter or the test pattern can't be read, or nobody can
  /// say yet where the last command to the shutter leads: without that the
  /// projector can't be restored, so it stays out of the mode.
  Future<_Managed?> _capture(ProjectorNode n, int project) async {
    Future<String?> query(String cmd) =>
        _protocol.sendRawCommand(n.ipAddress, n.port, n.login, n.password, cmd);
    final workspace = ref.read(workspaceProvider.notifier);
    // Waits for the commands given before, but keeps none waiting itself.
    await workspace.inShutterQueue(n.ipAddress, n.port, () async {});
    if (!ref.mounted) return null;
    final mark = workspace.shutterMark(n.id);
    final shutter = shutterOpenIn(await query('QSH'));
    if (shutter == null) return null;
    var pattern = parseTestPattern(await query('QTS'));
    // Asked once more, with short timeouts: a projector that went away after
    // the shutter reply must not cost a second full one.
    pattern ??= parseTestPattern(
      await _protocol.sendQuickQuery(
        n.ipAddress,
        n.port,
        n.login,
        n.password,
        'QTS',
      ),
    );
    if (pattern == null) return null;
    // A waiting fade that is being written has to be through before the fades
    // are read.
    if (_restores[n.ipAddress] case final write?) {
      await write;
      if (!ref.mounted || project != _project()) return null;
    }
    final fadeIn = parseShutterFade(await query('QVX:SEFS1'));
    final fadeOut = parseShutterFade(await query('QVX:SEFS2'));
    final zeroed =
        fadeIn != null &&
        fadeOut != null &&
        !(isZeroFade(fadeIn) && isZeroFade(fadeOut));
    if (!ref.mounted || project != _project()) return null;
    // A fade that still waits is the projector's own, whatever was just read:
    // none of it may be back yet, or only half.
    final waiting = ref
        .read(appSettingsProvider)
        .pendingFadeRestores[n.ipAddress];
    // A shutter on its way to open still answers that it is closed.
    final wasOpen = workspace.shutterOpenSince(n, mark, read: shutter);
    if (wasOpen == null) return null;
    return _Managed(
      project: project,
      id: n.id,
      name: n.name,
      ip: n.ipAddress,
      port: n.port,
      login: n.login,
      password: n.password,
      wasOpen: wasOpen,
      pattern: pattern,
      fade: waiting ?? (zeroed ? (fadeIn: fadeIn, fadeOut: fadeOut) : null),
    );
  }

  /// Saved to app settings *before* the write, so a crash right after
  /// still knows what to put back.
  Future<void> _zeroFade(_Managed m) async {
    final fade = m.fade!;
    ref.read(appSettingsProvider.notifier).setPendingFadeRestore(m.ip, fade);
    final ok =
        (await _send(m, 'VXX:SEFS1=0.0') ?? false) &&
        m.project == _project() &&
        !_entryStop.isCompleted &&
        (await _send(m, 'VXX:SEFS2=0.0') ?? false);
    if (ok) {
      _log(
        LogSeverity.info,
        'Shutter fade ${fade.fadeIn}/${fade.fadeOut} s to 0 for alignment',
        ip: m.ip,
        name: m.name,
      );
    }
  }

  /// False when the pattern, the shutter or the fade did not go back.
  Future<bool> _restore(_Managed m, {required bool outputs}) async {
    var restored = true;
    var gone = false;
    // After a refused command the rest is still tried, but not on a projector
    // that no longer answers: each send would cost a full timeout.
    Future<bool> isGone() async =>
        gone = gone || (!restored && !await _answers(m));
    // Behind a change by hand from before the exit, which would undo it.
    if (outputs) {
      await _inShutterQueue(m, () async {
        if (!ref.mounted) return;
        final applied = _applied[m.id]!;
        // Where a shutter that still moves ends up is only expected. Without
        // its card nobody watched a change from outside the mode to the end.
        final watched =
            m.project == _project() &&
            ref
                .read(workspaceProvider)
                .any(
                  (n) =>
                      n.id == m.id && n.ipAddress == m.ip && n.port == m.port,
                );
        final unknown = watched
            ? ref.read(workspaceProvider.notifier).isShutterHeld(m.id)
            : _outsideChanges.containsKey(m.id);
        final commands = commandsFor(
          unknown ? (open: null, pattern: applied.pattern) : applied,
          (open: m.wasOpen, pattern: m.pattern),
        );
        for (final cmd in commands) {
          if (await isGone()) break;
          // Every one is an absolute value: safe to send again.
          if (await _send(m, cmd, again: true) != true) restored = false;
        }
      });
    }
    if (!ref.mounted) return restored;
    final fade = m.fade;
    // A fade left unwritten stays pending and goes out once the projector is
    // online.
    if (fade == null || await isGone() || !ref.mounted) return restored;
    if (!await _writeFade(m, fade, again: true)) restored = false;
    return restored;
  }

  /// Whether the projector replies at all, an error code included.
  Future<bool> _answers(_Managed m) async =>
      await _guarded(
        () =>
            _protocol.sendQuickQuery(m.ip, m.port, m.login, m.password, 'QSH'),
        again: true,
      ) !=
      null;

  Future<bool> _writeFade(
    _Managed m,
    ShutterFade fade, {
    bool again = false,
  }) async {
    final ok =
        (await _send(m, 'VXX:SEFS1=${fade.fadeIn}', again: again) ?? false) &&
        (await _send(m, 'VXX:SEFS2=${fade.fadeOut}', again: again) ?? false);
    if (ok) {
      ref.read(appSettingsProvider.notifier).setPendingFadeRestore(m.ip, null);
      _pollTries.remove(m.ip);
      _log(
        LogSeverity.info,
        'Shutter fade restored to ${fade.fadeIn}/${fade.fadeOut} s',
        ip: m.ip,
        name: m.name,
      );
    }
    return ok;
  }

  /// Writes back fades left zeroed by a session that never exited (quit or
  /// crash) once their projector is online. [byPoll]: nothing changed that
  /// calls for it, a good poll alone does, which counts in [_pollTries].
  void _restorePendingFades(
    Iterable<ProjectorNode> nodes, {
    bool byPoll = false,
  }) {
    final pending = ref.read(appSettingsProvider).pendingFadeRestores;
    if (pending.isEmpty) return;
    for (final n in nodes) {
      final fade = pending[n.ipAddress];
      // An address that entry is reading keeps waiting, on whichever card: the
      // write would race the read of its fade.
      if (fade == null ||
          !_isReachable(n) ||
          (_reading?.containsValue(n.ipAddress) ?? false) ||
          _sessionIps.contains(n.ipAddress) ||
          (byPoll && (_pollTries[n.ipAddress] ?? 0) >= _maxPollTries) ||
          _restores.containsKey(n.ipAddress)) {
        continue;
      }
      if (byPoll) {
        _pollTries.update(n.ipAddress, (t) => t + 1, ifAbsent: () => 1);
      }
      final m = _Managed(
        project: _project(),
        id: n.id,
        name: n.name,
        ip: n.ipAddress,
        port: n.port,
        login: n.login,
        password: n.password,
        wasOpen: n.shutterStatus == ShutterStatus.open,
        pattern: n.testPattern,
        fade: fade,
      );
      // A block body: returned, the removed future would be waited for by
      // itself.
      _restores[m.ip] = _writeFade(m, fade).whenComplete(() {
        _restores.remove(m.ip);
      });
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  int _project() => ref.read(workspaceProvider.notifier).projectGeneration();

  /// Whether [n], a card of the open project, is one the mode manages.
  bool _manages(ProjectorNode n) => _managed[n.id]?.project == _project();

  void _log(LogSeverity severity, String message, {String? ip, String? name}) {
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: severity,
            type: LogEventType.command,
            message: message,
            projectorIp: ip,
            projectorName: name,
          ),
        );
  }
}
