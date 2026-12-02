import 'dart:math' as math;
import 'dart:ui';

import 'free_grid_view.dart';
import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';

// The pure rules of editing the Free grid's control points: which points are
// selected, what a click, a rubber band and Tab do to the selection, what the
// Selected points fields show and apply, and the undo history. The editor's
// state (`free_grid_edit_provider.dart`) and the widgets call these; none of
// them touches state, so each is tested on its own.

/// The selected control points (row-major indexes) and the one clicked last.
///
/// Treat it as immutable: every function returns a new one.
class FreeGridSelection {
  const FreeGridSelection({this.points = const {}, this.last});

  static const FreeGridSelection empty = FreeGridSelection();

  final Set<int> points;

  /// The point clicked (or reached with Tab) last. It is in [points] or null.
  final int? last;

  bool get isEmpty => points.isEmpty;
  bool get isNotEmpty => points.isNotEmpty;
  int get length => points.length;

  bool contains(int index) => points.contains(index);

  /// The point the cursor on the projector follows, and the one Tab steps
  /// from: the last clicked, else (after a rubber band) the first of the
  /// selection. Null with no selection.
  int? get anchor {
    if (points.isEmpty) return null;
    final l = last;
    return l != null && points.contains(l) ? l : points.reduce(math.min);
  }

