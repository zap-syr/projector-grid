import 'dart:async';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/atomic_file.dart';
import '../../../../core/services/panasonic_protocol_service.dart';
import '../../../../core/services/warp_backup_store.dart';
import '../../../../core/services/warp_transfer.dart';
import '../../domain/free_grid_curves.dart';
import '../../domain/free_grid_fit.dart';
import '../../domain/free_grid_view.dart';
import '../../domain/geometry_modes.dart';
import '../../domain/log_event.dart';
import '../../domain/projector_node.dart';
import '../../domain/warp_codec.dart';
import '../../domain/warp_control_grid.dart';
import '../../domain/warp_curve_grid.dart';
import '../../domain/warp_inverse.dart';
import '../../domain/warp_model_caps.dart';
import '../../domain/warp_session_state.dart';
import '../../domain/warp_table.dart';
import 'event_log_provider.dart';
import 'protocol_service_provider.dart';
import 'warp_backup_store_provider.dart';
import 'warp_window_close_guard_provider.dart';
import 'workspace_provider.dart';

part 'warp_edit_session_provider.g.dart';

/// How long a transfer waits for the regular poll to let go of the projector.
const Duration _claimTimeout = Duration(seconds: 3);

/// Overlays are cosmetic: they give up sooner.
const Duration _overlayClaimTimeout = Duration(seconds: 1);

/// Taking the overlay off waits longer than anything cosmetic: leaving it on
/// the projector is the one thing worse than a slow close.
const Duration _switchOffClaimTimeout = Duration(seconds: 5);

const Duration _claimStep = Duration(milliseconds: 100);

/// The least time between two live preview sends to one projector.
const Duration _previewGap = Duration(milliseconds: 120);

const String _busyMessage = 'Projector busy, try again';

/// The time of a Store, in UTC and whole seconds, which is all the projector
/// keeps (`GDTS1`): what the session holds and what the project saves with
/// the handles equal what a read returns.
DateTime _storeTime() {
  final n = DateTime.now().toUtc();
  return DateTime.utc(n.year, n.month, n.day, n.hour, n.minute, n.second);
}

/// What an overlay command shows, for the event log row of a failure, and the
/// footer line that says how the operator tries again: what the app really
/// resends is the cursor when the selection moves, the marks when it changes,
/// and the overlay when its switch goes off and on.
typedef _OverlayCommand = ({String what, String message});

const _OverlayCommand _cursorCommand = (
  what: 'the cursor',
  message:
      'The projector did not move the cursor. Select another point to retry.',
);
const _OverlayCommand _gridCommand = (
  what: 'the grid overlay',
  message:
      'The projector did not show the grid overlay. Switch it off and on to '
      'retry.',
);
const _OverlayCommand _marksCommand = (
  what: 'the point marks',
  message:
      'The projector did not take the point marks. Change the selection to '
      'retry.',
);
const _OverlayCommand _selectionCommand = (
  what: 'the cursor and the point marks',
  message:
      'The projector did not move the cursor. Select another point to retry.',
);

/// A line for the footer and its tooltip.
typedef _SessionLine = ({String text, String? detail});

