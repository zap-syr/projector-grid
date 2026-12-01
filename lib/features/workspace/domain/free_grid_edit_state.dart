import 'free_grid_editing.dart';
import 'warp_control_grid.dart';

/// A drag of control points that is running.
class FreeGridDrag {
  const FreeGridDrag({
    required this.start,
    required this.anchor,
    this.dx = 0,
    this.dy = 0,
  });

  /// The grid as it was when the drag began: every move is made from it, and
  /// Esc puts it back.
  final WarpControlGrid start;

  /// The point that was pressed: the offset chip sits by it.
  final int anchor;

  /// The offset that was applied to the selection so far (after the hard stop
  /// at the movable range), in panel px.
  final double dx;
  final double dy;

  FreeGridDrag moved(double dx, double dy) =>
      FreeGridDrag(start: start, anchor: anchor, dx: dx, dy: dy);
}

/// What the Free grid editor holds while a memory is open: the control grid as
/// last read or stored ([base]), the one being edited ([current]), the
/// selection and the undo history. Immutable.
class FreeGridEditState {
  const FreeGridEditState({
    this.base,
    this.current,
    this.selection = FreeGridSelection.empty,
    this.history = FreeGridHistory.empty,
    this.drag,
    this.rubberCount,
    this.livePreview = true,
    this.reveal,
    this.puttingBack = false,
  });

  /// The memory as last stored is being put back on the projector, because
  /// edits are about to be discarded: nothing can be edited, stored or left
  /// until it is done.
  final bool puttingBack;

  /// A request to bring a point into view (the folded-cells link): the canvas
  /// pans, keeping its zoom, when this changes. [seq] makes a second request
  /// for the same point a new one.
  final ({int point, int seq})? reveal;

  /// "Live preview while dragging": edits are shown on the projector as they
  /// are made. It is here, not in the editor, because the footer's message
  /// depends on it too.
  final bool livePreview;

  /// The memory's control grid as last read or stored; null while no memory
  /// can be edited (loading, failed, read-only).
  final WarpControlGrid? base;

  /// The grid on screen: [base] plus the edits.
  final WarpControlGrid? current;
  final FreeGridSelection selection;
  final FreeGridHistory history;

  /// Set while a drag of points runs.
  final FreeGridDrag? drag;

  /// How many points the running rubber band holds; null when none runs.
  final int? rubberCount;

  bool get hasGrid => current != null;

  /// The edits are not in the memory yet.
  bool get unstored => freeGridUnstored(current, base);

  bool get dragging => drag != null;
  bool get canUndo => !dragging && history.canUndo;
  bool get canRedo => !dragging && history.canRedo;

  FreeGridEditState copyWith({
    WarpControlGrid? base,
    WarpControlGrid? current,
    FreeGridSelection? selection,
    FreeGridHistory? history,
    Object? drag = _keep,
    Object? rubberCount = _keep,
    bool? livePreview,
    ({int point, int seq})? reveal,
    bool? puttingBack,
  }) => FreeGridEditState(
    puttingBack: puttingBack ?? this.puttingBack,
    reveal: reveal ?? this.reveal,
    livePreview: livePreview ?? this.livePreview,
    base: base ?? this.base,
    current: current ?? this.current,
    selection: selection ?? this.selection,
    history: history ?? this.history,
    drag: identical(drag, _keep) ? this.drag : drag as FreeGridDrag?,
    rubberCount: identical(rubberCount, _keep)
        ? this.rubberCount
        : rubberCount as int?,
  );
}

const Object _keep = Object();