  /// The same selection with the points that no longer exist on a grid of
  /// [count] points dropped.
  FreeGridSelection within(int count) {
    if (points.every((i) => i < count)) return this;
    final kept = {
      for (final i in points)
        if (i < count) i,
    };
    return FreeGridSelection(
      points: kept,
      last: last != null && kept.contains(last) ? last : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FreeGridSelection &&
      other.last == last &&
      other.points.length == points.length &&
      other.points.containsAll(points);

  @override
  int get hashCode => Object.hash(last, Object.hashAllUnordered(points));
}

/// A click on point [index]: it becomes the whole selection. With [add]
/// (Shift or Ctrl) it only joins the selection; a point that is in it already
/// is left alone, there is no toggling off.
FreeGridSelection freeGridClickPoint(
  FreeGridSelection selection,
  int index, {
  required bool add,
}) {
  if (!add) return FreeGridSelection(points: {index}, last: index);
  if (selection.contains(index)) return selection;
  return FreeGridSelection(points: {...selection.points, index}, last: index);
}

/// The end of a rubber band that caught [hit]: it replaces the selection, or
/// with [add] joins it.
FreeGridSelection freeGridSelectArea(
  FreeGridSelection selection,
  Set<int> hit, {
  required bool add,
}) {
  if (!add) return FreeGridSelection(points: hit);
  if (hit.isEmpty) return selection;
  return FreeGridSelection(
    points: {...selection.points, ...hit},
    last: selection.last,
  );
}

/// Every one of the [count] points, as after a rubber band over the whole
/// grid: none is the last clicked, so the cursor goes to the first.
FreeGridSelection freeGridSelectAll(int count) =>
    FreeGridSelection(points: {for (var i = 0; i < count; i++) i});

/// [selection] after a Mirror: the points it had, plus the partner of each
/// across the grid's middle (the points the mirror wrote), so the next nudge
/// moves both sides. A point on the axis is its own partner and adds nothing.
FreeGridSelection freeGridWithMirrorPartners(
  FreeGridSelection selection, {
  required int columns,
  required int rows,
  required bool horizontal,
}) {
  final points = {...selection.points};
  for (final p in selection.points) {
    final column = p % columns;
    final row = p ~/ columns;
    final partnerColumn = horizontal ? columns - 1 - column : column;
    final partnerRow = horizontal ? row : rows - 1 - row;
    points.add(partnerRow * columns + partnerColumn);
  }
  return FreeGridSelection(points: points, last: selection.last);
}

/// The points of [grid] that lie inside [area] (panel px, edges included).
Set<int> freeGridPointsInRect(WarpControlGrid grid, Rect area) => {
  for (var i = 0; i < grid.columns * grid.rows; i++)
    if (grid.xAt(i) >= area.left &&
        grid.xAt(i) <= area.right &&
        grid.yAt(i) >= area.top &&
        grid.yAt(i) <= area.bottom)
      i,
};

/// Where Tab goes: the point after the selection's anchor in reading order
/// (along the row, then the next row), or with [reverse] the point before it.
/// It wraps from the last point to the first and back. Null with no
/// selection: Tab then leaves the canvas.
int? freeGridTabTarget(
  WarpControlGrid grid,
  FreeGridSelection selection, {
  required bool reverse,
}) {
  final from = selection.anchor;
  if (from == null) return null;
  final count = grid.columns * grid.rows;
  return reverse ? (from - 1 + count) % count : (from + 1) % count;
}

/// The control point under [screen], if one is within [radius] of it (the
/// drawn radius plus a little, so a small dot is not hard to catch); the
/// nearest when several are.
int? freeGridHitPoint(
  WarpControlGrid grid,
  FreeGridView view,
  Offset screen, {
  required double radius,
}) {
  final reach = math.max(radius + 5, 8.0);
  int? best;
  var bestDistance = reach * reach;
  for (var i = 0; i < grid.columns * grid.rows; i++) {
    final p = view.toScreen(Offset(grid.xAt(i), grid.yAt(i)));
    final d = (p - screen).distanceSquared;
    if (d <= bestDistance) {
      best = i;
      bestDistance = d;
    }
  }
  return best;
}

// ------------------------------------------------------------------ fields

/// The four numbers the Selected points group shows.
enum FreeGridField {
  positionX,
  positionY,
  offsetX,
  offsetY;

  bool get isPosition => this == positionX || this == positionY;
  bool get isX => this == positionX || this == offsetX;
}

/// What one field shows: nothing (no selection), one number, or "Mixed".
class FreeGridFieldValue {
  const FreeGridFieldValue._(this.value, this.mixed);

  const FreeGridFieldValue.none() : this._(null, false);
  const FreeGridFieldValue.single(int value) : this._(value, false);
  const FreeGridFieldValue.mixed() : this._(null, true);

  final int? value;
  final bool mixed;

  bool get isNone => value == null && !mixed;

  @override
  bool operator ==(Object other) =>
      other is FreeGridFieldValue &&
      other.value == value &&
      other.mixed == mixed;

  @override
  int get hashCode => Object.hash(value, mixed);

  @override
  String toString() => mixed ? 'Mixed' : '${value ?? ''}';
}

/// The value of [field] over [points], in whole px. The points differ when
/// their rounded values do.
FreeGridFieldValue freeGridFieldValue(
  WarpControlGrid grid,
  Set<int> points,
  FreeGridField field,
) {
  if (points.isEmpty) return const FreeGridFieldValue.none();
  int? first;
  for (final i in points) {
    final offset = grid.offsetAt(i);
    final v = switch (field) {
      FreeGridField.positionX => grid.xAt(i),
      FreeGridField.positionY => grid.yAt(i),
      FreeGridField.offsetX => offset.dx,
      FreeGridField.offsetY => offset.dy,
    }.round();
    if (first == null) {
      first = v;
    } else if (first != v) {
      return const FreeGridFieldValue.mixed();
    }
  }
  return FreeGridFieldValue.single(first!);
}

/// A typed [value] for [field] given to every point of [points]: Position
/// aligns them, Offset gives them the same offset, each held within the
/// movable range.
WarpControlGrid freeGridApplyField(
  WarpControlGrid grid,
  Set<int> points,
  FreeGridField field,
  num value, {
  required num rangeX,
  required num rangeY,
}) {
  final v = value.toDouble();
  return switch (field) {
    FreeGridField.positionX => setControlPosition(
      grid,
      points,
      x: v,
      rangeX: rangeX,
      rangeY: rangeY,
    ),
    FreeGridField.positionY => setControlPosition(
      grid,
      points,
      y: v,
      rangeX: rangeX,
      rangeY: rangeY,
    ),
    FreeGridField.offsetX => setControlOffset(
      grid,
      points,
      dx: v,
      rangeX: rangeX,
      rangeY: rangeY,
    ),
    FreeGridField.offsetY => setControlOffset(
      grid,
      points,
      dy: v,
      rangeX: rangeX,
      rangeY: rangeY,
    ),
  };
}

/// The Selected points header's caption: `none`, `column 9, row 4`, `7 points,
/// column 5`. A compact window moves the count here, so one point reads `1
/// point, column 9, row 4`.
String freeGridSelectionCaption(
  WarpControlGrid grid,
  Set<int> points, {
  required bool compact,
}) {
  if (points.isEmpty) return 'none';
  final columns = {for (final i in points) i % grid.columns};
  final rows = {for (final i in points) i ~/ grid.columns};
  final where = [
    if (columns.length == 1) 'column ${columns.first + 1}',
    if (rows.length == 1) 'row ${rows.first + 1}',
  ];
  if (points.length == 1) {
    return compact ? '1 point, ${where.join(', ')}' : where.join(', ');
  }
  // Points that share a column and a row cannot be two.
  final shared = columns.length == 1
      ? 'column ${columns.first + 1}'
      : rows.length == 1
      ? 'row ${rows.first + 1}'
      : null;
  return shared == null
      ? '${points.length} points'
      : '${points.length} points, $shared';
}

/// `X +96 Y 0`: the offset a drag has applied so far, signed.
String freeGridDragChip(double dx, double dy) {
  String signed(double v) {
    final r = v.round();
    return r > 0 ? '+$r' : '$r';
  }

  return 'X ${signed(dx)} Y ${signed(dy)}';
}

/// The canvas card's hint line while [count] points are being dragged
/// (followed by the Esc key cap and "cancels").
String freeGridMovingNote(int count) => count == 1
    ? 'Moving the point, it stops at the range edge.'
    : 'Moving $count points, they stop at the range edge.';

/// The hint line while a rubber band holds [count] points, up to the key
/// caps; [freeGridRubberNoteTail] follows them.
String freeGridRubberNote(int count) => switch (count) {
  0 => 'Empty area: release to clear,',
  1 => 'Release to select 1 point. Hold',
  _ => 'Release to select $count points. Hold',
};

/// What the rubber band hint says after the key caps.
String freeGridRubberNoteTail(int count) => switch (count) {
  0 => ' keeps the selection.',
  1 => ' to add it.',
  _ => ' to add them.',
};

/// The point to show for the folded-cells warning: the corner of the first
/// folded cell that is furthest from where it belongs. Null with no folded
/// cell.
int? freeGridFoldedCorner(WarpControlGrid grid) {
  final folded = foldedControlCells(grid);
  if (folded.isEmpty) return null;
  final cell = folded.first;
  final i = cell % (grid.columns - 1);
  final j = cell ~/ (grid.columns - 1);
  final corners = [
    grid.index(i, j),
    grid.index(i + 1, j),
    grid.index(i + 1, j + 1),
    grid.index(i, j + 1),
  ];
  var best = corners.first;
  var bestMoved = -1.0;
  for (final c in corners) {
    final o = grid.offsetAt(c);
    final moved = o.dx * o.dx + o.dy * o.dy;
    if (moved > bestMoved) {
      best = c;
      bestMoved = moved;
    }
  }
  return best;
}

// ----------------------------------------------------------------- history

/// Points closer than this (px) are the same point: far below what the table
/// can hold, and what a step forward and back leaves of rounding.
const double freeGridSamePointPx = 0.005;

/// Whether two grids hold the same points.
bool freeGridsEqual(WarpControlGrid a, WarpControlGrid b) {
  if (identical(a, b)) return true;
  if (a.columns != b.columns ||
      a.rows != b.rows ||
      a.panelWidth != b.panelWidth ||
      a.panelHeight != b.panelHeight) {
    return false;
  }
  for (var i = 0; i < a.points.length; i++) {
    if ((a.points[i] - b.points[i]).abs() > freeGridSamePointPx) return false;
  }
  return true;
}

bool _sameEdge(WarpEdgeCurve? a, WarpEdgeCurve? b) {
  if (a == null || b == null) return a == null && b == null;
  return (a.h1x - b.h1x).abs() <= freeGridSamePointPx &&
      (a.h1y - b.h1y).abs() <= freeGridSamePointPx &&
      (a.h2x - b.h2x).abs() <= freeGridSamePointPx &&
      (a.h2y - b.h2y).abs() <= freeGridSamePointPx;
}

/// Whether two curve grids hold the same points and the same curved edges
/// (handles to the same tolerance as points).
bool freeGridCurveGridsEqual(WarpCurveGrid a, WarpCurveGrid b) {
  if (identical(a, b)) return true;
  if (!freeGridsEqual(a.grid, b.grid)) return false;
  bool same(List<List<WarpEdgeCurve?>> x, List<List<WarpEdgeCurve?>> y) {
    if (x.length != y.length) return false;
    for (var j = 0; j < x.length; j++) {
      if (x[j].length != y[j].length) return false;
      for (var i = 0; i < x[j].length; i++) {
        if (!_sameEdge(x[j][i], y[j][i])) return false;
      }
    }
    return true;
  }

  return same(a.curves.hor, b.curves.hor) && same(a.curves.ver, b.curves.ver);
}

/// Whether [current] holds edits that are not in the memory: it differs from
/// [base], the grid as last read or stored, in a point or an edge.
bool freeGridUnstored(WarpCurveGrid? current, WarpCurveGrid? base) {
  if (current == null || base == null) return false;
  return !freeGridCurveGridsEqual(current, base);
}

/// The undo and redo stacks: the curve grids before each step. One step per
/// drag, arrow press, typed value, Reset positions, Bezier toggle, mirror,
/// grid resize and Discard changes. Selection is not part of it.
class FreeGridHistory {
  const FreeGridHistory({this.undoStack = const [], this.redoStack = const []});

  static const FreeGridHistory empty = FreeGridHistory();

  /// The oldest step is dropped beyond this many.
  static const int limit = 100;

  /// Oldest first.
  final List<WarpCurveGrid> undoStack;
  final List<WarpCurveGrid> redoStack;

  bool get canUndo => undoStack.isNotEmpty;
  bool get canRedo => redoStack.isNotEmpty;

  /// A step was taken from [before]: it can be undone, and what could be
  /// redone is gone.
  FreeGridHistory push(WarpCurveGrid before) {
    final stack = [...undoStack, before];
    if (stack.length > limit) stack.removeRange(0, stack.length - limit);
    return FreeGridHistory(undoStack: stack);
  }

  /// Takes the last step back from [current]. Null when there is none.
  ({FreeGridHistory history, WarpCurveGrid grid})? undo(WarpCurveGrid current) {
    if (undoStack.isEmpty) return null;
    return (
      history: FreeGridHistory(
        undoStack: undoStack.sublist(0, undoStack.length - 1),
        redoStack: [...redoStack, current],
      ),
      grid: undoStack.last,
    );
  }

  /// Takes the last undone step again from [current]. Null when there is none.
  ({FreeGridHistory history, WarpCurveGrid grid})? redo(WarpCurveGrid current) {
    if (redoStack.isEmpty) return null;
    return (
      history: FreeGridHistory(
        undoStack: [...undoStack, current],
        redoStack: redoStack.sublist(0, redoStack.length - 1),
      ),
      grid: redoStack.last,
    );
  }
}

// ----------------------------------------------------------------- handles

/// One square handle of a curved edge: the first one belongs to the edge's
/// first point (left or top), the second to its other end.
class FreeGridHandle {
  const FreeGridHandle({
    required this.vertical,
    required this.row,
    required this.column,
    required this.second,
  });

  /// The edge, as [WarpEdgeRef] names it.
  final bool vertical;
  final int row;
  final int column;
  final bool second;

  @override
  bool operator ==(Object other) =>
      other is FreeGridHandle &&
      other.vertical == vertical &&
      other.row == row &&
      other.column == column &&
      other.second == second;

  @override
  int get hashCode => Object.hash(vertical, row, column, second);

  @override
  String toString() =>
      'FreeGridHandle(${vertical ? 'ver' : 'hor'} $row,$column, '
      '${second ? 'second' : 'first'})';
}

/// The handles that are drawn and can be dragged: both ends of every curved
/// edge that has at least one selected end.
List<FreeGridHandle> freeGridVisibleHandles(
  WarpCurveGrid curveGrid,
  Set<int> selection,
) => [
  for (final e in curvedSelectionEdges(curveGrid, selection))
    for (final second in const [false, true])
      FreeGridHandle(
        vertical: e.vertical,
        row: e.row,
        column: e.column,
        second: second,
      ),
];

/// The end point of the edge a handle belongs to: its own point, which the
/// handle is measured from.
int freeGridHandlePoint(WarpControlGrid grid, FreeGridHandle h) {
  if (!h.second) return grid.index(h.column, h.row);
  return h.vertical
      ? grid.index(h.column, h.row + 1)
      : grid.index(h.column + 1, h.row);
}

WarpEdgeCurve _edgeOf(WarpCurveGrid g, FreeGridHandle h) =>
    (h.vertical ? g.curves.ver : g.curves.hor)[h.row][h.column]!;

/// Where the handle sits, in panel px.
Offset freeGridHandlePosition(WarpCurveGrid g, FreeGridHandle h) {
  final p = freeGridHandlePoint(g.grid, h);
  final e = _edgeOf(g, h);
  return Offset(
    g.grid.xAt(p) + (h.second ? e.h2x : e.h1x),
    g.grid.yAt(p) + (h.second ? e.h2y : e.h1y),
  );
}

/// The handle that is under [screen], if one is within reach of it; the
/// nearest when several are. Only the handles of [handles] count.
FreeGridHandle? freeGridHitHandle(
  WarpCurveGrid curveGrid,
  Iterable<FreeGridHandle> handles,
  FreeGridView view,
  Offset screen, {
  double reach = 7,
}) {
  FreeGridHandle? best;
  var bestDistance = reach * reach;
  for (final h in handles) {
    final p = view.toScreen(freeGridHandlePosition(curveGrid, h));
    final d = (p - screen).distanceSquared;
    if (d <= bestDistance) {
      best = h;
      bestDistance = d;
    }
  }
  return best;
}

/// [curveGrid] with [handle] put at ([x], [y]) in panel px; its edge keeps
/// the other handle.
WarpCurveGrid freeGridSetHandle(
  WarpCurveGrid curveGrid,
  FreeGridHandle handle,
  double x,
  double y,
) {
  final grid = curveGrid.grid;
  final p = freeGridHandlePoint(grid, handle);
  final e = _edgeOf(curveGrid, handle);
  final hx = x - grid.xAt(p);
  final hy = y - grid.yAt(p);
  return WarpCurveGrid(
    grid: grid,
    curves: curveGrid.curves.withEdge(
      vertical: handle.vertical,
      row: handle.row,
      column: handle.column,
      curve: handle.second
          ? WarpEdgeCurve(h1x: e.h1x, h1y: e.h1y, h2x: hx, h2y: hy)
          : WarpEdgeCurve(h1x: hx, h1y: hy, h2x: e.h2x, h2y: e.h2y),
    ),
  );
}

/// How far [handle] is from where the default handle of its edge would be:
/// what the drag chip shows.
({double dx, double dy}) freeGridHandleOffset(
  WarpCurveGrid curveGrid,
  FreeGridHandle handle,
) {
  final e = _edgeOf(curveGrid, handle);
  final d = defaultEdgeCurve(
    curveGrid.grid,
    vertical: handle.vertical,
    row: handle.row,
    column: handle.column,
  );
  return handle.second
      ? (dx: e.h2x - d.h2x, dy: e.h2y - d.h2y)
      : (dx: e.h1x - d.h1x, dy: e.h1y - d.h1y);
}

/// `Handle X +6 Y -113`: the offset of a handle from its default place.
String freeGridHandleChip(double dx, double dy) =>
    'Handle ${freeGridDragChip(dx, dy)}';

/// The canvas card's hint line while the selection has [edges] Bezier edges
/// and nothing else is going on.
String freeGridBezierNote(int edges) => edges == 1
    ? 'Drag a square handle to bend the Bezier edge.'
    : 'Drag a square handle to bend one of the $edges Bezier edges.';

/// The Bezier toggle's tooltip for what the selection holds: [total] edges
/// with at least one selected end, [curved] of them Bezier.
String freeGridBezierTooltip(int total, int curved) {
  const lead = 'Bezier on selection (B)';
  if (total == 0 || curved == 0) return lead;
  String edges(int n) => n == 1 ? '1 edge' : '$n edges';
  if (curved == total) {
    return '$lead: on for the ${edges(total)} of the selection';
  }
  final verb = curved == 1 ? 'is' : 'are';
  return '$lead: $curved of the $total edges of the selection $verb Bezier. '
      'Click to make all $total Bezier.';
}
