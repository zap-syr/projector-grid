import 'free_grid_editing.dart';
import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';

/// A drag of control points or of one handle that is running.
class FreeGridDrag {
  const FreeGridDrag({
    required this.start,
    required this.anchor,
    this.handle,
    this.dx = 0,
    this.dy = 0,
  });

  /// The grid as it was when the drag began: every move is made from it, and
  /// Esc puts it back.
  final WarpCurveGrid start;

  /// The point that was pressed: the offset chip sits by it. For a handle
  /// drag it is the handle's own point.
  final int anchor;

  /// The handle that is dragged; null while points are.
  final FreeGridHandle? handle;

  /// The offset that was applied to the selection so far (after the hard stop
  /// at the movable range), in panel px. For a handle drag it is how far the
  /// pointer has taken the handle.
  final double dx;
  final double dy;

  FreeGridDrag moved(double dx, double dy) => FreeGridDrag(
    start: start,
    anchor: anchor,
    handle: handle,
    dx: dx,
    dy: dy,
  );
}

/// What the Free grid editor holds while a memory is open: the curve grid as
/// last read or stored ([curveBase]), the one being edited ([curveCurrent]),
/// the selection and the undo history. Immutable.
class FreeGridEditState {
  const FreeGridEditState({
    this.curveBase,
    this.curveCurrent,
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

  /// The memory's curve grid as last read or stored; null while no memory
  /// can be edited (loading, failed, read-only).
  final WarpCurveGrid? curveBase;

  /// The curve grid on screen: [curveBase] plus the edits.
  final WarpCurveGrid? curveCurrent;
  final FreeGridSelection selection;
  final FreeGridHistory history;

  /// Set while a drag of points or of a handle runs.
  final FreeGridDrag? drag;

  /// How many points the running rubber band holds; null when none runs.
  final int? rubberCount;

  /// The control points as last read or stored.
  WarpControlGrid? get base => curveBase?.grid;

  /// The control points on screen.
  WarpControlGrid? get current => curveCurrent?.grid;

  /// The curved edges on screen.
  WarpCurves? get curves => curveCurrent?.curves;

  bool get hasGrid => curveCurrent != null;

  /// The edits are not in the memory yet.
  bool get unstored => freeGridUnstored(curveCurrent, curveBase);

  bool get dragging => drag != null;
  bool get canUndo => !dragging && history.canUndo;
  bool get canRedo => !dragging && history.canRedo;

  FreeGridEditState copyWith({
    WarpCurveGrid? curveBase,
    WarpCurveGrid? curveCurrent,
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
    curveBase: curveBase ?? this.curveBase,
    curveCurrent: curveCurrent ?? this.curveCurrent,
    selection: selection ?? this.selection,
    history: history ?? this.history,
    drag: identical(drag, _keep) ? this.drag : drag as FreeGridDrag?,
    rubberCount: identical(rubberCount, _keep)
        ? this.rubberCount
        : rubberCount as int?,
  );
}

const Object _keep = Object();
