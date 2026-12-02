import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';
import 'warp_table.dart';

/// The fewest points per axis the editor offers: the corners, one cell.
const int freeGridMinPoints = 2;

/// The H stepper's range: 2 to 33 points.
int clampFreeGridColumns(int columns) =>
    columns.clamp(freeGridMinPoints, warpGridMaxColumns);

/// The V stepper's range: 2 to 21 points.
int clampFreeGridRows(int rows) =>
    rows.clamp(freeGridMinPoints, warpGridMaxRows);

/// 2x on one axis: twice the cells, so 2n - 1 points (2, 3, 5, 9, 17, 33),
/// held at [max].
int doubleFreeGridPoints(int points, {required int max}) =>
    (2 * points - 1).clamp(freeGridMinPoints, max);

/// 1/2 on one axis: half the cells, rounded up, never fewer than one cell
/// (33 to 17, 21 to 11, 11 to 6, 6 to 4, 4 to 3, 3 to 2, 2 stays).
int halveFreeGridPoints(int points) {
  // ceil((points - 1) / 2) cells.
  final cells = points ~/ 2;
  return (cells < 1 ? 1 : cells) + 1;
}

/// The size after 2x: both axes double, each stops at its own limit.
({int columns, int rows}) doubledFreeGridSize(int columns, int rows) => (
  columns: doubleFreeGridPoints(columns, max: warpGridMaxColumns),
  rows: doubleFreeGridPoints(rows, max: warpGridMaxRows),
);

/// The size after 1/2: both axes halve.
({int columns, int rows}) halvedFreeGridSize(int columns, int rows) =>
    (columns: halveFreeGridPoints(columns), rows: halveFreeGridPoints(rows));

/// [curveGrid] on a grid of [columns] x [rows] points (clamped to the
/// steppers' ranges). The shape is kept: the new points are read off the old
/// surface ([resampleCurveGrid]). Every edge of the result is straight, no
/// handles: the operator turns Bezier on again where needed, and the default
/// handles then leave the image as it is. The same grid comes back when the
/// size does not change.
WarpCurveGrid resizeFreeGrid(
  WarpCurveGrid curveGrid,
  WarpGeometry geometry, {
  required int columns,
  required int rows,
}) {
  final c = clampFreeGridColumns(columns);
  final r = clampFreeGridRows(rows);
  if (c == curveGrid.grid.columns && r == curveGrid.grid.rows) {
    return curveGrid;
  }
  final resampled = resampleCurveGrid(curveGrid, geometry, columns: c, rows: r);
  return WarpCurveGrid(grid: resampled.grid, curves: WarpCurves.straight(c, r));
}