/// A protocol reason as a tooltip line: the first letter and the hex of an
/// error code in capitals ("Projector error 0x8C (unknown error)").
String _detailText(String raw) {
  final text = raw.replaceAllMapped(
    RegExp(r'0x[0-9a-fA-F]+'),
    (m) => '0x${m[0]!.substring(2).toUpperCase()}',
  );
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

enum _WriteKind {
  store('Storing', 'stored', 'store', 'Store again'),
  restore('Restoring', 'restored from backup', 'restore', 'Restore again'),
  reset('Resetting', 'reset to neutral', 'reset', 'Reset again');

  const _WriteKind(this.progressive, this.done, this.noun, this.again);

  /// The retry the operator has: "Store again, or Reload to see what it
  /// holds."
  final String again;

  /// "Storing PC-1 failed at step 3 of 12".
  final String progressive;

  /// "Free Grid PC-1 stored".
  final String done;

  /// "Free Grid PC-1 store failed".
  final String noun;
}

/// How a write ended: whether the memory is written, whether its stored time or
/// grid size is missing, and why its working table was left out, if it was.
typedef _WriteOutcome = ({bool ok, bool incomplete, WarpWorkingTableGap? gap});

/// The free grid editor's session with one projector: the memory PC-1 to
/// PC-3 it shows, and every read and write of it. Not `keepAlive`: it lives
/// while the editor is open, and nothing else talks to the projector's warp
/// memories.
///
/// Every transfer claims the projector from the regular poll and the signal
/// watch first (`claimNodeForExternalPoll`), so one projector never sees
/// more than one of the app's transfers at a time.
@riverpod
class WarpEditSession extends _$WarpEditSession
    implements WarpCloseParticipant {
  late PanasonicProtocolService _service;
  late WorkspaceNotifier _workspace;
  late WarpBackupStore _backups;
  late EventLogNotifier _eventLog;

  // One of open, reload, selectMemory, store, restoreBackup, resetToNeutral
  // is running. They are not meant to overlap; the editor disables its
  // actions while [WarpSessionState.busy].
  bool _working = false;

  // Whether a memory was read in this session: only the first read can tell
  // that a model has no stored memories at all.
  bool _firstReadDone = false;

  // The backups this session must not replace: the ones it took, and the ones
  // it found marked as older than a write that did not finish. The backup is
  // the memory as it was before the app first wrote to it, so a later write,
  // or a write after a Reload, must not replace it.
  final Map<WarpSlot, WarpBackup> _backedUp = {};

  // The projector refused the inverted working table: the first frame in a
  // write, or a later one anywhere, where a write would stop half way too.
  // This session's writes leave it out until a whole one was saved.
  bool _withoutWorkingTable = false;

  // What the writes of this session left of the inverted working table in the
  // memories where it is not whole.
  final Map<WarpSlot, WarpWorkingTableState> _workingTables = {};

  // The projector took a frame of an inverted live preview in this session: it
  // may show one. Before that there is nothing to put back.
  bool _previewTaken = false;

  // A live preview may be on the projector, or a part of one: it was sent
  // since the memory was read or stored, and the stored table did not take its
  // place yet.
  bool _previewShown = false;

  // What [WarpSessionState.previewError] is made of, the first one that is set:
  // the last command that failed, until one works; that the grid folds, until
  // it does not; that the projector takes no preview, until the memory is
  // written or read again.
  _SessionLine? _commandLine;
  _SessionLine? _foldLine;
  _SessionLine? _refusalLine;

  // The next preview. [storedIn] is set when it is the stored table of that
  // memory: the edits were undone.
  ({WarpTable table, WarpSlot? storedIn})? _pendingPreview;
  bool _previewInFlight = false;
  DateTime? _lastPreviewAt;
  Timer? _previewTimer;
  Future<void> _overlayTail = Future<void>.value();

  // The switch the editor asked for with [open]: a retry before the model is
  // known repeats it, so a memory is only shown once the projector is in it.
  WarpSlot? _requestedSwitch;
  Future<void> Function()? _requestedBeforeSwitch;

  // The write that runs now, for the window close to wait for.
  Future<void>? _activeWrite;

  // What this session left on the projector. It stays set until an off was
  // sent, so a failed off is tried again when the mode or the window goes.
  bool _overlayOn = false;
  bool _cursorOn = false;

  // Marks of the selection that were sent and not taken off (an all-zero
  // frame that went out), and how many points the frame has.
  bool _marksOn = false;
  int _marksCount = 0;

  // The projector still answered a marks frame with a non-zero status after
  // [_primedMarks] sent the grid frame and the marks again: no more marks
  // frames this session (see [_noteMarksStatus]).
  bool _marksUnsupported = false;

  // A non-zero marks frame was accepted and has not been cleared since: some
  // marks are on the picture.
  bool _marksTaken = false;
  ({int columns, int rows, int rgb}) _overlayArgs = (
    columns: 3,
    rows: 3,
    rgb: 0x00FF00,
  );

  @override
  WarpSessionState build(String nodeId) {
    _service = ref.read(protocolServiceProvider);
    _workspace = ref.read(workspaceProvider.notifier);
    _backups = ref.read(warpBackupStoreProvider);
    _eventLog = ref.read(eventLogProvider.notifier);
    final guard = ref.read(warpWindowCloseGuardProvider);
    guard.register(this);
    ref.onDispose(() {
      _previewTimer?.cancel();
      guard.unregister(this);
    });
    return const WarpSessionState();
  }

  @override
  bool needsCloseSettle() =>
      _activeWrite != null || _overlayOn || _cursorOn || _marksOn;

  @override
  Future<void> settleForClose() async {
    final write = _activeWrite;
    if (write != null) await write;
    await switchOffTracked();
  }

  ProjectorNode get _node =>
      ref.read(workspaceProvider).firstWhere((n) => n.id == nodeId);

  WarpLink _linkFor(ProjectorNode n) => ProtocolWarpLink(
    _service,
    ip: n.ipAddress,
    port: n.port,
    login: n.login,
    password: n.password,
  );

  String _backupKey(ProjectorNode n, WarpModelCaps caps) =>
      '${n.ipAddress}|${caps.id}';

  // ---------------------------------------------------------------- claim

  /// Waits up to [timeout] for the projector. False when it stays busy, and
  /// when this session ended meanwhile (the claim is given back then).
  Future<bool> _claim(Duration timeout) async {
    var claimed = _workspace.claimNodeForExternalPoll(nodeId);
    // Counts its own waits rather than reading the clock, so a test with a
    // fake clock can run it.
    for (var waited = Duration.zero; !claimed && waited < timeout;) {
      await Future<void>.delayed(_claimStep);
      waited += _claimStep;
      claimed = _workspace.claimNodeForExternalPoll(nodeId);
    }
    if (claimed && !ref.mounted) {
      _release();
      return false;
    }
    return claimed;
  }

  void _release() => _workspace.releaseNodeFromExternalPoll(nodeId);

  // ----------------------------------------------------------------- open

  /// Whether the next write to the current memory first saves a backup of
  /// it: true until this session has written to that memory once, and never
  /// while a write that did not finish has left its backup to keep.
  bool takesBackupOnNextWrite() => !_backedUp.containsKey(state.slot);

  /// Finds out the model and loads a memory: the one the projector is in when
  /// that is PC-1 to PC-3, else PC-1. Reading does not change the mode.
  ///
  /// With [switchTo] the memory is read first, and only when it is there the
  /// projector is put in it with one `GMMI0` write (the data read is kept,
  /// there is no second read): the editor opens it from another geometry
  /// mode. A model the session cannot use is never written to, and neither
  /// is one whose first read says it has no memories.
  ///
  /// [beforeSwitch] runs after the memory was found and before the `GMMI0`
  /// write (the dialog's Quad Pixel Drive step).
  Future<void> open({
    WarpSlot? switchTo,
    Future<void> Function()? beforeSwitch,
  }) async {
    if (_working) return;
    _working = true;
    if (switchTo != null) {
      _requestedSwitch = switchTo;
      _requestedBeforeSwitch = beforeSwitch;
    }
    try {
      // A session opened again (the tile clicked after leaving the mode)
      // must not show the memory it held before.
      _beginLoad(state.slot);
      state = state.copyWith(
        phase: WarpSessionPhase.detecting,
        unsupportedReason: null,
        failureMessage: null,
        failureDetail: null,
      );
      final node = _node;
      if (!await _claim(_claimTimeout)) {
        if (ref.mounted) _fail(_busyMessage);
        return;
      }
      WarpModelCaps? caps;
      String? modeReply;
      Object? error;
      try {
        final mids = await _service.sendRawCommand(
          node.ipAddress,
          node.port,
          node.login,
          node.password,
          'QVX:MIDS1',
        );
        // Older models do not answer it: their name tells the row then.
        final qid = mids == null || warpModelIdFromMids(mids) == null
            ? await _service.sendRawCommand(
                node.ipAddress,
                node.port,
                node.login,
                node.password,
                'QID',
              )
            : null;
        caps = warpModelCapsFor(mids: mids, qid: qid);
        if (caps != null && warpModelSupported(caps) && switchTo == null) {
          modeReply = await _service.sendRawCommand(
            node.ipAddress,
            node.port,
            node.login,
            node.password,
            'QVX:GMMI0',
          );
        }
      } catch (e) {
        error = e;
      } finally {
        _release();
      }
      if (!ref.mounted) return;
      if (error != null) {
        _failRead(
          GeometryMode.forWarpSlot(switchTo ?? state.slot).label,
          error,
        );
        return;
      }
      if (caps == null) {
        state = state.copyWith(
          phase: WarpSessionPhase.unsupported,
          unsupportedReason: WarpUnsupportedReason.noModel,
        );
        return;
      }
      if (!warpModelSupported(caps)) {
        state = state.copyWith(
          caps: caps,
          phase: WarpSessionPhase.unsupported,
          unsupportedReason: WarpUnsupportedReason.format,
        );
        return;
      }
      state = state.copyWith(caps: caps);
      if (switchTo != null) {
        await _openInto(switchTo, beforeSwitch);
        return;
      }
      // A failed mode read is not handled here: the load reads it again and
      // reports the failure.
      final mode = modeReply == null
          ? null
          : GeometryMode.fromProtocol(modeReply.split('=').last);
      // Whichever memory it opens on, the projector must be in it: a
      // projector in Off or another mode ends in `failed`, not in a memory
      // shown while the projector is somewhere else.
      await _load(mode?.warpSlot ?? WarpSlot.pc1);
    } finally {
      _working = false;
    }
  }

  /// The [open] of a memory the projector is not in yet: read it, check that
  /// the model has it, then switch the projector and show what was read.
  Future<void> _openInto(
    WarpSlot slot,
    Future<void> Function()? beforeSwitch,
  ) async {
    _beginLoad(slot);
    final result = await _fetch(slot);
    if (result == null || !ref.mounted) return;
    if (_hasNoMemories(result)) {
      _markNotAvailable();
      return;
    }
    try {
      await beforeSwitch?.call();
    } catch (_) {
      // The step is the caller's to report (it did, to its own client): the
      // switch is still tried.
    }
    if (!ref.mounted) return;
    final node = _node;
    final mode = GeometryMode.forWarpSlot(slot);
    if (!await _claim(_claimTimeout)) {
      if (ref.mounted) _fail(_busyMessage);
      return;
    }
    var switched = false;
    Object? error;
    try {
      switched = await _service.sendCommand(
        node.ipAddress,
        node.port,
        node.login,
        node.password,
        'VXX:GMMI0=${mode.protocolValue}',
      );
    } catch (e) {
      error = e;
    } finally {
      _release();
    }
    if (!ref.mounted) return;
    if (!switched) {
      _fail(
        'Could not switch the projector to ${mode.label}. Try again.',
        detail: error?.toString(),
      );
      return;
    }
    await _present(slot, result);
  }

  // ----------------------------------------------------------------- read

  /// Switches the projector to memory [slot] (`GMMI0`), then reads it. Without
  /// a loaded model, while another call runs, or when the model has no
  /// memories this does nothing.
  Future<void> selectMemory(WarpSlot slot) async {
    final mode = GeometryMode.forWarpSlot(slot);
    if (!_canStartRead) return;
    _working = true;
    try {
      _beginLoad(slot);
      final node = _node;
      if (!await _claim(_claimTimeout)) {
        if (ref.mounted) _fail(_busyMessage);
        return;
      }
      var switched = false;
      Object? error;
      try {
        switched = await _service.sendCommand(
          node.ipAddress,
          node.port,
          node.login,
          node.password,
          'VXX:GMMI0=${mode.protocolValue}',
        );
      } catch (e) {
        error = e;
      } finally {
        _release();
      }
      if (!ref.mounted) return;
      if (!switched) {
        _fail(
          'Could not switch the projector to ${mode.label}. Try again.',
          detail: error?.toString(),
        );
        return;
      }
      await _load(slot);
    } finally {
      _working = false;
    }
  }

  /// Reads the current memory again. Opens the session instead while the
  /// model is not known yet. When the projector turns out not to be in the
  /// memory, nothing is shown and nothing is written: the operator selects
  /// the memory to switch it.
  Future<void> reload() async {
    // The model is not known yet (the first call was busy, or the worker
    // died): repeat what was asked, the switch included.
    if (state.caps == null) {
      return open(
        switchTo: _requestedSwitch,
        beforeSwitch: _requestedBeforeSwitch,
      );
    }
    if (!_canStartRead) return;
    _working = true;
    try {
      await _load(state.slot);
    } finally {
      _working = false;
    }
  }

  bool get _canStartRead =>
      !_working &&
      state.caps != null &&
      state.phase != WarpSessionPhase.unsupported;

  void _fail(String message, {String? detail}) {
    state = state.copyWith(
      phase: WarpSessionPhase.failed,
      failureMessage: message,
      failureDetail: detail,
      progressDone: 0,
      progressTotal: 0,
    );
  }

  /// A read that went wrong: the operator gets words and what to do; the
  /// reason goes to the event log and a tooltip.
  void _failRead(String label, Object error) {
    final reason = switch (error) {
      WarpProtocolException(:final message) => message,
      WarpTransportException(:final message) => message,
      _ => '$error',
    };
    // The mode is the read's first question: ER401 (not ready) and no reply
    // both say the projector gave none.
    final message = reason.contains('GMMI0')
        ? 'The projector did not report its geometry mode.'
        : 'The projector did not answer the read. Try again, or check that '
              'it is not busy.';
    final detail = 'Could not read $label: $reason';
    _fail(message, detail: detail);
    _logProblem('Free Grid $label read failed: $reason');
  }

  void _logProblem(String message, {LogSeverity severity = LogSeverity.error}) {
    final n = _nodeOrNull;
    _eventLog.log(
      LogEvent(
        severity: severity,
        type: LogEventType.command,
        message: message,
        projectorIp: n?.ipAddress,
        projectorName: n?.name,
        nodeId: nodeId,
      ),
    );
  }

  ProjectorNode? get _nodeOrNull =>
      ref.read(workspaceProvider).where((n) => n.id == nodeId).firstOrNull;

  /// Forgets the data of the memory shown so far: nothing of it may be
  /// written into [slot] if the read fails.
  void _beginLoad(WarpSlot slot) {
    // Both were about the memory shown so far.
    _foldLine = null;
    _refusalLine = null;
    _showLines();
    state = state.copyWith(
      phase: WarpSessionPhase.loading,
      slot: slot,
      failureMessage: null,
      failureDetail: null,
      lastStoreIncomplete: false,
      workingTableGap: null,
      storedAt: null,
      table: null,
      readHeader: null,
      rawBlock: null,
      holdsTable: false,
      controlGrid: null,
      curves: null,
      residual: null,
      readOnlyReason: null,
      undescribedDetail: false,
      backupTakenAt: null,
      backupOfUnstored: false,
    );
  }

  /// Reads memory [slot] under the claim. Null when it could not be read:
  /// the session is `failed` then, with the reason.
  Future<WarpReloadResult?> _fetch(WarpSlot slot) async {
    final caps = state.caps!;
    final node = _node;
    final label = GeometryMode.forWarpSlot(slot).label;
    if (!await _claim(_claimTimeout)) {
      if (ref.mounted) _fail(_busyMessage);
      return null;
    }
    WarpReloadResult? result;
    Object? error;
    try {
      result = await reloadWarpMemory(_linkFor(node), slot, caps);
    } catch (e) {
      // Whatever it was (a worker that died included), the session must not
      // stay in `loading`.
      error = e;
    } finally {
      _release();
    }
    if (!ref.mounted) return null;
    if (result == null) {
      _failRead(label, error ?? 'no answer');
      return null;
    }
    return result;
  }

  /// A first read that says the model has no memories at all.
  bool _hasNoMemories(WarpReloadResult result) =>
      result.read is WarpBlockNotAvailable &&
      !state.caps!.isNoInverse &&
      !state.caps!.isOlderModel &&
      !_firstReadDone;

  void _markNotAvailable() {
    state = state.copyWith(
      phase: WarpSessionPhase.unsupported,
      unsupportedReason: WarpUnsupportedReason.notAvailable,
    );
  }

  /// Reads [slot] and shows it. With [checkMode] a projector that is not in
  /// the memory ends the read in `failed` (nothing is shown, so nothing can
  /// be written to a memory the projector is not showing).
  Future<void> _load(WarpSlot slot, {bool checkMode = true}) async {
    _beginLoad(slot);
    final result = await _fetch(slot);
    if (result == null || !ref.mounted) return;
    if (_hasNoMemories(result)) {
      _markNotAvailable();
      return;
    }
    final mode = GeometryMode.forWarpSlot(slot);
    if (checkMode &&
        '+${result.mode.toString().padLeft(5, '0')}' != mode.protocolValue) {
      _fail(
        'The projector is not in ${mode.label}. Select ${mode.label} to '
        'switch it.',
        detail: 'GMMI0 is ${result.mode}, not ${mode.protocolValue}',
      );
      return;
    }
    await _present(slot, result);
  }

  /// Shows what was read from [slot]. Whatever goes wrong while the table is
  /// turned into a grid ends in `failed`, never in a stuck `loading`.
  Future<void> _present(WarpSlot slot, WarpReloadResult result) async {
    try {
      await _presentUnguarded(slot, result);
    } catch (e) {
      if (ref.mounted) _failRead(GeometryMode.forWarpSlot(slot).label, e);
    }
  }

  Future<void> _presentUnguarded(WarpSlot slot, WarpReloadResult result) async {
    final caps = state.caps!;
    final node = _node;
    final label = GeometryMode.forWarpSlot(slot).label;
    final read = result.read;

    final WarpTable table;
    Uint8List? rawBlock;
    var method = warpMethodFull;
    switch (read) {
      case WarpBlockRead():
        try {
          table = decodeTable(read.block, WarpEncoding.triple, caps.bits);
        } on FormatException catch (e) {
          _fail(
            '$label holds a table this app cannot read. Try another memory.',
            detail: 'Could not read $label: ${e.message}',
          );
          _logProblem('Free Grid $label read failed: ${e.message}');
          return;
        }
        rawBlock = read.block;
        method = read.method;
      case WarpBlockNotAvailable() || WarpBlockEmpty():
        table = identityWarpTable(caps.geometry);
    }
    _firstReadDone = true;

    var counts = result.gridCounts;
    WarpControlGrid? grid;
    WarpCurves? curves;
    double? residual;
    WarpReadOnlyReason? readOnlyReason;
    if (rawBlock == null) {
      grid = WarpControlGrid.identity(
        columns: counts.columns,
        rows: counts.rows,
        panelWidth: caps.panelWidth,
        panelHeight: caps.panelHeight,
      );
      residual = 0;
    } else if (table.planes.length != 1) {
      readOnlyReason = WarpReadOnlyReason.colourPlanes;
    } else {
      try {
        final fit = controlFromDense(
          table.planes.first,
          caps.geometry,
          columns: counts.columns,
          rows: counts.rows,
        );
        grid = fit.grid;
        residual = fit.residual;
        // The handles the project saved for this very memory (same stored
        // time, same grid size) describe a curved table far better than the
        // bilinear fit does; used when they really do.
        final saved = curvesForMemory(
          node.freeGridCurves,
          slot,
          result.storedAt,
          counts.columns,
          counts.rows,
        );
        if (saved != null) {
          final read = curveGridFromDense(
            table.planes.first,
            saved,
            caps.geometry,
            columns: counts.columns,
            rows: counts.rows,
          );
          if (read.residual < fit.residual) {
            grid = read.curveGrid.grid;
            curves = saved;
            residual = read.residual;
          }
        }
        // The table was stored from another size, and this model does not say
        // which: it is found from the table.
        if (!caps.keepsStoredValues && hasUndescribedDetail(residual)) {
          final size = closestFreeGridSize(table.planes.first, caps.geometry)!;
          final closest = controlFromDense(
            table.planes.first,
            caps.geometry,
            columns: size.columns,
            rows: size.rows,
          );
          grid = closest.grid;
          curves = null;
          residual = closest.residual;
          if (hasUndescribedDetail(residual)) {
            readOnlyReason = WarpReadOnlyReason.closestGrid;
          } else {
            counts = size;
          }
        }
      } on StateError {
        readOnlyReason = WarpReadOnlyReason.fit;
      }
    }

    WarpBackup? backup;
    try {
      backup = await _backups.load(_backupKey(node, caps), slot);
    } catch (_) {
      // A backup that cannot be read is no backup: the memory still shows.
    }
    if (!ref.mounted) return;
    // The memory shown may be half written.
    if (backup != null && backup.writeUnfinished) _backedUp[slot] = backup;
    _previewShown = false;
    state = state.copyWith(
      backupOfUnstored: backup != null && _isOfUnstored(backup, caps),
      phase: WarpSessionPhase.ready,
      storedAt: result.storedAt,
      gridCounts: counts,
      gridCountsDefaulted: result.gridCountsDefaulted,
      table: table,
      readHeader: rawBlock == null ? null : table.header,
      readMethod: method,
      rawBlock: rawBlock,
      holdsTable: rawBlock != null,
      controlGrid: grid,
      curves: curves,
      residual: residual,
      readOnlyReason: readOnlyReason,
      undescribedDetail: residual != null && hasUndescribedDetail(residual),
      backupTakenAt: backup?.takenAt,
    );
  }

  /// The operator agreed to edit the closest grid of a memory that no grid
  /// describes ([WarpReadOnlyReason.closestGrid]): from here on the live
  /// preview and Store take it. Nothing is sent for it, and the next read of a
  /// memory asks again.
  ///
  /// [slot] and [grid] are what the question was about: nothing happens when
  /// something else is shown by now.
  void editClosestGrid(WarpSlot slot, WarpControlGrid grid) {
    if (state.busy ||
        state.readOnlyReason != WarpReadOnlyReason.closestGrid ||
        state.slot != slot ||
        !identical(state.controlGrid, grid)) {
      return;
    }
    state = state.copyWith(readOnlyReason: null);
  }

  // ---------------------------------------------------------------- write

  /// Refuses what a write must not start from: no model, no memory loaded, a
  /// transfer running, or (for [allowReadOnly] false) a memory that cannot be
  /// edited.
  void _requireWritable({required bool allowReadOnly}) {
    if (_working) {
      throw StateError('a read or a transfer is already running');
    }
    if (state.phase == WarpSessionPhase.unsupported || state.caps == null) {
      throw StateError('this projector has no free grid memories');
    }
    if (state.table == null) throw StateError('no memory is loaded');
    if (!allowReadOnly && state.readOnly) {
      throw StateError('this memory is read-only');
    }
  }

  /// Stores [full], the table the editor built, into the current memory:
  /// the first write of the session backs the memory up first. [grid] is the
  /// control grid [full] was built from: once the write went through it is
  /// what the memory holds ([WarpSessionState.controlGrid]), and [curves], the
  /// curved edges it was built with, are what the project keeps for it (see
  /// [WorkspaceNotifier.setFreeGridCurves]).
  Future<void> store(
    WarpTable full, {
    required int gridColumns,
    required int gridRows,
    WarpControlGrid? grid,
    WarpCurves? curves,
  }) async {
    _requireWritable(allowReadOnly: false);
    _working = true;
    try {
      await _write(
        _WriteKind.store,
        full,
        gridColumns: gridColumns,
        gridRows: gridRows,
        header: state.readHeader,
        now: _storeTime(),
        writtenGrid: grid,
        writtenCurves: curves,
      );
    } finally {
      _working = false;
    }
  }

  /// Writes a neutral table (no correction) into the current memory. Allowed
  /// for a memory the editor cannot open: it is the way back to something
  /// editable, and it is backed up like any first write.
  Future<void> resetToNeutral({
    required int gridColumns,
    required int gridRows,
  }) async {
    _requireWritable(allowReadOnly: true);
    _working = true;
    try {
      final current = state.table!;
      final caps = state.caps!;
      await _write(
        _WriteKind.reset,
        identityWarpTable(caps.geometry, planes: current.planes.length),
        gridColumns: gridColumns,
        gridRows: gridRows,
        header: state.readHeader,
        now: _storeTime(),
        // A memory with one plane is a flat grid now, whatever it was before:
        // editable again. One with three planes stays out of the editor.
        writtenGrid: current.planes.length == 1
            ? WarpControlGrid.identity(
                columns: gridColumns,
                rows: gridRows,
                panelWidth: caps.panelWidth,
                panelHeight: caps.panelHeight,
              )
            : null,
      );
    } finally {
      _working = false;
    }
  }

  /// Puts the backup of the current memory back and reads the memory again.
  /// The table goes out through the normal store sequence, with the time and
  /// the numbers of control points the backup holds. The backup stays as it
  /// is. Throws a [StateError] when there is none.
  Future<void> restoreBackup() async {
    _requireWritable(allowReadOnly: true);
    _working = true;
    try {
      final caps = state.caps!;
      final slot = state.slot;
      final backup = await _backups.load(_backupKey(_node, caps), slot);
      if (backup == null) {
        throw StateError('there is no backup of this memory');
      }
      if (!ref.mounted) return;
      final WarpTable table;
      try {
        table = decodeTable(backup.block, WarpEncoding.triple, caps.bits);
      } on FormatException catch (e) {
        _fail('The backup is unusable: ${e.message}');
        return;
      }
      final counts = (
        columns: backup.gridColumns ?? warpDefaultGridCounts.columns,
        rows: backup.gridRows ?? warpDefaultGridCounts.rows,
      );
      final outcome = await _write(
        _WriteKind.restore,
        table,
        gridColumns: counts.columns,
        gridRows: counts.rows,
        header: table.header,
        now: backup.storedAt ?? DateTime.now().toUtc(),
        restoring: backup,
      );
      if (!outcome.ok || !ref.mounted) return;
      // Read back what was written: the projector was in the memory for the
      // write, so the mode is not asked again.
      await _load(slot, checkMode: false);
      if (ref.mounted && (outcome.incomplete || outcome.gap != null)) {
        state = state.copyWith(
          lastStoreIncomplete: outcome.incomplete,
          workingTableGap: outcome.gap,
        );
      }
    } finally {
      _working = false;
    }
  }

  /// Everything a Store, Restore and Reset share, known to the window close
  /// while it runs.
  Future<_WriteOutcome> _write(
    _WriteKind kind,
    WarpTable table, {
    required int gridColumns,
    required int gridRows,
    required Uint8List? header,
    required DateTime now,
    WarpBackup? restoring,
    WarpControlGrid? writtenGrid,
    WarpCurves? writtenCurves,
  }) async {
    final run = _writeInner(
      kind,
      table,
      gridColumns: gridColumns,
      gridRows: gridRows,
      header: header,
      now: now,
      restoring: restoring,
      writtenGrid: writtenGrid,
      writtenCurves: writtenCurves,
    );
    _activeWrite = run.then<void>((_) {}, onError: (Object _) {});
    try {
      return await run;
    } finally {
      _activeWrite = null;
    }
  }

  /// Failures end in the `failed` phase and an event log row; the session
  /// stays usable.
  Future<_WriteOutcome> _writeInner(
    _WriteKind kind,
    WarpTable table, {
    required int gridColumns,
    required int gridRows,
    required Uint8List? header,
    required DateTime now,
    WarpBackup? restoring,
    WarpControlGrid? writtenGrid,
    WarpCurves? writtenCurves,
  }) async {
    final caps = state.caps!;
    final slot = state.slot;
    final node = _node;
    final label = GeometryMode.forWarpSlot(slot).label;
    var done = 0;
    var total = 0;

    // Without its working table the picture would not match the memory. Only a
    // Restore may write such a grid: it puts back what was there.
    final noTable = kind == _WriteKind.restore
        ? null
        : whyNoWorkingTable(table, caps);
    if (noTable != null) {
      _commandLine = null;
      _foldLine = (
        text: noTable.folded
            ? 'This grid folds over itself, this model cannot store it. Undo '
                  'the fold.'
            : 'This model cannot store this grid. Undo the last change.',
        detail: null,
      );
      _showLines();
      _logProblem(
        'Free Grid $label ${kind.noun} failed, nothing was sent: '
        '${noTable.reason}',
      );
      return (ok: false, incomplete: false, gap: null);
    }

    // A preview still waiting would land after the store and undo it.
    _dropPendingPreview();
    // A newer action: what a preview or a put-back said before is old. That
    // the projector takes no preview is still on the switch.
    _commandLine = null;
    _foldLine = null;
    _refusalLine = null;
    state = state.copyWith(
      phase: WarpSessionPhase.storing,
      writeKind: WarpWriteKind.values.byName(kind.name),
      failureMessage: null,
      previewError: null,
      previewErrorDetail: null,
      lastStoreIncomplete: false,
      workingTableGap: null,
      progressDone: 0,
      progressTotal: 0,
    );

    WarpStoreResult? result;
    WarpWorkingTableRefusal? refusal;
    DateTime? backupTakenAt;
    // Set when this write settles the backup: whether the memory had ever been
    // stored then.
    bool? backupOfUnstored;
    // The backup as this write marked it on disk, null before that.
    ({WarpBackup backup, bool wasUnfinished})? marked;
    // Why it failed, for the log; and for the editor, which also says what
    // state the projector may be in.
    String? reason;
    var nothingSent = true;

    // An earlier write may have left a part of a working table in this memory.
    final workingTable = _workingTables[slot] ?? WarpWorkingTableState.whole;
    // The projector stopped taking the working table, so there was no SAVE.
    var stopped = false;
    // A backup without a working table cannot take the place of that part.
    WarpNoInverseException? needsReset;

    if (!await _claim(_claimTimeout)) {
      if (!ref.mounted) return (ok: false, incomplete: false, gap: null);
      reason = _busyMessage;
    } else {
      try {
        // Before the backup: a table that cannot be encoded must not replace
        // the backup of an earlier session.
        checkWarpStorable(table, caps);
        marked = await _markBackup(node, caps, slot, restoring: restoring);
        if (restoring == null) {
          backupTakenAt = marked.backup.takenAt;
          backupOfUnstored = _isOfUnstored(marked.backup, caps);
          _backedUp[slot] = marked.backup;
        }
        nothingSent = false;
        result = await storeWarpMemory(
          _linkFor(node),
          slot: slot,
          caps: caps,
          full: table,
          readHeader: header,
          gridColumns: gridColumns,
          gridRows: gridRows,
          now: now,
          // A part of a table must not be saved: the projector is asked again.
          withWorkingTable:
              !_withoutWorkingTable ||
              workingTable != WarpWorkingTableState.whole,
          workingTable: workingTable,
          onWorkingTable: (now) => now == WarpWorkingTableState.whole
              ? _workingTables.remove(slot)
              : _workingTables[slot] = now,
          onProgress: (d, t) {
            done = d;
            total = t;
            if (ref.mounted) {
              state = state.copyWith(progressDone: d, progressTotal: t);
            }
          },
        );
        refusal = result.refusal;
        if (refusal != null) _withoutWorkingTable = true;
        if (result.fpgaEncoding != null) _withoutWorkingTable = false;
        _previewShown = false;
      } on WarpWorkingTableRefusal catch (e) {
        refusal = e;
        reason = e.message;
        stopped = true;
        _withoutWorkingTable = true;
      } on WarpNoInverseException catch (e) {
        nothingSent = true;
        needsReset = e;
        reason =
            '${e.reason}, and the memory still holds a part of an earlier '
            'write';
      } on WarpNotEncodableException catch (e) {
        nothingSent = true;
        reason =
            'the shape does not fit the projector: ${e.check.badCount} '
            'table node(s) are out of range';
      } on WarpProtocolException catch (e) {
        reason = e.message;
      } on WarpTransportException catch (e) {
        reason = e.message;
      } on _BackupFailedException catch (e) {
        reason = 'the backup could not be saved (${e.cause})';
      } on ArgumentError catch (e) {
        // The encoders refuse before the first frame.
        nothingSent = true;
        reason = '${e.message}';
      } catch (e) {
        // Whatever it was, the phase must not stay `storing`.
        reason = '$e';
      } finally {
        _release();
      }
    }

    // The mark comes off after a write that finished, and after one that sent
    // nothing and found none, also when the editor closed meanwhile. Where it
    // stays, the session keeps that backup too, a Restore's included.
    if (marked != null) {
      final off =
          (result != null || (nothingSent && !marked.wasUnfinished)) &&
          await _unmarkBackup(marked.backup, label);
      if (!off) _backedUp[slot] = marked.backup;
    }

    final warpResult = result;
    // A model that never keeps the two values has lost nothing, whatever it
    // answered to them: the memory is stored as well as it can be.
    final incomplete =
        warpResult != null && !warpResult.complete && caps.keepsStoredValues;
    final String? failure;
    String? failureDetail;
    final String logMessage;
    var severity = LogSeverity.success;
    if (warpResult == null) {
      final step = 'step ${done + 1}${total > 0 ? ' of $total' : ''}';
      // One line that ends with what to do; the reason is the tooltip's.
      failure = needsReset != null
          ? '$label is not complete and this backup '
                '${needsReset.folded ? 'folds over itself' : 'has no table '
                          'for the picture'}. Reset to neutral first, then '
                'restore.'
          : nothingSent
          ? '${kind.progressive} $label failed, nothing was sent. Try again.'
          : stopped
          ? '$label was not saved, the projector stopped taking the table for '
                'its picture. Reload to see what it holds.'
          : '${kind.progressive} $label failed at $step, it may be partly '
                'written. ${kind.again}, or Reload to see what it holds.';
      failureDetail = reason;
      logMessage = nothingSent
          ? 'Free Grid $label ${kind.noun} failed, nothing was sent: $reason'
          : 'Free Grid $label ${kind.noun} failed at $step: $reason';
      severity = LogSeverity.error;
    } else if (warpResult.gap case final gap?) {
      failure = null;
      final why = refusal == null ? '' : ' (${refusal.message})';
      logMessage =
          'Free Grid $label ${kind.done}, but ${freeGridGapReason(gap)}$why. '
          '$freeGridGapAdvice';
      severity = LogSeverity.warning;
    } else if (incomplete) {
      failure = null;
      final why = switch (warpResult.metadataError) {
        WarpProtocolException(:final message) ||
        WarpTransportException(:final message) => ' ($message)',
        null => '',
        final error => ' ($error)',
      };
      logMessage =
          'Free Grid $label ${kind.done}, but the stored time or the number '
          'of control points could not be saved$why';
      severity = LogSeverity.warning;
    } else {
      failure = null;
      logMessage = 'Free Grid $label ${kind.done}';
    }
    _eventLog.log(
      LogEvent(
        severity: severity,
        type: LogEventType.command,
        message: logMessage,
        projectorIp: node.ipAddress,
        projectorName: node.name,
        nodeId: node.id,
      ),
    );
    if (!ref.mounted) {
      return (
        ok: warpResult != null,
        incomplete: incomplete,
        gap: warpResult?.gap,
      );
    }

    // A preview that was still on its way when the write began may have been
    // refused since: how the write ended is newer.
    _refusalLine = null;
    _showLines();
    final takenAt = backupTakenAt ?? state.backupTakenAt;
    if (warpResult == null) {
      state = state.copyWith(
        phase: WarpSessionPhase.failed,
        workingTableRefusal: refusal,
        failureMessage: failure,
        failureDetail: failureDetail,
        progressDone: 0,
        progressTotal: 0,
        backupTakenAt: takenAt,
        backupOfUnstored: backupOfUnstored ?? state.backupOfUnstored,
      );
      return (ok: false, incomplete: false, gap: null);
    }
    // The project keeps the handles of what the memory holds, with the time
    // it was stored at: only a Store of curved edges that set the time leaves
    // an entry, and every other write (a Store without curves, a Reset, a
    // Restore, a time that could not be saved) removes the one that was
    // there, as it no longer describes the memory.
    final curved =
        kind == _WriteKind.store &&
        writtenCurves != null &&
        writtenCurves.curvedCount > 0 &&
        warpResult.dateSaved;
    _workspace.setFreeGridCurves(
      node.id,
      slot,
      curved
          ? FreeGridMemoryCurves(
              storedAt: now,
              columns: gridColumns,
              rows: gridRows,
              curves: writtenCurves,
            )
          : null,
    );
    state = state.copyWith(
      phase: WarpSessionPhase.ready,
      workingTableRefusal: refusal,
      table: table,
      holdsTable: true,
      // What the memory holds now is the grid the table was built from: the
      // stored shape has no detail the grid cannot describe, and it is the
      // new "as last stored" the editor compares its edits with.
      controlGrid: writtenGrid ?? state.controlGrid,
      curves: writtenGrid != null ? writtenCurves : state.curves,
      residual: writtenGrid != null ? 0.0 : state.residual,
      undescribedDetail: writtenGrid != null ? false : state.undescribedDetail,
      readOnlyReason: writtenGrid != null ? null : state.readOnlyReason,
      storedAt: warpResult.dateSaved ? now : state.storedAt,
      // A model that does not keep them has nothing else to go by.
      gridCounts: warpResult.gridCountsSaved || !caps.keepsStoredValues
          ? (columns: gridColumns, rows: gridRows)
          : state.gridCounts,
      gridCountsDefaulted: warpResult.gridCountsSaved
          ? false
          : state.gridCountsDefaulted,
      lastStoreIncomplete: incomplete,
      workingTableGap: warpResult.gap,
      progressDone: 0,
      progressTotal: 0,
      backupTakenAt: takenAt,
      backupOfUnstored: backupOfUnstored ?? state.backupOfUnstored,
    );
    return (ok: true, incomplete: incomplete, gap: warpResult.gap);
  }

  /// Whether a Restore of [backup] puts the memory back to no correction:
  /// nothing had been stored there. A model that keeps no stored time does not
  /// tell, so its table decides.
  bool _isOfUnstored(WarpBackup backup, WarpModelCaps caps) {
    if (caps.keepsStoredValues) return backup.storedAt == null;
    try {
      final table = decodeTable(backup.block, WarpEncoding.triple, caps.bits);
      return isIdentityWarpTable(table, caps.geometry);
    } on FormatException {
      return false;
    }
  }

  /// Before the first frame of a write: the backup on disk says that a write
  /// is under way. It is [restoring] for a Restore, the one this session
  /// keeps, or one that an earlier write did not finish after. Else the memory
  /// as it was read becomes the new backup.
  Future<({WarpBackup backup, bool wasUnfinished})> _markBackup(
    ProjectorNode node,
    WarpModelCaps caps,
    WarpSlot slot, {
    WarpBackup? restoring,
  }) async {
    // Taken before the wait: the editor can close during it.
    final read = state;
    // Looked at again: it may have been held when the memory was read.
    final onDisk =
        restoring ?? await _backups.load(_backupKey(node, caps), slot);
    final kept = _backedUp[slot];
    final unfinished = onDisk?.writeUnfinished ?? false;
    final backup =
        (restoring != null || kept != null || unfinished
            ? onDisk ?? kept
            : null) ??
        _backupOf(read, node, caps, slot);
    if (!unfinished) {
      try {
        await _backups.save(backup.withWriteUnfinished(true));
      } catch (e) {
        throw _BackupFailedException(e);
      }
    }
    // A kept one that is gone from disk may have had the mark: it stays then.
    return (
      backup: backup,
      wasUnfinished: onDisk?.writeUnfinished ?? kept != null,
    );
  }

  /// False when the mark could not be taken off.
  Future<bool> _unmarkBackup(WarpBackup backup, String label) async {
    try {
      await _backups.save(backup.withWriteUnfinished(false));
      return true;
    } catch (e) {
      // The mark stays, the safe side: the next session keeps this backup.
      AppLog.warn(
        'Free Grid $label: the backup of ${backup.projectorKey} still says '
        'that its last write did not finish (${describeConfigError(e)})',
      );
      return false;
    }
  }

  /// The memory as it was read, or the neutral table when it was empty, so
  /// Restore brings back what was there.
  WarpBackup _backupOf(
    WarpSessionState s,
    ProjectorNode node,
    WarpModelCaps caps,
    WarpSlot slot,
  ) {
    final Uint8List block;
    final int method;
    final raw = s.rawBlock;
    if (raw != null) {
      block = raw;
      method = s.readMethod;
    } else {
      final neutral = encodeTable(
        identityWarpTable(caps.geometry),
        WarpEncoding.triple,
        caps.bits,
      );
      block = Uint8List.fromList([...neutral.head, ...neutral.points]);
      method = warpMethodFull;
    }
    return WarpBackup(
      projectorKey: _backupKey(node, caps),
      modelId: caps.id,
      slot: slot,
      takenAt: DateTime.now().toUtc(),
      type: warpTypeCode(caps.fullBase, slot),
      method: method,
      gridColumns: s.gridCountsDefaulted ? null : s.gridCounts.columns,
      gridRows: s.gridCountsDefaulted ? null : s.gridCounts.rows,
      storedAt: s.storedAt,
      block: block,
    );
  }

  // -------------------------------------------------------------- preview

  bool get _liveAllowed =>
      state.caps != null &&
      state.table != null &&
      state.phase != WarpSessionPhase.unsupported &&
      !state.busy;

  /// Shows [full] on the projector without storing it (the live RAM), while
  /// the editor is dragged. At most one send is in flight, two sends are at
  /// least 120 ms apart, and of the tables that arrive meanwhile only the
  /// latest goes out. Dropped while a read or a write runs (only the stored
  /// table waits for a read of its memory), and where there is no live preview
  /// ([WarpSessionState.livePreviewAvailable]). A failure goes to
  /// [WarpSessionState.previewError] and leaves the phase alone.
  void preview(WarpTable full) {
    if (!_liveAllowed || !state.livePreviewAvailable || state.readOnly) return;
    _pendingPreview = (
      table: full,
      storedIn: identical(full, state.table) ? state.slot : null,
    );
    _pumpPreview();
  }

  void _pumpPreview() {
    if (!ref.mounted ||
        _previewInFlight ||
        _previewTimer != null ||
        _pendingPreview == null) {
      return;
    }
    final last = _lastPreviewAt;
    final wait = last == null
        ? Duration.zero
        : _previewGap - DateTime.now().difference(last);
    if (wait <= Duration.zero) {
      unawaited(_sendPreview());
      return;
    }
    _previewTimer = Timer(wait, () {
      _previewTimer = null;
      _pumpPreview();
    });
  }

  Future<void> _sendPreview() async {
    final pending = _pendingPreview!;
    final undone = pending.storedIn == state.slot;
    _pendingPreview = null;
    _previewInFlight = true;
    _lastPreviewAt = DateTime.now();
    try {
      // The stored table of the memory that is read again waits for the read,
      // or the edit before it stays on the picture.
      if (undone && state.phase == WarpSessionPhase.loading) {
        _pendingPreview ??= pending;
        return;
      }
      if (!_liveAllowed) return;
      // Another memory is shown by now.
      if (pending.storedIn != null && !undone) return;
      // A memory that is only shown was read since: an edit from before must
      // not go out any more.
      if (state.readOnly && !undone) return;
      // As it was read last.
      final table = undone ? state.table! : pending.table;
      final caps = state.caps!;
      final link = _linkFor(_node);
      // A poll holds the projector: keep the table for the next tick.
      if (!_workspace.claimNodeForExternalPoll(nodeId)) {
        _pendingPreview ??= pending;
        return;
      }
      String? error;
      _SessionLine? fold;
      try {
        await _writePreview(link, caps, table);
      } on WarpNotEncodableException catch (e) {
        error =
            'Preview skipped: ${e.check.badCount} table node(s) are out of '
            'range';
      } on WarpNoInverseException catch (e) {
        fold = (
          text: e.folded
              ? 'This grid folds over itself, the projector still shows the '
                    'last one'
              : 'This grid has no live preview, the projector still shows the '
                    'last one',
          detail: null,
        );
      } on WarpWorkingTableRefusal catch (e) {
        _refusePreviews(e);
      } on WarpProtocolException catch (e) {
        error = e.message;
      } on WarpTransportException catch (e) {
        error = e.message;
      } finally {
        _release();
      }
      _commandLine = error == null ? null : (text: error, detail: null);
      _foldLine = fold;
      _showLines();
    } finally {
      _previewInFlight = false;
      _pumpPreview();
    }
  }

  /// [writeWarpPreview], and what it means for [_previewShown].
  Future<void> _writePreview(
    WarpLink link,
    WarpModelCaps caps,
    WarpTable full,
  ) async {
    final before = _previewShown;
    final stored = state.table;
    // Before the first frame: one that is cut off half way counts too.
    _previewShown = true;
    // Stays null when the answer to the first frame was an error.
    WarpWorkingTableState? firstFrame;
    try {
      await writeWarpPreview(
        link,
        caps: caps,
        full: full,
        onFirstFrame: (now) {
          firstFrame = now;
          if (now == WarpWorkingTableState.partial) _previewTaken = true;
        },
      );
      if (identical(full, stored)) _previewShown = false;
      // The picture comes from the table that just went out.
      _clearGap();
    } on WarpNotEncodableException {
      _previewShown = before;
      rethrow;
    } on WarpNoInverseException {
      _previewShown = before;
      rethrow;
    } on WarpProtocolException {
      // A refusal is one of these too.
      if (firstFrame == null &&
          caps.workingTable == WarpWorkingTable.inverted) {
        _previewShown = before;
      }
      rethrow;
    }
  }

  void _clearGap() {
    if (!ref.mounted || state.workingTableGap == null) return;
    state = state.copyWith(workingTableGap: null);
    _showLines();
  }

  /// The grid was edited: what was said about the picture of the stored one is
  /// old.
  void gridEdited() => _clearGap();

  void _dropPendingPreview() {
    _previewTimer?.cancel();
    _previewTimer = null;
    _pendingPreview = null;
  }

  /// The projector does not take the live preview: nothing more of it is sent
  /// in this session.
  void _refusePreviews(WarpWorkingTableRefusal refusal) {
    // A Store would stop half way too, and leave a part of a table.
    if (refusal.frameNumber > 1) _withoutWorkingTable = true;
    if (!ref.mounted) return;
    _dropPendingPreview();
    state = state.copyWith(previewRefused: true, workingTableRefusal: refusal);
    _refusalLine = (
      text: _previewShown
          ? 'The projector refused the live preview, the last one may still '
                'show. Store still works.'
          : 'This projector does not take the live preview, Store still works',
      detail: _detailText(refusal.message),
    );
    _logProblem('The projector refused the live preview: ${refusal.message}');
  }

  /// The live preview was switched off: what it said about a grid that folds
  /// goes with it.
  void livePreviewSwitchedOff() {
    if (state.caps?.workingTable != WarpWorkingTable.inverted) return;
    // It could only say it again.
    _dropPendingPreview();
    _foldLine = null;
    _showLines();
  }

  /// The grid changed and is not previewed: while the footer says that it
  /// folds, [table] builds the new one to see whether it still does.
  void gridChanged(WarpTable Function() table) {
    final caps = state.caps;
    if (_foldLine == null || caps == null) return;
    if (warpTableFolds(table(), caps.geometry)) return;
    _foldLine = null;
    _showLines();
  }

  /// Completes when the write that runs now (if any) has ended.
  Future<void> waitForActiveWrite() async {
    final write = _activeWrite;
    if (write != null) await write;
  }

  /// Puts the memory as last read or stored ([WarpSessionState.table]) back
  /// into the projector's RAM, at once: the edits the live preview showed go
  /// away, nothing is stored (no Store, no SAVE). Waits for a write that runs
  /// and for the preview in flight, drops the previews still waiting, and
  /// waits for the projector like a close does. True when it went out; on a
  /// failure [WarpSessionState.previewError] says what to do (with the
  /// reason as [WarpSessionState.previewErrorDetail]) and, unless
  /// [logFailure] is false, an event log row names the projector and the
  /// memory: the caller then keeps what it was going to discard.
  ///
  /// Where there is no live preview nothing is sent and it is true: the edits
  /// were never on the projector, or (a refusal after previews that worked)
  /// nothing can take them off, which the footer and the event log say. The
  /// same goes for a stored grid without a working table when no preview was
  /// sent since it was read or stored: the projector still shows the memory.
  /// And a projector that never took a frame of an inverted live preview does
  /// not hold the operator up: a failure is true as well, with the same two
  /// lines when a preview was sent.
  Future<bool> resendStored({bool logFailure = true}) async {
    final write = _activeWrite;
    if (write != null) await write;
    // A preview still waiting would land after this and bring the edits back.
    _dropPendingPreview();
    while (ref.mounted && _previewInFlight) {
      await Future<void>.delayed(_claimStep);
    }
    if (!ref.mounted) return false;
    final caps = state.caps;
    final table = state.table;
    if (caps == null || table == null) return false;
    final label = GeometryMode.forWarpSlot(state.slot).label;
    if (!state.livePreviewAvailable) {
      _foldLine = null;
      _leftWithoutPreview(label);
      return true;
    }
    if (!_previewShown && whyNoWorkingTable(table, caps) != null) {
      _commandLine = null;
      _foldLine = null;
      _showLines();
      return true;
    }
    final link = _linkFor(_node);
    final shown = _previewShown;
    var sent = false;
    String? error;
    var hint = 'Discard the changes again to retry, or Store them.';
    if (!await _claim(_switchOffClaimTimeout)) {
      error = _busyMessage;
    } else {
      sent = true;
      try {
        await _writePreview(link, caps, table);
      } on WarpNoInverseException catch (e) {
        error = e.folded
            ? 'the stored grid folds over itself'
            : 'the stored grid has no live preview';
        hint = 'Undo the changes, or Store them.';
      } on WarpWorkingTableRefusal catch (e) {
        _commandLine = null;
        _foldLine = null;
        _refusePreviews(e);
        _leftWithoutPreview(label);
        return true;
      } on WarpProtocolException catch (e) {
        error = e.message;
      } on WarpTransportException catch (e) {
        error = e.message;
      } catch (e) {
        error = '$e';
      } finally {
        _release();
      }
    }
    final neverTaken =
        sent &&
        !_previewTaken &&
        caps.workingTable == WarpWorkingTable.inverted;
    if (!ref.mounted) return error == null || neverTaken;
    if (error == null) {
      _commandLine = null;
      _foldLine = null;
      _showLines();
      return true;
    }
    if (neverTaken) {
      _commandLine = null;
      _foldLine = null;
      _previewShown = false;
      if (shown) {
        final text =
            'The projector did not answer the live preview, $label may still '
            'show changes that were not stored';
        _refusalLine = (text: text, detail: _detailText(error));
        _logProblem(text);
      }
      _showLines();
      return true;
    }
    _commandFailed(
      '$label could not be put back on the projector. $hint',
      detail: _detailText(error),
    );
    if (logFailure) {
      _logProblem('$label could not be put back on the projector: $error');
    }
    return false;
  }

  /// The edits of [label] are dropped and nothing can be sent. A preview from
  /// before the refusal may still be on the projector: the footer and the log
  /// say so.
  void _leftWithoutPreview(String label) {
    if (!ref.mounted) return;
    if (_previewShown) {
      _previewShown = false;
      final text =
          '$label may still show changes that were not stored, the projector '
          'no longer takes the live preview';
      _refusalLine = (text: text, detail: _refusalLine?.detail);
      _logProblem(text);
    }
    _showLines();
  }

  /// A command that failed: said until the next one that works.
  void _commandFailed(String text, {String? detail}) {
    _commandLine = (text: text, detail: detail);
    _showLines();
  }

  void _commandWorked() {
    _commandLine = null;
    _showLines();
  }

  /// Puts the line that counts in [WarpSessionState.previewError].
  void _showLines() {
    if (!ref.mounted) return;
    // Where the last write left the working table out, the footer says that.
    final refusal = state.workingTableGap == null ? _refusalLine : null;
    final line = _commandLine ?? _foldLine ?? refusal;
    if (state.previewError == line?.text &&
        state.previewErrorDetail == line?.detail) {
      return;
    }
    state = state.copyWith(
      previewError: line?.text,
      previewErrorDetail: line?.detail,
    );
  }

  // -------------------------------------------------------------- overlay

  /// Shows or hides the cursor on the control point at ([x], [y]).
  Future<void> showCursor({
    required bool on,
    required int x,
    required int y,
    int kind = 0,
  }) => _overlay(_cursorCommand, (link) async {
    // Marked before the send: a command that failed half way may have shown
    // it. It is cleared when an off went out.
    if (on) _cursorOn = true;
    await sendWarpCursor(link, on: on, x: x, y: y, kind: kind);
    if (!on) _cursorOn = false;
  });

  /// Shows or hides the grid through the control points.
  Future<void> showGridOverlay({
    required bool on,
    required int columns,
    required int rows,
    required int rgb,
  }) => _overlay(_gridCommand, (link) async {
    if (on) {
      _overlayOn = true;
      _overlayArgs = (columns: columns, rows: rows, rgb: rgb);
    }
    await sendWarpGridOverlay(
      link,
      on: on,
      columns: columns,
      rows: rows,
      rgb: rgb,
    );
    if (!on) _overlayOn = false;
  });

  /// Highlights the control points whose mark is 1. Best effort: a projector
  /// that rejects the frame loses the marks for the rest of the session (see
  /// [_marksUnsupported]), the cursor goes on.
  Future<void> markPoints(List<int> marks) => _overlay(_marksCommand, (
    link,
  ) async {
    if (_marksUnsupported) return;
    _trackMarks(marks);
    _noteMarksStatus(
      await _primedMarks(link, marks, await sendWarpPointMarks(link, marks)),
      marks,
    );
  });

  /// The cursor on the point at ([x], [y]) and the marks of the selection.
  Future<void> sendSelection({
    required int x,
    required int y,
    required List<int> marks,
  }) => _overlay(_selectionCommand, (link) async {
    _cursorOn = true;
    if (_marksUnsupported) {
      await sendWarpCursor(link, on: true, x: x, y: y);
      return;
    }
    _trackMarks(marks);
    _noteMarksStatus(
      await _primedMarks(
        link,
        marks,
        await sendWarpSelection(link, x: x, y: y, marks: marks),
      ),
      marks,
    );
  });

  /// A PT-RQ25KE rejects marks (status 0x1) until it has had a DISPLAY GRID
  /// frame since it was powered on; an "off" one is enough (measured
  /// 2026-12-03). On every rejection the grid frame goes out as it stands, so
  /// nothing changes on the picture, and the marks are sent once more. No
  /// "primed" flag: a projector power-cycled mid-session forgets the grid
  /// frame again and needs this again. A rejection of the resend is final
  /// (see [_noteMarksStatus]). Returns the status that counts.
  Future<int> _primedMarks(WarpLink link, List<int> marks, int status) async {
    if (status == 0) return status;
    final grid = _overlayArgs;
    try {
      await sendWarpGridOverlay(
        link,
        on: _overlayOn,
        columns: grid.columns,
        rows: grid.rows,
        rgb: grid.rgb,
      );
    } on WarpProtocolException {
      // The marks are cosmetic: a projector that refuses the priming frame
      // is treated like one that rejects the marks, not as an error the
      // operator sees (nor one that fails the switch off).
      return status;
    }
    return sendWarpPointMarks(link, marks);
  }

  /// Marked before the send, like the cursor: a frame that failed half way
  /// may have shown them. Only an all-zero frame that went out clears it.
  void _trackMarks(List<int> marks) {
    _marksCount = marks.length;
    if (marks.any((m) => m != 0)) _marksOn = true;
  }

  /// The marks are cosmetic, so a non-zero status of the ack is not an error
  /// the operator sees (a projector that still rejects them after
  /// [_primedMarks] does not show them). The first one is noted in the app
  /// log and no more marks frames are sent. A frame rejected from the start
  /// showed nothing, so nothing is left to take off. One rejected after an
  /// earlier one was accepted leaves those marks on the picture: they stay
  /// tracked, and the all-zero frame is still sent once when the mode or the
  /// dialog is left. Its own rejection ends the tracking, as its acceptance
  /// does.
  void _noteMarksStatus(int status, List<int> marks) {
    final clearing = !marks.any((m) => m != 0);
    if (status != 0) {
      if (!_marksUnsupported) {
        AppLog.info(
          'Free Grid point marks rejected by ${_nodeOrNull?.ipAddress}, '
          'status 0x${status.toRadixString(16)}: no more marks are sent this '
          'session',
        );
      }
      _marksUnsupported = true;
      _marksOn = !clearing && _marksTaken;
      if (clearing) _marksTaken = false;
      return;
    }
    if (clearing) {
      _marksOn = false;
      _marksTaken = false;
    } else {
      _marksTaken = true;
    }
  }

  /// One overlay command at a time and in call order, each under the claim.
  /// Dropped while a read or a write runs. A projector that stays busy for a
  /// second is an error, as for the preview. [command] says what it shows and
  /// what a failure of it tells the operator.
  Future<void> _overlay(
    _OverlayCommand command,
    Future<void> Function(WarpLink link) send,
  ) {
    if (!_liveAllowed) return Future<void>.value();
    return _enqueueOverlay(() => _overlayOnce(command, send));
  }

  /// Puts [job] after the overlay commands before it. A job never throws
  /// (they all catch), and the tail survives one that did anyway: a failed
  /// command must not stop every later one.
  Future<void> _enqueueOverlay(Future<void> Function() job) {
    final run = _overlayTail.then((_) => job()).catchError((Object _) {});
    _overlayTail = run;
    return run;
  }

  Future<void> _overlayOnce(
    _OverlayCommand command,
    Future<void> Function(WarpLink link) send,
  ) async {
    if (!ref.mounted || !_liveAllowed) return;
    final link = _linkFor(_node);
    if (!await _claim(_overlayClaimTimeout)) {
      _commandFailed(_busyMessage);
      return;
    }
    String? error;
    try {
      await send(link);
    } on WarpProtocolException catch (e) {
      error = e.message;
    } on WarpTransportException catch (e) {
      error = e.message;
    } catch (e) {
      // A worker that died, anything else: the command failed, the queue
      // goes on.
      error = '$e';
    } finally {
      _release();
    }
    if (error == null) {
      _commandWorked();
      return;
    }
    // The footer gets a sentence, the protocol reason is its tooltip and the
    // event log row.
    _commandFailed(command.message, detail: _detailText(error));
    _logProblem('Free Grid could not show ${command.what}: $error');
  }

  /// Takes the grid overlay and the cursor off the projector, whatever the
  /// session is doing: a projector left showing them over another correction
  /// is worse than a command that waits. Unlike the other overlay commands
  /// this is sent while a read or a write runs (after it), while no memory is
  /// loaded (a read that failed), and it waits up to 5 s for the projector
  /// instead of 1 s. When it still cannot be sent an event log row says the
  /// overlay may still be on. True when everything asked for went out.
  Future<bool> switchOffOverlay({
    required bool overlay,
    required bool cursor,
    required int columns,
    required int rows,
    required int rgb,
    bool marks = false,
  }) async {
    if (!overlay && !cursor && !marks) return true;
    var ok = false;
    await _enqueueOverlay(() async {
      if (!ref.mounted) return;
      final link = _linkFor(_node);
      String? reason;
      if (!await _claim(_switchOffClaimTimeout)) {
        reason = _busyMessage;
      } else {
        try {
          if (cursor) {
            await sendWarpCursor(link, on: false, x: 0, y: 0);
            _cursorOn = false;
          }
          if (overlay) {
            await sendWarpGridOverlay(
              link,
              on: false,
              columns: columns,
              rows: rows,
              rgb: rgb,
            );
            _overlayOn = false;
          }
          // After a rejection nothing is sent, unless accepted marks are
          // still on the picture.
          if (marks && _marksCount > 0 && (!_marksUnsupported || _marksOn)) {
            final zeros = List<int>.filled(_marksCount, 0);
            _noteMarksStatus(
              await _primedMarks(
                link,
                zeros,
                await sendWarpPointMarks(link, zeros),
              ),
              zeros,
            );
          }
          if (marks) _marksOn = false;
          ok = true;
        } on WarpProtocolException catch (e) {
          reason = e.message;
        } on WarpTransportException catch (e) {
          reason = e.message;
        } catch (e) {
          reason = '$e';
        } finally {
          _release();
        }
      }
      if (ok) {
        _commandWorked();
        return;
      }
      if (!ref.mounted) return;
      // Still marked as shown (see [_overlayOn]): the editor puts its switch
      // back on and the footer says so, and the next off is tried when the
      // mode or the window goes.
      _commandFailed(
        overlay
            ? 'The grid overlay could not be turned off. Try again.'
            : cursor
            ? 'The cursor could not be turned off. Try again.'
            : 'The point marks could not be taken off. Try again.',
        detail: reason == null ? null : _detailText(reason),
      );
      _logProblem(
        '${overlay
            ? 'Grid overlay'
            : cursor
            ? 'Cursor'
            : 'Point marks'} may still be on: $reason',
      );
    });
    return ok;
  }

  /// Whether this session left the grid overlay, the cursor or the marks of
  /// a selection on the projector, as far as it knows.
  bool overlayMayBeOn() => _overlayOn || _cursorOn || _marksOn;

  /// Takes off what this session put on the projector and could not take off
  /// yet: the editor leaving the mode or the dialog, and the window close.
  /// True when nothing is left.
  Future<bool> switchOffTracked() => switchOffOverlay(
    overlay: _overlayOn,
    cursor: _cursorOn,
    columns: _overlayArgs.columns,
    rows: _overlayArgs.rows,
    rgb: _overlayArgs.rgb,
    marks: _marksOn,
  );
}

/// The backup of a memory could not be saved, so nothing was sent.
class _BackupFailedException implements Exception {
  const _BackupFailedException(this.cause);

  final Object cause;
}
