import 'dart:math';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/alert_rule.dart';
import '../../domain/arrange_rules.dart';
import '../../domain/card_arrange.dart';
import '../../domain/card_layout.dart';
import '../../domain/command_log.dart';
import '../../domain/dispatch_result.dart';
import '../../domain/event_log_rows.dart';
import '../../domain/free_grid_curves.dart';
import '../../domain/lens_commands.dart';
import '../../domain/projector_node.dart';
import '../../domain/projector_group.dart';
import '../../domain/log_event.dart';
import '../../domain/serial_queue.dart';
import '../../domain/shutter_commands.dart';
import '../../domain/shutter_settling.dart';
import '../../domain/signal_watch.dart';
import '../../domain/telemetry_parsing.dart';
import '../../domain/test_patterns.dart';
import '../../domain/warp_codec.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/panasonic_protocol_service.dart';
import '../../../../core/services/projector_web_status_service.dart';
import 'app_settings_provider.dart';
import 'event_log_provider.dart';
import 'selection_provider.dart';
import 'poll_status_provider.dart';
import 'protocol_service_provider.dart';
import 'scheduled_tasks_provider.dart';

part 'workspace_provider.g.dart';

@Riverpod(keepAlive: true)
class WorkspaceNotifier extends _$WorkspaceNotifier {
  late PanasonicProtocolService _protocolService;
  final _webStatusService = ProjectorWebStatusService();
  Timer? _pollingTimer;
  int _pollingIntervalSeconds = AppSettings.defaultPollingIntervalSeconds;
  int _pollingGeneration = 0;
  bool _isPollingDisposed = false;

  static const int _maxHistorySize = 50;
  final List<_WorkspaceSnapshot> _undoStack = [];
  final List<_WorkspaceSnapshot> _redoStack = [];

  List<ProjectorGroup> _groups = [];
  // The notifier's read API is used by the OSC, Web and schedule code; moving
  // it into state is a larger refactor.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  List<ProjectorGroup> get groups => List.unmodifiable(_groups);

  @override
  List<ProjectorNode> build() {
    _protocolService = ref.read(protocolServiceProvider);

    // Start polling when provider initializes, honouring the persisted interval
    // (build() otherwise defaulted to 60s until the user re-saved Preferences).
    _startPolling(
      seconds: ref.read(appSettingsProvider).pollingIntervalSeconds,
    );

    // Make sure to clean up the timer when the provider is destroyed
    ref.onDispose(() {
      _isPollingDisposed = true;
      _commandsSent.close();
      _shutterCommands.close();
      _goodPolls.close();
      _pollingTimer?.cancel();
      for (final t in _powerTransitionTimers.values) {
        t.cancel();
      }
      _shutterHolds.keys.toList().forEach(_endShutterHold);
    });

    return [];
  }

  // ── Undo / Redo ──────────────────────────────────────────────────────────

  // ignore: riverpod_lint/avoid_public_notifier_properties
  bool get canUndo => _undoStack.isNotEmpty;
  // ignore: riverpod_lint/avoid_public_notifier_properties
  bool get canRedo => _redoStack.isNotEmpty;

  /// Strips transient fields so snapshots only capture user-editable state.
  List<ProjectorNode> _stripTransient(List<ProjectorNode> nodes) {
    return nodes
        .map(
          (n) => n.copyWith(
            connectionStatus: ConnectionStatus.offline,
            polled: false,
            powerStatus: PowerStatus.standby,
            shutterStatus: ShutterStatus.closed,
            serialNumber: '-',
            runtime: '-',
            lightRuntime: '-',
            intakeTemp: '-',
            exhaustTemp: '-',
            acVoltage: '-',
            errors: '-',
            input: '-',
            signal: '-',
            testPattern: null,
            lastSeen: null,
          ),
        )
        .toList();
  }

  _WorkspaceSnapshot _createSnapshot() {
    return _WorkspaceSnapshot(
      nodes: _stripTransient(state),
      groups: List.of(_groups),
    );
  }

