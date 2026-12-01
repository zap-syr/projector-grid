import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/free_grid_edit_state.dart';
import '../../domain/free_grid_editing.dart';
import '../../domain/geometry_modes.dart';
import '../../domain/log_event.dart';
import '../../domain/warp_control_grid.dart';
import '../../domain/warp_session_state.dart';
import '../widgets/dialog_title_bar.dart' show projectorLabel;
import 'event_log_provider.dart';
import 'warp_edit_session_provider.dart';
import 'warp_window_close_guard_provider.dart';
import 'workspace_provider.dart';

part 'free_grid_edit_provider.g.dart';

/// The Free grid editor's state for one projector: the control grid being
/// edited, the selection, the drag that runs and the undo history. Not
/// `keepAlive`: it lives while the editor is open, and starts from what the
/// session read (or stored) the next time. The projector is the session's
/// ([warpEditSessionProvider]); this only holds what is on screen, and sends
/// nothing itself except the discard of unstored edits when the app window
/// closes.
///
/// Every edit is refused while the session reads or writes. One drag, arrow
/// press, typed value, Reset positions or Discard changes is one history step;
/// the selection is not part of the history.
@riverpod
class FreeGridEdit extends _$FreeGridEdit implements WarpCloseParticipant {
  // The session grid the state was last taken from: a new one means the
  // memory was read again (or reset), which starts the edits over.
  WarpControlGrid? _seenSessionGrid;

  @override
  FreeGridEditState build(String nodeId) {
    final guard = ref.read(warpWindowCloseGuardProvider);
    guard.register(this);
    ref.onDispose(() => guard.unregister(this));
    ref.listen(warpEditSessionProvider(nodeId), _onSession);
    final grid = _editableGrid(ref.read(warpEditSessionProvider(nodeId)));
    _seenSessionGrid = grid;
    return FreeGridEditState(base: grid, current: grid);
  }

  WarpEditSession get _session =>
      ref.read(warpEditSessionProvider(nodeId).notifier);

  WarpSessionState get _sessionState =>
      ref.read(warpEditSessionProvider(nodeId));

  WarpControlGrid? _editableGrid(WarpSessionState s) =>
      s.readOnly ? null : s.controlGrid;

  void _onSession(WarpSessionState? previous, WarpSessionState next) {
    final grid = _editableGrid(next);
    if (identical(grid, _seenSessionGrid)) return;
    _seenSessionGrid = grid;
    // The live preview switch is the operator's: it outlives a read.
    final live = state.livePreview;
    final putting = state.puttingBack;
    if (grid == null) {
      state = FreeGridEditState(livePreview: live, puttingBack: putting);
    } else if (identical(grid, state.current)) {
      // The edits were stored: they are the memory now. The history stays.
      state = state.copyWith(base: grid);
    } else {
      state = FreeGridEditState(
        base: grid,
        current: grid,
        livePreview: live,
        puttingBack: putting,
      );
    }
  }

  /// The stored table is being put back on the projector (or that is over).
  void setPuttingBack(bool on) {
    if (!ref.mounted || state.puttingBack == on) return;
    state = state.copyWith(puttingBack: on);
  }

  /// "Live preview while dragging" on or off.
  void setLivePreview(bool on) {
    if (state.livePreview != on) state = state.copyWith(livePreview: on);
  }

  /// Whether the grid can be edited now: a memory is shown and no read or
  /// write runs.
  bool get _canEdit =>
      state.current != null && !_sessionState.busy && !state.puttingBack;

  ({int x, int y}) get _range {
    final caps = _sessionState.caps!;
    return (x: caps.movableRangeX, y: caps.movableRangeY);
  }

  /// One history step to [next]; nothing when it changes nothing.
  void _commit(WarpControlGrid next) {
    final current = state.current!;
    if (freeGridsEqual(current, next)) return;
    state = state.copyWith(current: next, history: state.history.push(current));
  }

  // ------------------------------------------------------------ selection

  /// A click on [point]: it becomes the selection, or with [add] joins it.
  void clickPoint(int point, {required bool add}) {
    if (!_canEdit || state.dragging) return;
    final next = freeGridClickPoint(state.selection, point, add: add);
    if (next != state.selection) state = state.copyWith(selection: next);
  }

  /// A click on empty space, Esc: nothing is selected.
  void clearSelection() {
    if (state.selection.isEmpty) return;
    state = state.copyWith(selection: FreeGridSelection.empty);
  }

  /// The end of a rubber band that held [hit].
  void selectArea(Set<int> hit, {required bool add}) {
    if (!_canEdit) return;
    final next = freeGridSelectArea(state.selection, hit, add: add);
    state = state.copyWith(selection: next, rubberCount: null);
  }

  /// The rubber band that runs holds [count] points; null when it ended.
  void setRubberCount(int? count) {
    if (state.rubberCount == count) return;
    state = state.copyWith(rubberCount: count);
  }

  /// Tab: the selection becomes the next (or with [reverse] the previous)
  /// point. Returns it, or null when nothing is selected.
  int? tab({required bool reverse}) {
    final grid = state.current;
    if (grid == null || !_canEdit || state.dragging) return null;
    final target = freeGridTabTarget(grid, state.selection, reverse: reverse);
    if (target == null) return null;
    selectPoint(target);
    return target;
  }

  /// [point] alone is selected (and last clicked).
  void selectPoint(int point) {
    if (!_canEdit || state.dragging) return;
    state = state.copyWith(
      selection: FreeGridSelection(points: {point}, last: point),
    );
  }

  /// "Show the point": [point] alone is selected and the canvas brings it
  /// into view.
  void showPoint(int point) {
    if (!_canEdit || state.dragging) return;
    state = state.copyWith(
      selection: FreeGridSelection(points: {point}, last: point),
      reveal: (point: point, seq: (state.reveal?.seq ?? 0) + 1),
    );
  }

