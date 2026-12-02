import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/free_grid_edit_state.dart';
import '../../domain/free_grid_editing.dart';
import '../../domain/free_grid_size.dart';
import '../../domain/geometry_modes.dart';
import '../../domain/log_event.dart';
import '../../domain/warp_control_grid.dart';
import '../../domain/warp_curve_grid.dart';
import '../../domain/warp_session_state.dart';
import '../widgets/dialog_title_bar.dart' show projectorLabel;
import 'app_settings_provider.dart';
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
  // The session grid and curves the state was last taken from: a new grid
  // means the memory was read again (or reset), which starts the edits over.
  WarpControlGrid? _seenSessionGrid;
  WarpCurves? _seenSessionCurves;

  @override
  FreeGridEditState build(String nodeId) {
    final guard = ref.read(warpWindowCloseGuardProvider);
    guard.register(this);
    ref.onDispose(() => guard.unregister(this));
    ref.listen(warpEditSessionProvider(nodeId), _onSession);
    final session = ref.read(warpEditSessionProvider(nodeId));
    _seenSessionGrid = _editableGrid(session);
    _seenSessionCurves = session.curves;
    final grid = _curveGridOf(session);
    // The live preview switch is the operator's, remembered from last time.
    return FreeGridEditState(
      curveBase: grid,
      curveCurrent: grid,
      livePreview: ref.read(appSettingsProvider).freeGridLivePreview,
    );
  }

  WarpEditSession get _session =>
      ref.read(warpEditSessionProvider(nodeId).notifier);

  WarpSessionState get _sessionState =>
      ref.read(warpEditSessionProvider(nodeId));

  WarpControlGrid? _editableGrid(WarpSessionState s) =>
      s.readOnly ? null : s.controlGrid;

  /// The memory as a curve grid: its control points with the curved edges
  /// the session holds for it, none when there are none.
  WarpCurveGrid? _curveGridOf(WarpSessionState s) {
    final grid = _editableGrid(s);
    if (grid == null) return null;
    return WarpCurveGrid(
      grid: grid,
      curves: s.curves ?? WarpCurves.straight(grid.columns, grid.rows),
    );
  }

  void _onSession(WarpSessionState? previous, WarpSessionState next) {
    final grid = _editableGrid(next);
    if (identical(grid, _seenSessionGrid) &&
        identical(next.curves, _seenSessionCurves)) {
      return;
    }
    _seenSessionGrid = grid;
    _seenSessionCurves = next.curves;
    // The live preview switch is the operator's: it outlives a read.
    final live = state.livePreview;
    final putting = state.puttingBack;
    final curveGrid = _curveGridOf(next);
    if (curveGrid == null) {
      state = FreeGridEditState(livePreview: live, puttingBack: putting);
    } else if (identical(grid, state.current) &&
        (identical(next.curves, state.curves) ||
            (next.curves == null && state.curves?.curvedCount == 0))) {
      // The edits were stored: they are the memory now. The history stays.
      state = state.copyWith(curveBase: state.curveCurrent);
    } else {
      state = FreeGridEditState(
        curveBase: curveGrid,
        curveCurrent: curveGrid,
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

  /// "Live preview while dragging" on or off; remembered for the next time.
  void setLivePreview(bool on) {
    if (state.livePreview != on) state = state.copyWith(livePreview: on);
    ref.read(appSettingsProvider.notifier).setFreeGridLivePreview(on);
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
  void _commit(WarpCurveGrid next, {FreeGridSelection? selection}) {
    final current = state.curveCurrent!;
    if (freeGridCurveGridsEqual(current, next)) return;
    state = state.copyWith(
      curveCurrent: next,
      history: state.history.push(current),
      selection: selection,
    );
  }

  /// An edit of the selection can run: a grid is shown, nothing reads or
  /// writes, no drag runs and something is selected.
  bool get _canEditSelection =>
      state.curveCurrent != null &&
      _canEdit &&
      !state.dragging &&
      state.selection.isNotEmpty;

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

  /// Ctrl+A (Cmd+A): every point is selected, in one selection change.
  void selectAll() {
    final grid = state.current;
    if (grid == null || !_canEdit || state.dragging) return;
    final next = freeGridSelectAll(grid.columns * grid.rows);
    if (next != state.selection) state = state.copyWith(selection: next);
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
    final grid = state.curveCurrent;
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

  /// A drag starts on [handle] of a curved edge of the selection: the
  /// selection stays as it is.
  void beginHandleDrag(FreeGridHandle handle) {
    final grid = state.curveCurrent;
    if (grid == null || !_canEdit || state.dragging) return;
    final visible = freeGridVisibleHandles(grid, state.selection.points);
    if (!visible.contains(handle)) return;
    state = state.copyWith(
      drag: FreeGridDrag(
        start: grid,
        anchor: freeGridHandlePoint(grid.grid, handle),
        handle: handle,
      ),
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
    final handle = drag.handle;
    if (handle != null) {
      // The handle goes where the pointer took it; the table nodes that end
      // outside the movable range are caught before a preview or a Store.
      final from = freeGridHandlePosition(drag.start, handle);
      state = state.copyWith(
        curveCurrent: freeGridSetHandle(
          drag.start,
          handle,
          from.dx + dx,
          from.dy + dy,
        ),
        drag: drag.moved(dx, dy),
      );
      return;
    }
    final range = _range;
    final moved = moveCurveGridSelection(
      drag.start,
      state.selection.points,
      dx,
      dy,
      rangeX: range.x,
      rangeY: range.y,
    );
    state = state.copyWith(
      curveCurrent: moved.grid,
      drag: drag.moved(moved.dx, moved.dy),
    );
  }

  /// The drag ends where it is: one history step when the points or the
  /// handle moved. Also while the session is busy, so what was moved before
  /// is kept.
  void endDrag() {
    final drag = state.drag;
    if (drag == null) return;
    final current = state.curveCurrent!;
    state = state.copyWith(
      drag: null,
      history: freeGridCurveGridsEqual(drag.start, current)
          ? state.history
          : state.history.push(drag.start),
    );
  }

  /// Esc during a drag: the points or the handle go back, no history step.
  void cancelDrag() {
    final drag = state.drag;
    if (drag == null) return;
    state = state.copyWith(curveCurrent: drag.start, drag: null);
  }

  // ---------------------------------------------------------------- edits

  /// Arrow keys: the selection moves by ([dx], [dy]) px, one step.
  void nudge(int dx, int dy) {
    if (!_canEditSelection) return;
    final range = _range;
    _commit(
      moveCurveGridSelection(
        state.curveCurrent!,
        state.selection.points,
        dx.toDouble(),
        dy.toDouble(),
        rangeX: range.x,
        rangeY: range.y,
      ).grid,
    );
  }

  /// Reset positions: the selected points go back to their nominal place,
  /// and the curved edges around them get the default handles again.
  void resetSelected() {
    if (!_canEditSelection) return;
    _commit(
      resetCurveGridPositions(state.curveCurrent!, state.selection.points),
    );
  }

  /// Bezier on selection: off or mixed turns every edge with a selected end
  /// to Bezier (the default handles leave the image as it is); on turns them
  /// all to straight.
  void toggleBezier() {
    if (!_canEditSelection) return;
    final grid = state.curveCurrent!;
    final on =
        bezierSelectionState(grid, state.selection.points) !=
        WarpBezierState.on;
    _commit(setBezierOnSelection(grid, state.selection.points, on: on));
  }

  /// Mirror the selection's offsets (and the handles with them) to the
  /// partners across the grid's middle. The partners join the selection (the
  /// source points stay in it), so the next nudge moves both sides; still one
  /// history step.
  void mirror({required bool horizontal}) {
    if (!_canEditSelection) return;
    final grid = state.curveCurrent!;
    final selection = freeGridWithMirrorPartners(
      state.selection,
      columns: grid.grid.columns,
      rows: grid.grid.rows,
      horizontal: horizontal,
    );
    _commit(
      mirrorCurveGridOffsets(
        grid,
        state.selection.points,
        horizontal: horizontal,
        last: state.selection.last,
      ),
      selection: selection,
    );
    // A mirror that changes nothing (the partners already match) adds no
    // history step, but the partners still join the selection.
    if (state.selection != selection) {
      state = state.copyWith(selection: selection);
    }
  }

  /// A value typed in a Selected points field, given to every selected point.
  void applyField(FreeGridField field, int value) {
    if (!_canEditSelection) return;
    final grid = state.curveCurrent!;
    final range = _range;
    _commit(
      WarpCurveGrid(
        grid: freeGridApplyField(
          grid.grid,
          state.selection.points,
          field,
          value,
          rangeX: range.x,
          rangeY: range.y,
        ),
        curves: grid.curves,
      ),
    );
  }

  /// The grid becomes [columns] x [rows] points (held to 2..33 and 2..21):
  /// the shape is resampled and every edge is straight. One history step; the
  /// selection goes, its points no longer exist. Nothing happens when the
  /// size does not change.
  void resize({required int columns, required int rows}) {
    final grid = state.curveCurrent;
    if (grid == null || !_canEdit || state.dragging) return;
    final caps = _sessionState.caps;
    if (caps == null) return;
    final next = resizeFreeGrid(
      grid,
      caps.geometry,
      columns: columns,
      rows: rows,
    );
    if (identical(next, grid)) return;
    _commit(next, selection: FreeGridSelection.empty);
  }

  /// 2x: twice the cells, each axis up to its limit.
  void doubleSize() {
    final grid = state.current;
    if (grid == null) return;
    final size = doubledFreeGridSize(grid.columns, grid.rows);
    resize(columns: size.columns, rows: size.rows);
  }

  /// 1/2: half the cells, rounded up, never below one cell.
  void halveSize() {
    final grid = state.current;
    if (grid == null) return;
    final size = halvedFreeGridSize(grid.columns, grid.rows);
    resize(columns: size.columns, rows: size.rows);
  }

  void undo() {
    final grid = state.curveCurrent;
    if (grid == null || !_canEdit || state.dragging) return;
    final step = state.history.undo(grid);
    if (step == null) return;
    _takeStep(step.grid, step.history);
  }

  void redo() {
    final grid = state.curveCurrent;
    if (grid == null || !_canEdit || state.dragging) return;
    final step = state.history.redo(grid);
    if (step == null) return;
    _takeStep(step.grid, step.history);
  }

  /// An undo or redo: the grid may have another size (a resize), so the
  /// selection keeps only the points that exist on it.
  void _takeStep(WarpCurveGrid grid, FreeGridHistory history) {
    state = state.copyWith(
      curveCurrent: grid,
      history: history,
      selection: state.selection.within(grid.grid.columns * grid.grid.rows),
    );
  }

  /// Discard changes: back to the grid as last read or stored, one history
  /// step (Undo brings the edits back). Sends nothing: the caller puts the
  /// stored table back on the projector.
  void discardChanges() {
    final grid = state.curveCurrent;
    final base = state.curveBase;
    if (grid == null || base == null || !_canEdit || state.dragging) return;
    if (!state.unstored) return;
    state = state.copyWith(
      curveCurrent: base,
      history: state.history.push(grid),
      selection: state.selection.within(base.grid.columns * base.grid.rows),
    );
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