  void _saveSnapshot() {
    _undoStack.add(_createSnapshot());
    if (_undoStack.length > _maxHistorySize) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  /// Restores a snapshot while preserving live telemetry from current state.
  List<ProjectorNode> _mergeWithTelemetry(List<ProjectorNode> snapshot) {
    final currentMap = {for (var n in state) n.id: n};
    return snapshot.map((saved) {
      final live = currentMap[saved.id];
      if (live != null) {
        // As in [updateNode]: a new address is a new projector as far as
        // "last seen" and the serial go.
        final readdressed =
            live.ipAddress != saved.ipAddress || live.port != saved.port;
        if (readdressed) _lastAnswer.remove(saved.id);
        return saved.copyWith(
          name: live.name,
          connectionStatus: live.connectionStatus,
          polled: !readdressed && live.polled,
          powerStatus: live.powerStatus,
          shutterStatus: live.shutterStatus,
          serialNumber: readdressed ? '-' : live.serialNumber,
          runtime: live.runtime,
          lightRuntime: live.lightRuntime,
          intakeTemp: live.intakeTemp,
          exhaustTemp: live.exhaustTemp,
          acVoltage: live.acVoltage,
          errors: live.errors,
          input: live.input,
          signal: live.signal,
          testPattern: live.testPattern,
          lastSeen: readdressed ? null : live.lastSeen,
          // A safety lock: a run of Ctrl+Z must never quietly lift it.
          lensLocked: live.lensLocked,
          // What the projector holds: an undo of a layout edit must not
          // bring back handles an older Store wrote.
          freeGridCurves: live.freeGridCurves,
        );
      }
      return saved;
    }).toList();
  }

  void _restoreSnapshot(_WorkspaceSnapshot snapshot) {
    // Groups first: whoever listens to the list compares them too.
    _groups = List.of(snapshot.groups);
    state = _mergeWithTelemetry(snapshot.nodes);
    _endStaleShutterHolds();
    // Tasks aren't in the snapshot: a redo of a group delete must detach
    // the tasks aimed at that group again, an undo of it re-aim them.
    ref.read(scheduledTasksProvider.notifier).syncGroups({
      for (final g in _groups) g.id,
    });
    ref.read(selectionProvider.notifier).clear();
    _notifyStateChanged();
  }

  void undo() {
    if (!canUndo) return;
    _redoStack.add(_createSnapshot());
    _restoreSnapshot(_undoStack.removeLast());
  }

  void redo() {
    if (!canRedo) return;
    _undoStack.add(_createSnapshot());
    _restoreSnapshot(_redoStack.removeLast());
  }

  // ── Groups ─────────────────────────────────────────────────────────────

  void setGroups(List<ProjectorGroup> groups) {
    _groups = List.of(groups);
  }

  void addGroup(ProjectorGroup group) {
    _saveSnapshot();
    _groups = [..._groups, group];
    // Trigger state rebuild so listeners (UI) update.
    state = [...state];
  }

  void updateGroup(ProjectorGroup updated) {
    _saveSnapshot();
    _groups = _groups.map((g) => g.id == updated.id ? updated : g).toList();
    state = [...state];
  }

  void deleteGroup(String groupId) {
    _saveSnapshot();
    _groups = _groups.where((g) => g.id != groupId).toList();
    // Unassign nodes that belonged to the deleted group.
    state = state
        .map((n) => n.groupId == groupId ? n.copyWith(groupId: null) : n)
        .toList();
    // Undoing the delete re-aims these tasks (see _restoreSnapshot).
    ref.read(scheduledTasksProvider.notifier).detachGroup(groupId);
  }

  void assignNodesToGroup(List<String> nodeIds, String? groupId) {
    _saveSnapshot();
    final idSet = nodeIds.toSet();
    state = state
        .map((n) => idSet.contains(n.id) ? n.copyWith(groupId: groupId) : n)
        .toList();
  }

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// Invoked whenever projector connection/status state changes (used by OSC to push status).
  void Function()? onStateChanged;

  void _notifyStateChanged() => onStateChanged?.call();

  /// Writes a poll result for node [id] only if it changed the node. Most
  /// poll cycles read back exactly what's already shown, and a new list
  /// always notifies (List == is identity), rebuilding the whole canvas per
  /// node — at 150 projectors that stalled card drags on every cycle.
  void _applyPollResult(
    String id,
    ProjectorNode Function(ProjectorNode n) update,
  ) {
    final index = state.indexWhere((n) => n.id == id);
    if (index == -1) return;
    final current = state[index];
    final updated = update(current);
    if (updated == current) return;
    state = [...state]..[index] = updated;
    _notifyStateChanged();
  }

  void _logEvent(LogEvent event) {
    ref.read(eventLogProvider.notifier).log(event);
  }

  /// A Connection line of [node]: with its id, project group and kind, so
  /// the same change on many projectors at once folds into one row.
  void _logConnection(
    ProjectorNode node,
    LogGroupKind kind,
    LogSeverity severity,
  ) => _logEvent(
    LogEvent(
      severity: severity,
      type: LogEventType.connectivity,
      message: kind.title,
      projectorIp: node.ipAddress,
      projectorName: node.name,
      nodeId: node.id,
      groupKind: kind,
      projectorGroup: projectorGroupName(node, _groups),
    ),
  );

  /// One line per drop: the Offline alert doesn't log its own, so
  /// this one takes its critical red while the rule is on. A projector
  /// already offline at its first poll (a just-opened project) logs it too,
  /// since that's when the alert would have.
  void _logWentOffline(ProjectorNode node) {
    final alerted = ref
        .read(appSettingsProvider)
        .alerts
        .isEnabled(AlertRule.offline);
    _logConnection(
      node,
      LogGroupKind.offline,
      alerted ? LogSeverity.error : LogSeverity.warning,
    );
  }

  void _startPolling({
    int seconds = AppSettings.defaultPollingIntervalSeconds,
  }) {
    // Last line of defence against a runaway timer, even if a caller somehow
    // bypasses the clamp in AppSettingsNotifier.setPollingInterval.
    _pollingIntervalSeconds = seconds.clamp(
      AppSettings.minPollingIntervalSeconds,
      AppSettings.maxPollingIntervalSeconds,
    );
    _pollingGeneration++; // invalidates any in-flight poll's reschedule
    _pollingTimer?.cancel();
    _pollingTimer = null;
    _scheduleNextPoll(_pollingGeneration);
  }

  // Same cadence minimized or unfocused: alerts, notifications and OSC status
  // matter most while the operator works in another window.
  void _scheduleNextPoll(int generation) {
    _pollingTimer = Timer(Duration(seconds: _pollingIntervalSeconds), () async {
      // A cycle that throws (the protocol worker died under it) must not end
      // the chain: nothing else would arm the next poll.
      try {
        await _pollAllProjectors();
      } catch (e, stack) {
        AppLog.error('Poll cycle', e, stack);
      }
      // Only reschedule if this generation is still the active one.
      // If _startPolling was called while we were awaiting, the generation
      // will have been bumped and we bail out — the new chain is already running.
      if (!_isPollingDisposed && _pollingGeneration == generation) {
        _notifyStateChanged();
        _scheduleNextPoll(generation);
      }
    });
  }

  final Set<String> _refreshingNodes = {};
  final Map<String, DateTime> _lastNodeRefresh = {};

  // When each projector last answered a poll. Kept here, not on the node:
  // stamped on every answer, it would change the node every cycle and defeat
  // _applyPollResult's no-change skip. Copied into `lastSeen` only when the
  // projector goes offline.
  final Map<String, DateTime> _lastAnswer = {};

  // Projectors that were asked for their serial and have not answered: the
  // number on the card may be the one of the unit before.
  final Set<String> _serialOwed = {};

  /// Reserves [id] so the regular poll cycle (and refreshNode) skip it,
  /// for short-lived external NTCONTROL traffic against a specific
  /// projector — e.g. Remote Preview's pre-show probes — that would
  /// otherwise be free to race a poll cycle hitting the same node between
  /// checking [poll_status_provider.dart]'s `isPolling` and actually sending.
  /// Checking `isPolling` alone leaves a real gap: it says whether a cycle
  /// is running right now, not whether one is about to claim this specific
  /// node next. Returns false (nothing reserved) if [id] is already claimed.
  bool claimNodeForExternalPoll(String id) {
    if (_refreshingNodes.contains(id)) return false;
    _refreshingNodes.add(id);
    return true;
  }

  /// Releases a claim taken with [claimNodeForExternalPoll].
  void releaseNodeFromExternalPoll(String id) => _refreshingNodes.remove(id);

  // How many commands and shutter reads of the app are in flight to a node.
  final Map<String, int> _dispatching = {};
  void _markBusy(String id) =>
      _dispatching.update(id, (n) => n + 1, ifAbsent: () => 1);
  void _markIdle(String id) {
    final left = (_dispatching[id] ?? 1) - 1;
    if (left > 0) {
      _dispatching[id] = left;
    } else {
      _dispatching.remove(id);
    }
  }

  /// True while [id] has NTCONTROL traffic of the app's own in flight: its
  /// regular poll, [refreshNode], a claim, power-transition tracking or a
  /// command. The signal watch skips it then, so a projector never sees more
  /// connections from the app at once than the poll's own concurrency.
  bool isNodeBusy(String id) =>
      _refreshingNodes.contains(id) ||
      _dispatching.containsKey(id) ||
      _powerTransitionTimers.containsKey(id);

  final _commandsSent =
      StreamController<({String nodeId, String cmd})>.broadcast();

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// Every command the app got through to a projector, from any source
  /// (controls, OSC, schedule, Web, Alignment mode).
  Stream<({String nodeId, String cmd})> get commandsSent =>
      _commandsSent.stream;

  // Synchronous: a command is noted before anything that follows it goes out.
  final _shutterCommands =
      StreamController<({String nodeId, bool? open})>.broadcast(sync: true);

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// The shutter commands from any source but Alignment mode's own. `open` is
  /// null as one goes out, then the state it leads to, and once more when the
  /// projector ends up in another one. While that is not known nothing more
  /// comes: a command without an answer may have moved the shutter all the
  /// same.
  Stream<({String nodeId, bool? open})> get shutterCommands =>
      _shutterCommands.stream;

  // Synchronous, as [_shutterCommands].
  final _goodPolls =
      StreamController<({String nodeId, String? signal})>.broadcast(sync: true);

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// A projector after each poll of it that got telemetry, also when that
  /// changed nothing on its card. `signal` is what the poll read (`QVX:NSGS1`,
  /// as shown), null when there is nothing to go by: no reply or an error one,
  /// another value on the card, or a reading that may be from the input
  /// before.
  Stream<({String nodeId, String? signal})> get goodPolls => _goodPolls.stream;

  // Input switches the app got through, per projector.
  final Map<String, int> _inputSwitches = {};

  /// Writes a signal the signal watch just read (`QVX:NSGS1`, as shown) into
  /// [id]'s telemetry. Only a change touches state.
  void applyPolledSignal(String id, String signal) {
    if (!state.any((n) => n.id == id && n.signal != signal)) return;
    state = [
      for (final n in state)
        if (n.id == id) n.copyWith(signal: signal) else n,
    ];
    _notifyStateChanged();
  }

  /// Like [applyPolledSignal], for the input (`QIN`, as shown).
  void applyPolledInput(String id, String input) {
    if (!state.any((n) => n.id == id && n.input != input)) return;
    state = [
      for (final n in state)
        if (n.id == id) n.copyWith(input: input) else n,
    ];
    _notifyStateChanged();
  }

  /// Re-poll a single projector now, off the normal cycle — used when the
  /// Remote Preview dialog starts receiving frames (proof the input is live)
  /// so its input/signal/shutter reflect reality without waiting for the next
  /// full poll. No-ops if a full cycle is already running (it will cover this
  /// node), if the same node is already refreshing, or within a short cooldown.
  ///
  /// [webSignal], when given, is used for the input/signal fields instead of
  /// NTCONTROL's own reading — see [applyWebSignal]; a caller that already
  /// has a just-fetched value (the preview dialog does) should pass it so
  /// this poll can't regress it with NTCONTROL's laggier one.
  Future<void> refreshNode(String id, {WebSignalStatus? webSignal}) async {
    if (_isPollingDisposed || _refreshingNodes.contains(id)) return;
    final last = _lastNodeRefresh[id];
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 8)) {
      return;
    }
    if (ref.read(pollStatusProvider).isPolling) return;
    final idx = state.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    _refreshingNodes.add(id);
    _lastNodeRefresh[id] = DateTime.now();
    try {
      await _pollSingleProjector(
        state[idx],
        2,
        webSignalFallback: true,
        webSignalOverride: webSignal,
      );
    } catch (_) {
      // best-effort; the regular poll will retry
    } finally {
      _refreshingNodes.remove(id);
    }
  }

  // How long a plain (no-override) NTCONTROL poll defers to the most recent
  // applyWebSignal write for a node's input/signal, instead of overwriting it
  // with its own reading. Without this, the regular poll cycle has no way to
  // know applyWebSignal's value is the fresher one and will blindly stomp it
  // with NTCONTROL's — which was measured lagging the web status by a
  // noticeable margin even while fully on (see applyWebSignal's doc comment)
  // — the instant the next cycle runs, regressing the exact staleness this
  // was built to fix. Long enough to cover that lag, short enough that a
  // genuine subsequent NTCONTROL-side change (a real signal drop) isn't
  // masked for long.
  static const _webSignalGrace = Duration(seconds: 15);
  final Map<String, DateTime> _lastWebSignalWrite = {};
  // What input/signal NTCONTROL was showing right before the write above —
  // lets a plain poll tell "NTCONTROL hasn't caught up to my write yet"
  // (still reads as this baseline; keep deferring) apart from "something
  // changed the projector's input by other means during the grace window"
  // (reads as anything else; trust it immediately instead of masking it).
  final Map<String, ({String signal, String input})> _lastWebSignalBaseline =
      {};

  /// Patches [id]'s input/signal straight from an already-fetched web status
  /// — no NTCONTROL round trip, no cooldown. Remote Preview's signal tag is
  /// driven by the projector's web UI and updates the instant a `SIGNAL`
  /// WebSocket event fires; NTCONTROL's own `QVX:NSGS1` register was found to
  /// lag that by a noticeable margin even while fully powered on, so routing
  /// this through [refreshNode]'s NTCONTROL poll left Monitoring showing the
  /// old value until the next regular cycle caught up. This applies the
  /// already-trusted value immediately instead. Also marks [id] so the next
  /// plain poll cycle (see [_webSignalGrace]) doesn't immediately overwrite
  /// it with NTCONTROL's laggier reading.
  void applyWebSignal(String id, WebSignalStatus webSignal) {
    final idx = state.indexWhere((n) => n.id == id);
    if (idx == -1) return;
    final node = state[idx];
    final input = _formatWebInput(webSignal, node.input);
    final signal = _formatWebSignal(webSignal);
    _lastWebSignalWrite[id] = DateTime.now();
    _lastWebSignalBaseline[id] = (signal: node.signal, input: node.input);
    if (node.input == input && node.signal == signal) return;
    state = [
      for (final n in state)
        if (n.id == id) n.copyWith(input: input, signal: signal) else n,
    ];
    _notifyStateChanged();
  }

  Future<void> refreshAll() async {
    final polled = await _pollAllProjectors();
    // A manual refresh (F5 / menu) resets the automatic-poll countdown so the
    // next scheduled poll is a full interval away, rather than firing on the
    // timer that was already armed before the manual poll. Skip this when a
    // poll was already in flight (we polled nothing): stomping the generation
    // and armed timer there would push the in-flight cycle's fresh results a
    // full interval out instead of letting it reschedule itself on completion.
    if (polled && !_isPollingDisposed) {
      _startPolling(seconds: _pollingIntervalSeconds);
    }
  }

  int _projectGeneration = 0;

  /// Goes up each time the node list is replaced, as opening or starting a
  /// project does, so work that waited can tell its project is gone.
  int projectGeneration() => _projectGeneration;

  /// Whether what was asked for while [project] was open is answered too late:
  /// a projector with the same id may be in the list now, but it is one of
  /// another project (a copy made with Save As keeps the ids).
  bool _isOver(int project) => !ref.mounted || project != _projectGeneration;

  void setNodes(List<ProjectorNode> nodes) {
    _projectGeneration++;
    for (final t in _powerTransitionTimers.values) {
      t.cancel();
    }
    _powerTransitionTimers.clear();
    _shutterHolds.keys.toList().forEach(_endShutterHold);
    // An undo would put the projectors of the project before into this one.
    _undoStack.clear();
    _redoStack.clear();
    state = List<ProjectorNode>.from(nodes);
    ref.read(selectionProvider.notifier).clear();
  }

  void setPollingInterval(int seconds) {
    _startPolling(seconds: seconds);
  }

  /// Caps how many of a single node's telemetry queries run concurrently
  /// (see [PanasonicProtocolService.pollProjectorTelemetry]). A flagship
  /// PT-RQ25KE sustains 2-3 concurrent NTCONTROL cycles indefinitely but at 5
  /// its throughput halves and p95 latency jumps ~10x; weaker models fare
  /// worse (see tool/projector_stress_test.dart), so 3 is the ceiling. Total
  /// in-flight sockets for one poll cycle stay bounded by roughly
  /// `min(totalNodes, networkBatchSize) * concurrency`; larger projects drop
  /// to 2 so that product doesn't grow unbounded.
  static int _telemetryConcurrencyFor(int totalNodes) {
    if (totalNodes <= 40) return 3;
    return 2;
  }

  /// Polls every node in batches of [networkBatchSize] concurrently, rather
  /// than awaiting each node's full telemetry chain in sequence. A single
  /// node's own poll (probe + up to 12 telemetry commands) still happens as
  /// one connect-per-command sequence internally — batching only overlaps
  /// *different* nodes' polls with each other, which is what keeps a full
  /// cycle from taking N-times-longer as the projector count grows.
  /// Returns `true` if this call actually ran a poll cycle, `false` if it
  /// bailed because one was already in flight.
  Future<bool> _pollAllProjectors() async {
    // Guards against F5/Refresh overlapping the auto-poll timer (or a
    // second auto-poll firing before a slow one finishes) — without this,
    // two full poll cycles could run concurrently over every node.
    if (ref.read(pollStatusProvider).isPolling) return false;

    final project = _projectGeneration;
    ref.read(pollStatusProvider.notifier).started();
    try {
      // We must poll ALL nodes, not just connected ones, so offline nodes can reconnect.
      // Also, we must not take a static copy of state into a loop, because state might change
      // while we are awaiting. We should iterate over the current IDs.
      final currentIds = state.map((n) => n.id).toList();
      final telemetryConcurrency = _telemetryConcurrencyFor(currentIds.length);

      for (
        var start = 0;
        start < currentIds.length;
        start += networkBatchSize
      ) {
        final batchIds = currentIds.sublist(
          start,
          (start + networkBatchSize).clamp(0, currentIds.length),
        );
        // Container disposed or project replaced while the last batch was
        // out: the loop below reads state and would poll on for nobody.
        if (_isOver(project)) break;
        await Future.wait(
          batchIds.map((id) async {
            // refreshNode() only checks isPolling once, at entry — it can
            // still be mid-flight for this node when the regular timer fires
            // a new cycle (isPolling was false when refreshNode started).
            // Skip it here rather than open a second concurrent NTCONTROL
            // sequence to the same projector; refreshNode's own write covers
            // this cycle for that node.
            if (_refreshingNodes.contains(id)) return;
            // Find the latest version of the node just before polling
            final nodeIndex = state.indexWhere((n) => n.id == id);
            if (nodeIndex == -1) return; // Node was deleted

            final node = state[nodeIndex];

            // Claimed for the duration of this node's own poll — otherwise
            // claimNodeForExternalPoll (Remote Preview's pre-show probes)
            // has no way to see this cycle is mid-flight on this node and
            // would claim it anyway, reopening the exact NTCONTROL
            // contention that mechanism exists to prevent.
            _refreshingNodes.add(id);
            try {
              // Offline nodes get a cheap TCP check first (1.5s) before full
              // probe. All other states (connected, unprotected,
              // unauthorized) go straight to _pollSingleProjector so no
              // intermediate state is written before auth is confirmed.
              if (node.connectionStatus == ConnectionStatus.offline) {
                await _checkAndSetNodeStatus(
                  node.id,
                  node.ipAddress,
                  node.port,
                );
              } else {
                await _pollSingleProjector(node, telemetryConcurrency);
              }
            } finally {
              _refreshingNodes.remove(id);
            }
          }),
        );
      }
    } finally {
      if (ref.mounted) ref.read(pollStatusProvider.notifier).completed();
    }
    if (!ref.mounted) return false;
    // The project opened meanwhile found this poll running and did not start
    // its own.
    if (_isOver(project)) return _pollAllProjectors();
    return true;
  }

  static String _formatWebInput(WebSignalStatus webSignal, String fallback) =>
      webSignal.input.isNotEmpty ? mapWebInputLabel(webSignal.input) : fallback;

  // Resolution/frame-rate only, no frequency — matches NTCONTROL's own
  // format so Monitoring shows one consistent style regardless of source.
  // The frequency detail stays in the preview dialog's tag (_signalTag).
  static String _formatWebSignal(WebSignalStatus webSignal) =>
      webSignal.hasSignal ? webSignal.signalName : 'NO SIGNAL';

  Future<void> _pollSingleProjector(
    ProjectorNode node,
    int telemetryConcurrency, {
    // Only set from refreshNode (Remote Preview signal tag): NTCONTROL's
    // QIN/QVX:NSGS1 return ER401 while the projector is in Standby, even mid
    // pre-show with a real picture streaming. The web UI's own status page
    // reflects the real signal in every power state (verified), but costs an
    // extra HTTP digest round-trip — deliberately not turned on for every
    // standby node on every regular poll cycle, only for the one node a
    // preview dialog just started receiving frames from. Ignored when
    // [webSignalOverride] is already given.
    bool webSignalFallback = false,
    // A value the caller already fetched (Remote Preview's signal tag) — used
    // as-is instead of NTCONTROL's own reading and instead of triggering the
    // Standby fallback fetch above. See [applyWebSignal]'s doc comment for why.
    WebSignalStatus? webSignalOverride,
    // Overrides the node's own status as the one the poll transitions from,
    // for the log (see _checkAndSetNodeStatus).
    ConnectionStatus? previousStatus,
  }) async {
    final project = _projectGeneration;
    final oldStatus = previousStatus ?? node.connectionStatus;
    final shutterChanges = _shutterChanges[node.id];
    final inputSwitches = _inputSwitches[node.id];

    // The serial never changes, so it's asked for only when the projector
    // behind the address may be a different one: first poll (added, project
    // opened, Edit Projector resets `polled`), back from Offline or a rejected
    // login, and then until a QSN gets through.
    final withSerial =
        !node.polled ||
        oldStatus == ConnectionStatus.offline ||
        oldStatus == ConnectionStatus.unauthorized ||
        node.serialNumber == '-' ||
        _serialOwed.contains(node.id);

    // pollProjectorTelemetry folds in what used to be a separate
    // probeProjector() call — both started with the same QID query, so this
    // avoids sending QID to the same projector twice per poll cycle.
    final (probe, telemetry) = await _protocolService.pollProjectorTelemetry(
      node.ipAddress,
      node.port,
      node.login,
      node.password,
      concurrency: telemetryConcurrency,
      withSerial: withSerial,
    );
    // Also an answer of an address the card has left says nothing about it.
    if (_isOver(project) || !isStillAt(node)) return;

    if (probe == ProbeResult.unauthorized) {
      // It answered, just not to this login.
      _lastAnswer[node.id] = DateTime.now();
      if (oldStatus != ConnectionStatus.unauthorized) {
        _logConnection(node, LogGroupKind.auth, LogSeverity.error);
      }
      _applyPollResult(
        node.id,
        (n) => n.copyWith(
          connectionStatus: ConnectionStatus.unauthorized,
          polled: true,
          lastSeen: null,
        ),
      );
      return;
    }

    if (probe == ProbeResult.offline) {
      if (oldStatus != ConnectionStatus.offline || !node.polled) {
        _logWentOffline(node);
      }
      _applyPollResult(
        node.id,
        (n) => n.copyWith(
          connectionStatus: ConnectionStatus.offline,
          polled: true,
          lastSeen: _lastAnswer[node.id],
        ),
      );
      return;
    }

    final targetStatus = probe == ProbeResult.unprotected
        ? ConnectionStatus.unprotected
        : ConnectionStatus.connected;

    if (telemetry != null) {
      _lastAnswer[node.id] = DateTime.now();
      if (oldStatus == ConnectionStatus.offline ||
          oldStatus == ConnectionStatus.unauthorized) {
        _logConnection(node, LogGroupKind.online, LogSeverity.success);
      }

      // NTCONTROL's own signal read is unusable while in Standby — go to the
      // web UI's status page instead, but only when actually asked to (see
      // the param doc) and only once it's clear NTCONTROL came back empty.
      // A null here means the QVX:NSGS1 query itself failed at the transport
      // level (see pollProjectorTelemetry's valueOrNull) rather than the
      // projector actually answering — treated the same as "unusable" so the
      // Standby web-status fallback still kicks in; the signal field itself
      // falls back to what's already displayed, not a guess (below).
      final rawSignal = stripSignalKey(telemetry['signal'] as String?);
      final ntSignalUnusable = isUnusableSignalValue(rawSignal);
      // Likewise, a failed QVX:POWI1 query can't tell us the power state —
      // assume whatever was last known rather than defaulting to Standby.
      final powerRaw = telemetry['power'] as String?;
      final powerStatus = parsePowerStatus(powerRaw) ?? node.powerStatus;
      // No live signal in Standby *or* Cooling (no picture in either), so
      // the web-status fallback below covers both, not just Standby.
      final isStandbyLike =
          powerStatus == PowerStatus.standby ||
          powerStatus == PowerStatus.cooling;
      // A plain poll with no override of its own defers to a very recent
      // applyWebSignal write instead of overwriting it — see _webSignalGrace.
      // Only while NTCONTROL still reads exactly what it read *before* that
      // write, though: once it reads anything else, it has either caught up
      // to the applied value (fine to adopt) or observed a real independent
      // change (must adopt) — either way there's nothing left to protect.
      final lastWebWrite = _lastWebSignalWrite[node.id];
      final webSignalBaseline = _lastWebSignalBaseline[node.id];
      final withinWebSignalGrace =
          webSignalOverride == null &&
          lastWebWrite != null &&
          DateTime.now().difference(lastWebWrite) < _webSignalGrace &&
          webSignalBaseline != null;
      WebSignalStatus? webSignal = webSignalOverride;
      if (webSignal == null &&
          webSignalFallback &&
          isStandbyLike &&
          ntSignalUnusable) {
        webSignal = await _webStatusService.fetchSignalStatus(
          node.ipAddress,
          node.login,
          node.password,
        );
        if (_isOver(project) || !isStillAt(node)) return;
      }
      if (withSerial) {
        // As the card takes it: no reply and an error code are no answer.
        final serial = telemetry['serialNumber'] as String?;
        if (formatNameReply(serial, fallback: '').isEmpty) {
          _serialOwed.add(node.id);
        } else {
          _serialOwed.remove(node.id);
        }
      }
      final shutterOpen = _takeShutterAnswer(
        node.id,
        telemetry['shutter'] as String?,
        askedAt: shutterChanges,
      );

      _applyPollResult(node.id, (n) {
        // Parse Input / Signal — prefer the web status (real in every power
        // state) over NTCONTROL's reading whenever one was fetched/given.
        // Otherwise, defer to a just-applied web value per-field only while
        // NTCONTROL's own reading still matches what it read before that
        // write (see withinWebSignalGrace / webSignalBaseline above).
        final ntInput = mapInputCode(
          formatNameReply(telemetry['input'] as String?, fallback: n.input),
        );
        final ntSignal = formatSignal(rawSignal, fallback: n.signal);
        final deferInput =
            withinWebSignalGrace && ntInput == webSignalBaseline.input;
        final deferSignal =
            withinWebSignalGrace && ntSignal == webSignalBaseline.signal;
        final input = webSignal != null
            ? _formatWebInput(webSignal, ntInput)
            : (deferInput ? n.input : ntInput);
        final signal = webSignal != null
            ? _formatWebSignal(webSignal)
            : (deferSignal ? n.signal : ntSignal);

        final runtime = formatRuntime(
          telemetry['runtime'] as String?,
          fallback: n.runtime,
        );
        final lightRuntime = formatLightRuntime(
          telemetry['lightRuntime'] as String?,
          fallback: n.lightRuntime,
        );
        final intake = formatTemperature(
          telemetry['intakeTemp'] as String?,
          fallback: n.intakeTemp,
        );
        final exhaust = formatTemperature(
          telemetry['exhaustTemp'] as String?,
          fallback: n.exhaustTemp,
        );
        final voltage = formatVoltage(
          telemetry['acVoltage'] as String?,
          fallback: n.acVoltage,
        );
        final errors = formatErrors(
          telemetry['errors'] as String?,
          fallback: n.errors,
        );

        return n.copyWith(
          name: telemetry['modelName'] ?? n.name,
          // Still `-` after an error reply, so it is asked for again.
          serialNumber: formatNameReply(
            telemetry['serialNumber'] as String?,
            fallback: n.serialNumber,
          ),
          powerStatus: powerStatus,
          shutterStatus: _shutterStatus(shutterOpen) ?? n.shutterStatus,
          input: input,
          signal: signal,
          runtime: runtime,
          lightRuntime: lightRuntime,
          intakeTemp: intake,
          exhaustTemp: exhaust,
          acVoltage: voltage,
          errors: errors,
          testPattern:
              parseTestPattern(telemetry['testPattern'] as String?) ??
              n.testPattern,
          connectionStatus: targetStatus,
          polled: true,
          lastSeen: null,
        );
      });
      final read = signalDisplayOf(telemetry['signal'] as String?);
      final shown = state.where((n) => n.id == node.id).firstOrNull?.signal;
      // Not [isNodeBusy]: this poll itself still counts there.
      final counts =
          read != '-' &&
          read == shown &&
          _inputSwitches[node.id] == inputSwitches &&
          !_dispatching.containsKey(node.id) &&
          !_powerTransitionTimers.containsKey(node.id);
      _goodPolls.add((nodeId: node.id, signal: counts ? read : null));
      // A new error code is logged by its Projector error alert, with the
      // code's text and severity, not here.
    } else {
      // If telemetry fails, mark as offline
      if (oldStatus != ConnectionStatus.offline || !node.polled) {
        _logWentOffline(node);
      }
      _applyPollResult(
        node.id,
        (n) => n.copyWith(
          connectionStatus: ConnectionStatus.offline,
          polled: true,
          lastSeen: _lastAnswer[node.id],
        ),
      );
    }
  }

  void addProjectors(List<Map<String, dynamic>> configs) {
    final rand = Random();

    final slots = freeGridSlots(state, configs.length);
    int idx = 0;
    final newNodes = configs.map((config) {
      ConnectionStatus connStatus = ConnectionStatus.offline;
      if (config['status'] == 'online') {
        connStatus = ConnectionStatus.connected;
      } else if (config['status'] == 'unprotected') {
        connStatus = ConnectionStatus.unprotected;
      } else if (config['status'] == 'auth_error') {
        connStatus = ConnectionStatus.unauthorized;
      }

      final (x, y) = slots[idx];
      idx++;
      return ProjectorNode(
        id: '${DateTime.now().microsecondsSinceEpoch}_${rand.nextInt(100000)}_$idx',
        name: config['name'] ?? 'Projector ${state.length + idx}',
        ipAddress: config['ip'] as String,
        port: config['port'] ?? 1024,
        login: config['login'] ?? '',
        password: config['password'] ?? '',
        x: x,
        y: y,
        connectionStatus: connStatus,
      );
    }).toList();

    _saveSnapshot();
    state = [...state, ...newNodes];
    _notifyStateChanged();

    // Trigger an asynchronous ping for any newly added offline nodes
    for (var node in newNodes) {
      if (node.connectionStatus == ConnectionStatus.offline) {
        _checkAndSetNodeStatus(
          node.id,
          node.ipAddress,
          node.port,
          logCameOnline: false,
        );
      } else if (node.connectionStatus != ConnectionStatus.unauthorized) {
        _pollSingleProjector(node, _telemetryConcurrencyFor(state.length));
      }
    }
  }

  /// [logCameOnline] is false for the first check of a just-added node — it
  /// was never actually offline, only not probed yet, so "Came online" there
  /// would just be noise.
  Future<void> _checkAndSetNodeStatus(
    String id,
    String ip,
    int port, {
    bool logCameOnline = true,
  }) async {
    final project = _projectGeneration;
    final isOnline = await _protocolService.checkConnection(ip, port);
    if (_isOver(project)) return;
    // A card that has another address by now is checked there on its own.
    final node = state
        .where((n) => n.id == id && n.ipAddress == ip && n.port == port)
        .firstOrNull;
    if (node == null) return;
    if (isOnline) {
      // An open port isn't an answer: the node stays offline until the poll
      // gets one. Flipping it to connected here would clear its Offline alert
      // (and the operator's acknowledgement) on every cycle in which the port
      // opens but NTCONTROL doesn't reply, e.g. while the projector boots.
      await _pollSingleProjector(
        node,
        _telemetryConcurrencyFor(state.length),
        // A just-added node wasn't offline, only not probed yet: anything
        // but offline keeps "Came online" out of the log.
        previousStatus: logCameOnline ? null : ConnectionStatus.connected,
      );
    } else if (!node.polled) {
      // Written once: later failed checks of a node already known to be
      // offline change nothing, so they don't touch state. The first one is
      // when its Offline alert raises, so the log says so here.
      _logWentOffline(node);
      state = [
        for (final n in state)
          if (n.id == id) n.copyWith(polled: true) else n,
      ];
      _notifyStateChanged();
    }
  }

  /// [source] names where the command came from in the Event Log, here and
  /// in the other sendCommandTo… methods.
  Future<DispatchResult> sendCommandToSelected(
    String cmd, {
    required CommandSource source,
  }) {
    final selected = ref.read(selectionProvider);
    return _dispatchToNodes(
      state.where((n) => selected.contains(n.id)),
      cmd,
      source: source,
    );
  }

  /// Sends [cmd] to the projectors with [ids] (the control bar's and the Web
  /// API's targets, a retry's failed projectors); ids no longer in the
  /// workspace are left out. [takes] says whether a projector of the given
  /// model can run [cmd]; one it rejects is skipped as not supported. So is
  /// one of [ids] that is not in [named], the projectors a question named: a
  /// model read while it was open adds nobody to the answer.
  Future<DispatchResult> sendCommandToNodes(
    Iterable<String> ids,
    String cmd, {
    required CommandSource source,
    bool Function(String model)? takes,
    Set<String>? named,
  }) {
    final wanted = ids.toSet();
    return _dispatchToNodes(
      state.where((n) => wanted.contains(n.id)),
      cmd,
      source: source,
      takes: takes,
      named: named,
    );
  }

  /// *Retry failed* on a batch row: [cmd] again to [failedIds] only, by id
  /// since an IP can change; a projector removed since is skipped.
  Future<DispatchResult> retryFailed(Iterable<String> failedIds, String cmd) =>
      sendCommandToNodes(
        retryTargets(failedIds, state.map((n) => n.id)),
        cmd,
        source: CommandSource.retry,
      );

  // Makes batch ids unique across notifier rebuilds too: the log outlives
  // the workspace notifier.
  int _batchSeq = 0;
  String _nextBatchId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_batchSeq++}';

  // Caps how many TCP connections _dispatchToNodes and _pollAllProjectors
  // open at once. Firing every node in one Future.wait would open one socket
  // per target with no ceiling — fine for a handful of projectors, but large
  // installs (100+) could push the controlling machine's open-file-descriptor
  // limit. Batches keep both operations effectively simultaneous while
  // bounding peak socket usage, the same way scanNetwork bounds concurrent
  // scan probes.
  static const networkBatchSize = 100;

  /// Sends [cmd] to every reachable node in [nodes] concurrently in batches
  /// of [networkBatchSize], rather than awaiting each one's TCP round-trip
  /// in sequence. With more than one node the Event Log gets one batch: a
  /// line per projector as it answers, all with the same batch id so the log
  /// shows one row from the first of them, and a summary after the last reply
  /// that closes the row.
  Future<DispatchResult> _dispatchToNodes(
    Iterable<ProjectorNode> nodes,
    String cmd, {
    required CommandSource source,
    bool Function(String model)? takes,
    Set<String>? named,
  }) async {
    final project = _projectGeneration;
    final all = nodes.toList();
    final targets = <ProjectorNode>[];
    final skipped = <ProjectorNode>[];
    // Checked here, the one funnel every source goes through, so OSC, the
    // Web page, a schedule or a custom command can't move a locked lens.
    final lensMotion = isLensMotionCommand(cmd);
    bool lensBlocked(ProjectorNode n) => lensMotion && n.lensLocked;
    // Asked of the model the node has now, not the one a question was asked
    // about.
    bool unsupported(ProjectorNode n) =>
        (named != null && !named.contains(n.id)) ||
        (takes != null && !takes(n.name));
    String skipReason(ProjectorNode n) => unsupported(n)
        ? notSupportedSkipReason
        : lensBlocked(n)
        ? lensLockedSkipReason
        : commandSkipReason(n.connectionStatus);
    for (final n in all) {
      if (unsupported(n) || lensBlocked(n)) {
        skipped.add(n);
      } else if (n.connectionStatus == ConnectionStatus.connected ||
          n.connectionStatus == ConnectionStatus.unprotected) {
        targets.add(n);
      } else {
        skipped.add(n);
      }
    }
    final failedIds = <String>{};
    final batch = all.length > 1
        ? CommandBatch(
            id: _nextBatchId(),
            command: cmd,
            source: source,
            target: batchTargetLabel(all, _groups),
            nodeIds: [
              for (final n in [...targets, ...skipped]) n.id,
            ],
          )
        : null;

    void logLine(ProjectorNode node, CommandOutcome outcome) {
      if (batch == null) {
        // A single projector keeps one row; one that wasn't sent to gets a
        // grey row too, so a click that did nothing says why.
        _logEvent(
          LogEvent(
            severity: outcome == CommandOutcome.failed
                ? LogSeverity.error
                : LogSeverity.info,
            type: LogEventType.command,
            message: singleCommandMessage(
              cmd,
              outcome,
              skipReason: skipReason(node),
            ),
            projectorIp: node.ipAddress,
            projectorName: node.name,
            source: source,
            outcome: outcome,
            nodeId: node.id,
            command: cmd,
          ),
        );
        return;
      }
      _logEvent(
        LogEvent(
          severity: switch (outcome) {
            CommandOutcome.sent => LogSeverity.success,
            CommandOutcome.failed => LogSeverity.error,
            CommandOutcome.skipped => LogSeverity.info,
          },
          type: LogEventType.command,
          message: batchLineMessage(
            outcome,
            reason: switch (outcome) {
              CommandOutcome.sent => null,
              CommandOutcome.failed => commandFailedReason,
              CommandOutcome.skipped => skipReason(node),
            },
          ),
          projectorIp: node.ipAddress,
          projectorName: node.name,
          batch: batch,
          outcome: outcome,
          nodeId: node.id,
        ),
      );
    }

    for (final n in skipped) {
      logLine(n, CommandOutcome.skipped);
    }

    final shutter = isShutterCommand(cmd);
    // Shutter commands that waited until their project was closed: not sent,
    // and no line in the log of the project opened since.
    var dropped = 0;

    Future<void> sendTo(ProjectorNode node, {bool waited = false}) async {
      if (shutter && waited && _isOver(project)) {
        dropped++;
        return;
      }
      ({bool overlapped, bool? target})? move;
      final bool success;
      _markBusy(node.id);
      try {
        if (shutter) {
          bool? readBefore;
          // Not the state shown, it may be a poll old. A running hold knows
          // better than the projector.
          if (isShutterToggle(cmd) && _holdOf(node) == null) {
            // Quick: the commands behind this one wait for the read too.
            readBefore = shutterOpenIn(await _askShutter(node, quick: true));
            if (_isOver(project)) {
              dropped++;
              return;
            }
          }
          move = _startShutterMove(node, readBefore);
        }
        success = await _protocolService.sendCommand(
          node.ipAddress,
          node.port,
          node.login,
          node.password,
          cmd,
        );
      } finally {
        _markIdle(node.id);
      }
      // The log and the optimistic update below need a live container.
      if (!ref.mounted) return;
      logLine(node, success ? CommandOutcome.sent : CommandOutcome.failed);
      if (!success) {
        failedIds.add(node.id);
      } else if (!_isOver(project)) {
        _applyOptimisticUpdate(node.id, cmd);
      }
      if (move != null && !_isOver(project)) {
        final settling = ShutterSettling.after(
          cmd,
          ok: success,
          target: move.target,
          overlapped: move.overlapped,
        );
        if (settling != null) _holdShutter(node, settling, tell: true);
      }
    }

    final batches = [
      for (var start = 0; start < targets.length; start += networkBatchSize)
        targets.sublist(
          start,
          (start + networkBatchSize).clamp(0, targets.length),
        ),
    ];
    // Every shutter target takes its place in its projector's queue now, also
    // those of a later batch: a command given after this one stays behind it.
    final turns = [for (final _ in batches) Completer<bool>()];
    final queued = [
      if (shutter)
        for (final (i, batch) in batches.indexed)
          [
            for (final node in batch)
              _queueShutterCommand(node, (waited) async {
                if (await turns[i].future) {
                  await sendTo(node, waited: waited || i > 0);
                }
              }),
          ],
    ];
    try {
      for (final (i, batch) in batches.indexed) {
        // Disposed while the last batch was out: no more commands for nobody.
        if (!ref.mounted) break;
        turns[i].complete(true);
        await Future.wait(shutter ? queued[i] : batch.map(sendTo));
      }
    } finally {
      for (final turn in turns) {
        if (!turn.isCompleted) turn.complete(false);
      }
    }

    final result = DispatchResult(
      command: cmd,
      ok: targets.length - failedIds.length - dropped,
      // Filtered from targets, not collected in completion order, so the
      // summary lists projectors in workspace order.
      failed: [
        for (final n in targets)
          if (failedIds.contains(n.id)) n,
      ],
      skipped: skipped,
      // The same order of reasons as [skipReason].
      lensLocked: [
        for (final n in skipped)
          if (!unsupported(n) && lensBlocked(n)) n,
      ],
    );
    // Closes the batch's row, if there is one.
    if (batch != null && dropped < all.length && ref.mounted) {
      _logEvent(
        LogEvent(
          severity: result.allOk ? LogSeverity.info : LogSeverity.warning,
          type: LogEventType.command,
          message: commandLabel(cmd),
          source: source,
          batch: batch,
        ),
      );
    }
    return result;
  }

  // Shutter after a command: the rules are in domain/shutter_settling.dart.

  // Counts the changes made to each projector's shutter: a `QSH` read asked
  // for before the last of them says what was, and is dropped.
  final Map<String, int> _shutterChanges = {};
  void _noteShutterChange(String id) =>
      _shutterChanges.update(id, (n) => n + 1, ifAbsent: () => 1);

  // The shutter commands of each projector (address and port), one after
  // another: two that are out at once, each on its own connection, may arrive
  // in any order.
  final _shutterQueues = SerialQueues<(String, int)>();

  /// Runs [task] when every shutter command given to the projector at
  /// [ip]:[port] before has its reply and the state after it is known. Every
  /// shutter command is sent from here. A task must not wait for another one.
  Future<T> inShutterQueue<T>(String ip, int port, Future<T> Function() task) =>
      _shutterQueues.run((ip, port), task);

  Future<void> _queueShutterCommand(
    ProjectorNode node,
    Future<void> Function(bool waited) task,
  ) {
    _shutterCommands.add((nodeId: node.id, open: null));
    final waited = _shutterQueues.isBusy((node.ipAddress, node.port));
    return inShutterQueue(node.ipAddress, node.port, () => task(waited));
  }

  // The projectors whose shutter may still move after a command.
  final Map<String, _ShutterHold> _shutterHolds = {};
  final List<_ShutterHold> _shutterReadQueue = [];
  int _shutterReadsOut = 0;

  static ShutterStatus? _shutterStatus(bool? open) => switch (open) {
    null => null,
    true => ShutterStatus.open,
    false => ShutterStatus.closed,
  };

  /// The projector's `QSH` answer, or null when there is none, also when the
  /// protocol service was shut down over it.
  Future<String?> _askShutter(ProjectorNode node, {bool quick = false}) async {
    final ask = quick
        ? _protocolService.sendQuickQuery
        : _protocolService.sendRawCommand;
    try {
      return await ask(
        node.ipAddress,
        node.port,
        node.login,
        node.password,
        'QSH',
      );
    } catch (_) {
      return null;
    }
  }

  /// The hold of [node], not one its card got at another address since.
  _ShutterHold? _holdOf(ProjectorNode node) {
    final hold = _shutterHolds[node.id];
    return hold != null && _sameUnit(hold.node, node) ? hold : null;
  }

  /// Right before a shutter command to [node] goes out: ends the hold of the
  /// one before it, and says where a toggle leads.
  ({bool overlapped, bool? target}) _startShutterMove(
    ProjectorNode node,
    bool? readBefore,
  ) {
    final running = _holdOf(node)?.settling;
    if (running != null) _dropShutterHold(node.id);
    _noteShutterChange(node.id);
    return (
      overlapped: running != null,
      target: toggleTarget(running: running, readBefore: readBefore),
    );
  }

  /// Shows the state [settling] expects of [node] and holds it, unless its
  /// card is gone or has another address since. [tell]: whether
  /// [shutterCommands] gets it.
  void _holdShutter(
    ProjectorNode node,
    ShutterSettling settling, {
    required bool tell,
  }) {
    final id = node.id;
    if (!isStillAt(node)) return;
    _dropShutterHold(id);
    _noteShutterChange(id);
    final hold = _shutterHolds[id] = _ShutterHold(node, settling, tell: tell);
    for (final at in kShutterReadSteps) {
      final last = at == kShutterReadSteps.last;
      if (settling.reads || last) {
        hold.timers.add(Timer(at, () => _shutterStep(hold, last: last)));
      }
    }
    if (settling.open case final open?) {
      if (tell) _shutterCommands.add((nodeId: id, open: open));
      _showShutter(id, open);
    }
  }

  void _showShutter(String id, bool open) => _applyPollResult(
    id,
    (n) => n.copyWith(shutterStatus: _shutterStatus(open)!),
  );

  bool _dropShutterHold(String id) {
    final hold = _shutterHolds.remove(id);
    if (hold == null) return false;
    for (final t in hold.timers) {
      t.cancel();
    }
    _shutterReadQueue.remove(hold);
    return true;
  }

  /// Ends the hold of [id], if there is one. Answers asked for during it are
  /// dropped: they can still say what was before the shutter settled.
  void _endShutterHold(String id) {
    if (_dropShutterHold(id)) _noteShutterChange(id);
  }

  static bool _sameUnit(ProjectorNode a, ProjectorNode b) =>
      a.ipAddress == b.ipAddress &&
      a.port == b.port &&
      a.login == b.login &&
      a.password == b.password;

  /// Whether the card of [node] is still there with the address and login
  /// [node] has. What was asked of them is dropped otherwise.
  bool isStillAt(ProjectorNode node) =>
      state.any((n) => n.id == node.id && _sameUnit(n, node));

  /// Ends the holds whose card is gone or has another address or login.
  void _endStaleShutterHolds() {
    for (final hold in _shutterHolds.values.toList()) {
      final node = state.where((n) => n.id == hold.node.id).firstOrNull;
      if (node == null || !_sameUnit(node, hold.node)) {
        _endShutterHold(hold.node.id);
      }
    }
  }

  void _shutterStep(_ShutterHold hold, {required bool last}) {
    if (last && !hold.last) {
      hold.last = true;
      // From here on the projector's word counts, if it was asked from here on.
      _noteShutterChange(hold.node.id);
    }
    // The read that is out comes back here when the last step was reached.
    if (hold.reading) return;
    if (hold.settling.readsAt(last: hold.last)) {
      hold.reading = true;
      _shutterReadQueue.add(hold);
      _runShutterReads();
    } else if (hold.last) {
      _endShutterHold(hold.node.id);
    }
  }

  void _runShutterReads() {
    while (_shutterReadsOut < kShutterReadConcurrency &&
        _shutterReadQueue.isNotEmpty) {
      final hold = _shutterReadQueue.removeAt(0);
      final id = hold.node.id;
      // A poll under way brings the answer itself. Not surely at the last
      // step: it may have asked too early.
      if (_refreshingNodes.contains(id) || _dispatching.containsKey(id)) {
        hold.reading = false;
        if (hold.last) {
          hold.timers.add(
            Timer(kShutterReadRetry, () => _shutterStep(hold, last: true)),
          );
        }
        continue;
      }
      _shutterReadsOut++;
      unawaited(
        _readShutter(hold).whenComplete(() {
          _shutterReadsOut--;
          _runShutterReads();
        }),
      );
    }
  }

  Future<void> _readShutter(_ShutterHold hold) async {
    final node = hold.node;
    final id = node.id;
    final last = hold.last;
    final asked = _shutterChanges[id];
    _markBusy(id);
    final answer = await _askShutter(node);
    _markIdle(id);
    if (!identical(_shutterHolds[id], hold)) return;
    hold.reading = false;
    final open = _takeShutterAnswer(id, answer, askedAt: asked);
    if (open != null) _showShutter(id, open);
    if (!identical(_shutterHolds[id], hold)) return;
    if (last ||
        (hold.settling.endsOnFailedRead && shutterOpenIn(answer) == null)) {
      _endShutterHold(id);
    } else if (hold.last) {
      _shutterStep(hold, last: true);
    }
  }

  /// The one way of a `QSH` [answer] into the state: whether [id] is to be
  /// shown open, or null to leave it as it is. [askedAt] is the count of its
  /// shutter changes when it was asked.
  bool? _takeShutterAnswer(String id, String? answer, {required int? askedAt}) {
    final open = shutterOpenIn(answer);
    if (open == null || _shutterChanges[id] != askedAt) return null;
    final hold = _shutterHolds[id];
    if (hold == null) return open;
    switch (hold.settling.judge(open, last: hold.last)) {
      case ShutterAnswer.show:
        return open;
      case ShutterAnswer.holdBack:
        hold.settling = hold.settling.afterHoldingBack();
        return null;
      case ShutterAnswer.showAndEnd:
        _endShutterHold(id);
        if (hold.tell && open != hold.settling.open) {
          _shutterCommands.add((nodeId: id, open: open));
        }
        return open;
    }
  }

  /// Whether the shutter of [id] may still move after a command.
  bool isShutterHeld(String id) => _shutterHolds.containsKey(id);

  /// For [shutterOpenSince]: taken before the shutter is asked for.
  int shutterMark(String id) => _shutterChanges[id] ?? 0;

  /// Whether the shutter of [node] is open or on its way there, for a caller
  /// that asked for it itself after [mark] was taken and got [read]. Null
  /// when a command to it has no reply yet or its outcome is not known.
  bool? shutterOpenSince(ProjectorNode node, int mark, {required bool read}) {
    if (_shutterQueues.isBusy((node.ipAddress, node.port))) return null;
    if (_shutterHolds[node.id] case final hold?) return hold.settling.open;
    if (shutterMark(node.id) == mark) return read;
    final now = state.where((n) => n.id == node.id).firstOrNull;
    return now == null ? null : now.shutterStatus == ShutterStatus.open;
  }

  // Helper to fetch a single specific telemetry string without hitting the entire sequence
  // Returns the raw response (null on failure) so callers that need to know
  // whether the fetched value was actually usable — see
  // _refreshSignalAfterPowerOn — don't have to re-derive it from state,
  // which could still hold a stale reading from before this call.
  Future<String?> _pollSpecificTelemetry(
    ProjectorNode initialNode,
    String command,
  ) async {
    final project = _projectGeneration;
    // Re-find the node to ensure we have the most current credentials/IP
    final idx = state.indexWhere((n) => n.id == initialNode.id);
    if (idx == -1) return null;
    final node = state[idx];
    final shutterChanges = _shutterChanges[node.id];

    // QVX:POWI1/QVX:NSGS1 use the ER-preserving variant: an ER401 reading on
    // NSGS1 ("no signal") is real data we want to show immediately, not a
    // failure to swallow — see sendRawCommandPreservingErrorCodes.
    final preserveErrorCodes = command == 'QVX:POWI1' || command == 'QVX:NSGS1';
    final response = preserveErrorCodes
        ? await _protocolService.sendRawCommandPreservingErrorCodes(
            node.ipAddress,
            node.port,
            node.login,
            node.password,
            command,
          )
        : await _protocolService.sendRawCommand(
            node.ipAddress,
            node.port,
            node.login,
            node.password,
            command,
          );
    if (response == null || _isOver(project) || !isStillAt(node)) return null;
    final shutterOpen = command == 'QSH'
        ? _takeShutterAnswer(node.id, response, askedAt: shutterChanges)
        : null;

    state = state.map((n) {
      if (n.id != node.id) return n;
      switch (command) {
        case 'QSH':
          return n.copyWith(
            shutterStatus: _shutterStatus(shutterOpen) ?? n.shutterStatus,
          );
        case 'QVX:POWI1':
          final parsed = parsePowerStatus(response);
          return parsed == null ? n : n.copyWith(powerStatus: parsed);
        case 'QVX:NSGS1':
          return n.copyWith(
            signal: formatSignal(stripSignalKey(response), fallback: n.signal),
          );
        // Add other specific telemetry command parses here if needed later
      }
      return n;
    }).toList();
    return response;
  }

  /// One dispatch to the projectors of all [groupIds], so the concurrency
  /// cap spans them rather than applying per group. [takes] as in
  /// [sendCommandToNodes].
  Future<DispatchResult> sendCommandToGroups(
    Set<String> groupIds,
    String cmd, {
    required CommandSource source,
    bool Function(String model)? takes,
  }) => _dispatchToNodes(
    state.where((n) => groupIds.contains(n.groupId)),
    cmd,
    source: source,
    takes: takes,
  );

  Future<DispatchResult> sendCommandToAll(
    String cmd, {
    required CommandSource source,
    bool Function(String model)? takes,
  }) => _dispatchToNodes(state, cmd, source: source, takes: takes);

  /// Turns Lens lock on or off for the projectors with [ids]. A project
  /// edit (it marks the project changed) but no undo step: see
  /// [_mergeWithTelemetry]. One log line per projector that changed, of one
  /// kind, so a selection folds into one row.
  void setLensLocked(
    Iterable<String> ids,
    bool locked, {
    required CommandSource source,
  }) {
    final wanted = ids.toSet();
    final changed = [
      for (final n in state)
        if (wanted.contains(n.id) && n.lensLocked != locked) n,
    ];
    if (changed.isEmpty) return;
    final changedIds = {for (final n in changed) n.id};
    state = [
      for (final n in state)
        changedIds.contains(n.id) ? n.copyWith(lensLocked: locked) : n,
    ];
    _notifyStateChanged();
    final kind = locked ? LogGroupKind.lensLocked : LogGroupKind.lensUnlocked;
    for (final n in changed) {
      _logEvent(
        LogEvent(
          severity: LogSeverity.info,
          type: LogEventType.command,
          message: kind.title,
          projectorIp: n.ipAddress,
          projectorName: n.name,
          source: source,
          nodeId: n.id,
          groupKind: kind,
          projectorGroup: projectorGroupName(n, _groups),
        ),
      );
    }
  }

  /// [setLensLocked] for the selection: locks all of it unless all of it
  /// is locked already, the way a mixed checkbox turns on first.
  void toggleLensLockOfSelected({required CommandSource source}) {
    final selected = ref.read(selectionProvider);
    final nodes = state.where((n) => selected.contains(n.id));
    final lockState = lensLockState(nodes.map((n) => n.lensLocked));
    setLensLocked(selected, lockState != LensLockState.all, source: source);
  }

  /// Saves the Free grid handles of memory [slot] on node [id] when a Store
  /// has gone through, or clears them with a null [memory] (a Store of a
  /// grid without curved edges). A project edit (it marks the project
  /// changed) but no undo step: see [_mergeWithTelemetry].
  void setFreeGridCurves(
    String id,
    WarpSlot slot,
    FreeGridMemoryCurves? memory,
  ) {
    final index = state.indexWhere((n) => n.id == id);
    if (index == -1) return;
    final node = state[index];
    final next = FreeGridCurves.withMemory(node.freeGridCurves, slot, memory);
    if (next == node.freeGridCurves) return;
    state = [
      for (final n in state) n.id == id ? n.copyWith(freeGridCurves: next) : n,
    ];
    _notifyStateChanged();
  }

  // How long a power-transition tracking loop (below) may keep polling
  // before giving up and leaving the node on the regular poll cycle — well
  // above the ~2-19s standby/cooling and turning-on durations measured on a
  // PT-RQ25KE, generous enough for slower/older models without leaving a
  // stuck node polling forever (e.g. the command silently failed to reach
  // the projector despite `sendCommand` reporting success).
  static const _powerTransitionTimeout = Duration(minutes: 2);
  static const _powerTransitionPollInterval = Duration(seconds: 2);

  // QVX:NSGS1 lags QVX:POWI1 reaching ON by a couple of seconds even with a
  // real signal already connected — the projector hasn't finished locking to
  // it the instant POWI1 flips (measured ~2s behind on a PT-RQ25KE via
  // tool/power_status_probe.dart, 2026-09-21: POWI1 reached ON at +16s,
  // NSGS1 didn't report the real resolution until +18s). A single read right
  // at the ON transition reliably catches it still mid-lock and reads
  // ER401 — retrying briefly, bounded so a genuinely disconnected input
  // doesn't poll forever, avoids that false "NO SIGNAL".
  static const _signalCatchUpTimeout = Duration(seconds: 12);

  // One tracking loop per node — keyed so a command re-sent mid-transition
  // (e.g. POF while still turningOn) can cancel and replace the loop already
  // running for that node instead of running two in parallel.
  final Map<String, Timer> _powerTransitionTimers = {};

  /// Optimistically shows [transitional] immediately, then polls
  /// `QVX:POWI1` for [nodeId] every [_powerTransitionPollInterval] until it
  /// actually reaches [target] (or times out). This replaces guessing a
  /// fixed delay before re-checking telemetry: the real hardware transition
  /// (turningOn→on takes ~17-19s, cooling→standby ~2s on a PT-RQ25KE, but
  /// varies by model/conditions) is what ends the loop, not a timer. The
  /// instant [target] is actually observed, shutter and signal — neither
  /// meaningful mid-transition — are refreshed too, since that's the exact
  /// moment they become real again. Input is deliberately not re-fetched
  /// here: QIN already reads correctly in Standby, unlike QVX:NSGS1.
  void _startPowerTransitionTracking(
    String nodeId,
    PowerStatus transitional,
    PowerStatus target,
  ) {
    _powerTransitionTimers.remove(nodeId)?.cancel();

    state = state
        .map((n) => n.id == nodeId ? n.copyWith(powerStatus: transitional) : n)
        .toList();
    _notifyStateChanged();

    final project = _projectGeneration;
    final startedAt = DateTime.now();

    void scheduleNext() {
      final t = Timer(_powerTransitionPollInterval, () async {
        final node = state.where((n) => n.id == nodeId).firstOrNull;
        if (node == null) {
          _powerTransitionTimers.remove(nodeId);
          return;
        }

        await _pollSpecificTelemetry(node, 'QVX:POWI1');
        // onDispose and setNodes cancel the timer, not a callback already
        // past it.
        if (_isOver(project)) return;
        _notifyStateChanged();

        final updated = state.where((n) => n.id == nodeId).firstOrNull;
        final settled = updated?.powerStatus == target;
        final timedOut =
            DateTime.now().difference(startedAt) > _powerTransitionTimeout;
        if (!settled && !timedOut) {
          scheduleNext();
          return;
        }

        _powerTransitionTimers.remove(nodeId);
        if (settled && updated != null) {
          await _pollSpecificTelemetry(updated, 'QSH');
          if (_isOver(project)) return;
          if (target == PowerStatus.on) {
            await _refreshSignalAfterPowerOn(nodeId);
          } else {
            final afterShutter = state.where((n) => n.id == nodeId).firstOrNull;
            if (afterShutter != null) {
              await _pollSpecificTelemetry(afterShutter, 'QVX:NSGS1');
            }
          }
          if (!ref.mounted) return;
          _notifyStateChanged();
        }
      });
      _powerTransitionTimers[nodeId] = t;
    }

    scheduleNext();
  }

  /// Retries `QVX:NSGS1` for [nodeId] every [_powerTransitionPollInterval]
  /// until it reports a real reading or [_signalCatchUpTimeout] elapses —
  /// see that constant's doc comment for why a single read right at the
  /// turningOn→on transition isn't enough.
  Future<void> _refreshSignalAfterPowerOn(String nodeId) async {
    final project = _projectGeneration;
    final deadline = DateTime.now().add(_signalCatchUpTimeout);
    while (true) {
      final node = state.where((n) => n.id == nodeId).firstOrNull;
      if (node == null) return;
      final raw = await _pollSpecificTelemetry(node, 'QVX:NSGS1');
      if (!isUnusableSignalValue(stripSignalKey(raw))) return;
      if (DateTime.now().isAfter(deadline)) return;
      await Future.delayed(_powerTransitionPollInterval);
      if (_isOver(project)) return;
    }
  }

  /// Reflects a command another provider sent straight through the protocol
  /// service (Alignment mode) the same way [_dispatchToNodes] does. A shutter
  /// command is sent and noted in one task of [inShutterQueue].
  void noteCommandSent(String nodeId, String cmd) {
    _applyOptimisticUpdate(nodeId, cmd);
    final node = state.where((n) => n.id == nodeId).firstOrNull;
    if (node == null || !isShutterCommand(cmd)) return;
    final settling = ShutterSettling.after(
      cmd,
      ok: true,
      overlapped: _shutterHolds.containsKey(nodeId),
    );
    if (settling != null) _holdShutter(node, settling, tell: false);
  }

  void _applyOptimisticUpdate(String nodeId, String cmd) {
    if (!_commandsSent.isClosed) _commandsSent.add((nodeId: nodeId, cmd: cmd));
    if (cmd.startsWith('IIS:')) {
      _inputSwitches.update(nodeId, (n) => n + 1, ifAbsent: () => 1);
      final input = mapInputCode(cmd.substring(4));
      state = [
        for (final n in state)
          if (n.id == nodeId) n.copyWith(input: input) else n,
      ];
      _notifyStateChanged();
    } else if (cmd.startsWith('OTS:')) {
      state = state
          .map((n) => n.id == nodeId ? n.copyWith(testPattern: cmd) : n)
          .toList();
      _notifyStateChanged();
    } else if (cmd == 'PON') {
      // Does not end the hold of the shutter: a projector that is on already,
      // whatever its card shows, stays on and its shutter goes on moving.
      _startPowerTransitionTracking(
        nodeId,
        PowerStatus.turningOn,
        PowerStatus.on,
      );
    } else if (cmd == 'POF') {
      _endShutterHold(nodeId);
      _startPowerTransitionTracking(
        nodeId,
        PowerStatus.cooling,
        PowerStatus.standby,
      );
    }
  }

  /// Ends a card drag: the cards of [startPositions] (id to where each stood
  /// when the drag began) move by [totalDelta], the card [leaderId] (the one
  /// under the pointer) snaps to the grid and the rest follow by the same
  /// amount, the block is kept inside the canvas as a whole, and a block that
  /// would overlap another card settles in the nearest free spot (see
  /// [nearestFreeOffset]). [pointerInCard] is where the pointer holds the
  /// leader, for equally near spots. Every position is written at once, in one
  /// undo step; a drop that ends where the drag began leaves no step (and the
  /// redo stack alone). Returns whether any card moved.
  bool dropCards({
    required String leaderId,
    required Offset totalDelta,
    required Map<String, Offset> startPositions,
    Offset pointerInCard = Offset.zero,
  }) {
    final leaderStart = startPositions[leaderId];
    final startRects = [
      for (final n in state)
        if (startPositions[n.id] case final s?) cardRect(s.dx, s.dy),
    ];
    if (leaderStart == null || startRects.isEmpty) return false;
    final startBounds = boundsOf(startRects);

    // As the live drag shows it, then snapped by the leader.
    var shift = clampShiftToCanvas(startBounds, totalDelta);
    shift = clampShiftToCanvas(startBounds, snapShift(leaderStart, shift));

    final atDrop = [for (final r in startRects) r.shift(shift)];
    final others = [
      for (final n in state)
        if (!startPositions.containsKey(n.id)) cardRect(n.x, n.y),
    ];
    if (blockHitsOtherCard(atDrop, others)) {
      final settled = nearestFreeOffset(
        block: atDrop,
        others: others,
        start: startBounds.topLeft,
        pointer: leaderStart + shift + pointerInCard,
      );
      shift = settled - startBounds.topLeft;
    }
    if (shift == Offset.zero) return false;

    _saveSnapshot();
    state = [
      for (final n in state)
        if (startPositions[n.id] case final s?)
          n.copyWith(x: s.dx + shift.dx, y: s.dy + shift.dy)
        else
          n,
    ];
    return true;
  }

  /// Runs an Arrange [command] on the cards of [ids] (the selection): the
  /// cards are aligned, distributed or put in a grid ([grid] for
  /// [ArrangeCommand.arrangeInGrid]), see [arrangeResult]. Only those cards
  /// move. Every position is written at once, in one undo step; a result that
  /// equals the current positions, or that has no free place on the canvas,
  /// leaves everything as it is and no step. Returns whether any card moved.
  bool arrangeCards(
    Iterable<String> ids,
    ArrangeCommand command, {
    ArrangeGridOptions? grid,
  }) {
    final idSet = ids.toSet();
    final selected = [
      for (final n in state)
        if (idSet.contains(n.id)) n,
    ];
    final result = arrangeResult(command, selected, [
      for (final n in state)
        if (!idSet.contains(n.id)) cardRect(n.x, n.y),
    ], grid: grid);
    if (result == null) return false;
    final changes = selected.any((n) {
      final p = result[n.id]!;
      return p.dx != n.x || p.dy != n.y;
    });
    if (!changes) return false;

    _saveSnapshot();
    state = [
      for (final n in state)
        if (result[n.id] case final p?) n.copyWith(x: p.dx, y: p.dy) else n,
    ];
    return true;
  }

  void updateNode(
    String id,
    String ip,
    int port,
    String login,
    String password,
  ) {
    _saveSnapshot();
    state = state.map((node) {
      if (node.id == id) {
        return node.copyWith(
          ipAddress: ip,
          port: port,
          login: login,
          password: password,
          connectionStatus: ConnectionStatus.offline,
          polled: false,
          lastSeen: null,
          serialNumber: '-',
        );
      }
      return node;
    }).toList();
    // A new address is a new projector as far as "last seen" and the serial
    // go.
    _lastAnswer.remove(id);
    _endStaleShutterHolds();
    _notifyStateChanged();
    _checkAndSetNodeStatus(id, ip, port);
  }

  /// Moves every card whose address is [oldIp] to [newIp] in ONE undo step
  /// (port, login and password stay), and returns how many moved; none: no
  /// snapshot is taken. Projector Network Setup calls it once a unit that
  /// changed its address was seen at the new one, so the cards that pointed at
  /// it follow it. Like [updateNode], each moved card starts as a projector
  /// never seen (a new address is, as far as its serial and last seen go) and
  /// is checked right away on the new address.
  int retargetIp(String oldIp, String newIp) {
    final ids = {
      for (final n in state)
        if (n.ipAddress == oldIp) n.id,
    };
    if (ids.isEmpty) return 0;
    _saveSnapshot();
    state = [
      for (final n in state)
        if (ids.contains(n.id))
          n.copyWith(
            ipAddress: newIp,
            connectionStatus: ConnectionStatus.offline,
            polled: false,
            lastSeen: null,
            serialNumber: '-',
          )
        else
          n,
    ];
    ids.forEach(_lastAnswer.remove);
    _endStaleShutterHolds();
    _notifyStateChanged();
    for (final n in state.where((n) => ids.contains(n.id))) {
      _checkAndSetNodeStatus(n.id, newIp, n.port);
    }
    return ids.length;
  }

  /// Moves each card in [newIpById] to its address, all in ONE undo step, and
  /// returns how many moved; none: no snapshot is taken. The cards are named by
  /// id, so the addresses may be exchanged between them (a swap, a shift by
  /// one): the whole set is applied at once, never one card after another.
  /// Projector Network Setup calls it once at the end of a bulk run for the
  /// units that were seen at their new address. A card that is not in the
  /// project or already has its address is left alone. Each moved card starts
  /// as in [retargetIp].
  int retargetCards(Map<String, String> newIpById) {
    final moves = {
      for (final n in state)
        if (newIpById[n.id] case final ip? when ip != n.ipAddress) n.id: ip,
    };
    if (moves.isEmpty) return 0;
    _saveSnapshot();
    state = [
      for (final n in state)
        if (moves[n.id] case final ip?)
          n.copyWith(
            ipAddress: ip,
            connectionStatus: ConnectionStatus.offline,
            polled: false,
            lastSeen: null,
            serialNumber: '-',
          )
        else
          n,
    ];
    moves.keys.forEach(_lastAnswer.remove);
    _endStaleShutterHolds();
    _notifyStateChanged();
    for (final n in state.where((n) => moves.containsKey(n.id))) {
      _checkAndSetNodeStatus(n.id, n.ipAddress, n.port);
    }
    return moves.length;
  }

  // Drops every id-keyed tracking entry a deleted node leaves behind —
  // otherwise _refreshingNodes/_lastNodeRefresh/_lastWebSignalWrite/
  // _lastWebSignalBaseline/_powerTransitionTimers only ever grow for the
  // life of the app process.
  void _forgetNode(String id) {
    _refreshingNodes.remove(id);
    _dispatching.remove(id);
    _lastNodeRefresh.remove(id);
    _lastWebSignalWrite.remove(id);
    _lastWebSignalBaseline.remove(id);
    _powerTransitionTimers.remove(id)?.cancel();
    _lastAnswer.remove(id);
    _serialOwed.remove(id);
    _endShutterHold(id);
    _shutterChanges.remove(id);
    _inputSwitches.remove(id);
  }

  void deleteSelected() {
    _saveSnapshot();
    final selected = ref.read(selectionProvider);
    state = state.where((node) => !selected.contains(node.id)).toList();
    selected.forEach(_forgetNode);
    ref.read(selectionProvider.notifier).clear();
    _notifyStateChanged();
  }

  void deleteNode(String id) {
    _saveSnapshot();
    state = state.where((node) => node.id != id).toList();
    _forgetNode(id);
    ref.read(selectionProvider.notifier).removeIds([id]);
    _notifyStateChanged();
  }

  void selectNodeOnDown(String id, {bool multiSelect = false}) {
    final targetNode = state.where((n) => n.id == id).firstOrNull;
    if (targetNode == null) return;
    final selectionNotifier = ref.read(selectionProvider.notifier);
    if (multiSelect) {
      selectionNotifier.toggle(id);
    } else {
      // If not selected, select it and deselect others
      // If already selected, do nothing on mouse down to allow dragging multiple
      if (!ref.read(selectionProvider).contains(id)) {
        selectionNotifier.selectOnly(id);
      }
    }
  }

  void selectNodeOnTap(String id, {bool multiSelect = false}) {
    if (!multiSelect) {
      // On mouse up without drag, if no modifier key is pressed, ensure only this node is selected
      ref.read(selectionProvider.notifier).selectOnly(id);
    }
  }

  void deselectAll() {
    ref.read(selectionProvider.notifier).clear();
  }

  void selectAll() {
    ref.read(selectionProvider.notifier).set(state.map((n) => n.id).toSet());
  }

  void selectNodesInGroup(String groupId) {
    final ids = state
        .where((n) => n.groupId == groupId)
        .map((n) => n.id)
        .toSet();
    ref.read(selectionProvider.notifier).set(ids);
  }

  Set<String> _preDragSelection = {};

  void startMarqueeSelection({bool append = false}) {
    if (append) {
      _preDragSelection = Set<String>.of(ref.read(selectionProvider));
    } else {
      _preDragSelection = {};
      ref.read(selectionProvider.notifier).clear();
    }
  }

  void endMarqueeSelection() {
    _preDragSelection.clear();
  }

  void selectNodesInRect(Rect selectionRect, {bool append = false}) {
    final next = <String>{};
    for (final node in state) {
      final nodeRect = Rect.fromLTWH(node.x, node.y, kCardWidth, kCardHeight);
      final isOverlapping = selectionRect.overlaps(nodeRect);

      if (append) {
        final wasSelected = _preDragSelection.contains(node.id);
        // If appending (Ctrl/Cmd pressed): toggle the state of overlapping items
        if (isOverlapping ? !wasSelected : wasSelected) {
          next.add(node.id);
        }
      } else {
        // Normal selection: only overlapping items are selected
        if (isOverlapping) next.add(node.id);
      }
    }
    ref.read(selectionProvider.notifier).set(next);
  }
}

/// A shutter that may still move: the rule for its answers and the timers of
/// its reads.
class _ShutterHold {
  _ShutterHold(this.node, this.settling, {required this.tell});

  final ProjectorNode node;
  ShutterSettling settling;
  final bool tell;
  final List<Timer> timers = [];

  /// A read is out or waits for its turn.
  bool reading = false;

  /// The last step was reached.
  bool last = false;
}

class _WorkspaceSnapshot {
  final List<ProjectorNode> nodes;
  final List<ProjectorGroup> groups;

  const _WorkspaceSnapshot({required this.nodes, required this.groups});
}