  // ----------------------------------------------------------------- drag

  /// A drag starts on [point]: a point that is not selected becomes the
  /// selection (with [add], joins it) and a selected one keeps it, and the
  /// pressed point is the last clicked either way.
  void beginDrag(int point, {required bool add}) {
    final grid = state.current;
    if (grid == null || !_canEdit || state.dragging) return;
    final sel = state.selection;
    final selection = sel.contains(point)
        ? FreeGridSelection(points: sel.points, last: point)
        : freeGridClickPoint(sel, point, add: add);
    state = state.copyWith(
      selection: selection,
      drag: FreeGridDrag(start: grid, anchor: point),
    );
  }

  /// The pointer is ([dx], [dy]) panel px from where the drag began: the
  /// whole selection moves by one delta, which stops at the movable range
  /// (clamped by the selection's first point).
  ///
  /// Ignored while the session reads or writes, like every edit: what the
  /// canvas showed when it started is what it stores, and the drag can only
  /// be ended.
  void dragTo(double dx, double dy) {
    final drag = state.drag;
    if (drag == null || !_canEdit) return;
    final range = _range;
    final moved = moveControlSelection(
      drag.start,
      state.selection.points,
      dx,
      dy,
      rangeX: range.x,
      rangeY: range.y,
    );
    state = state.copyWith(
      current: moved.grid,
      drag: drag.moved(moved.dx, moved.dy),
    );
  }

  /// The drag ends where it is: one history step when the points moved.
  /// Also while the session is busy, so what was moved before is kept.
  void endDrag() {
    final drag = state.drag;
    if (drag == null) return;
    final current = state.current!;
    state = state.copyWith(
      drag: null,
      history: freeGridsEqual(drag.start, current)
          ? state.history
          : state.history.push(drag.start),
    );
  }

  /// Esc during a drag: the points go back, no history step.
  void cancelDrag() {
    final drag = state.drag;
    if (drag == null) return;
    state = state.copyWith(current: drag.start, drag: null);
  }

  // ---------------------------------------------------------------- edits

  /// Arrow keys: the selection moves by ([dx], [dy]) px, one step.
  void nudge(int dx, int dy) {
    final grid = state.current;
    if (grid == null ||
        !_canEdit ||
        state.dragging ||
        state.selection.isEmpty) {
      return;
    }
    final range = _range;
    _commit(
      moveControlSelection(
        grid,
        state.selection.points,
        dx.toDouble(),
        dy.toDouble(),
        rangeX: range.x,
        rangeY: range.y,
      ).grid,
    );
  }

  /// Reset positions: the selected points go back to their nominal place.
  void resetSelected() {
    final grid = state.current;
    if (grid == null ||
        !_canEdit ||
        state.dragging ||
        state.selection.isEmpty) {
      return;
    }
    _commit(resetControlPositions(grid, state.selection.points));
  }

  /// A value typed in a Selected points field, given to every selected point.
  void applyField(FreeGridField field, int value) {
    final grid = state.current;
    if (grid == null ||
        !_canEdit ||
        state.dragging ||
        state.selection.isEmpty) {
      return;
    }
    final range = _range;
    _commit(
      freeGridApplyField(
        grid,
        state.selection.points,
        field,
        value,
        rangeX: range.x,
        rangeY: range.y,
      ),
    );
  }

  void undo() {
    final grid = state.current;
    if (grid == null || !_canEdit || state.dragging) return;
    final step = state.history.undo(grid);
    if (step == null) return;
    state = state.copyWith(current: step.grid, history: step.history);
  }

  void redo() {
    final grid = state.current;
    if (grid == null || !_canEdit || state.dragging) return;
    final step = state.history.redo(grid);
    if (step == null) return;
    state = state.copyWith(current: step.grid, history: step.history);
  }

  /// Discard changes: back to the grid as last read or stored, one history
  /// step (Undo brings the edits back). Sends nothing: the caller puts the
  /// stored table back on the projector.
  void discardChanges() {
    final grid = state.current;
    final base = state.base;
    if (grid == null || base == null || !_canEdit || state.dragging) return;
    if (!state.unstored) return;
    state = state.copyWith(current: base, history: state.history.push(grid));
  }

  // --------------------------------------------------------- window close

  /// The app window closing with edits that were never stored: the window
  /// close settle puts the stored table back on the projector (the edits
  /// were only live) and logs that they were discarded. It decides nothing
  /// about the close.
  @override
  bool needsCloseSettle() => state.unstored;

  @override
  Future<void> settleForClose() async {
    final session = _session;
    // A Store that runs may be storing these very edits.
    await session.waitForActiveWrite();
    if (!ref.mounted || !state.unstored) return;
    final label = GeometryMode.forWarpSlot(_sessionState.slot).label;
    final node = ref
        .read(workspaceProvider)
        .where((n) => n.id == nodeId)
        .firstOrNull;
    final who = node == null
        ? nodeId
        : projectorLabel(node.name, node.ipAddress);
    final log = ref.read(eventLogProvider.notifier);
    // The window closes either way: what is said depends on whether the
    // stored table really went back.
    final sent = await session.resendStored(logFailure: false);
    log.log(
      LogEvent(
        severity: sent ? LogSeverity.warning : LogSeverity.error,
        type: LogEventType.command,
        message: sent
            ? '$who: changes to $label were not stored and were discarded'
            : '$who: $label may still show changes that were not stored',
        projectorIp: node?.ipAddress,
        projectorName: node?.name,
        nodeId: nodeId,
      ),
    );
  }
}
