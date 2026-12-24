import 'dart:math' as math;
import 'dart:typed_data';

import 'warp_codec.dart';
import 'warp_model_caps.dart';
import 'warp_table.dart';

/// Raised when a table has no inverted working table: the projector must not
/// get a wrong one instead.
class WarpNoInverseException implements Exception {
  const WarpNoInverseException({required this.folded});

  /// True when the grid folds over itself. False when the inverse exists but
  /// is not a number or too far out for the table format.
  final bool folded;

  @override
  String toString() =>
      'WarpNoInverseException: '
      '${folded ? 'the grid folds over itself' : 'the inverse does not fit'}';
}

/// The working table that goes to a projector of this model with [full], or
/// null for a model that gets none (see [WarpModelCaps.workingTable]).
///
/// Throws a [WarpNoInverseException] when the model needs the inverse and
/// there is none, or it does not fit the table format.
WarpTable? workingTableFor(WarpTable full, WarpModelCaps caps) {
  switch (caps.workingTable) {
    case WarpWorkingTable.plain:
      return fpgaTableFromFull(full, caps.geometry);
    case WarpWorkingTable.inverted:
      final table = invertedWorkingTable(full, caps.geometry);
      if (!checkWarpEncodable(table, caps.bits).ok) {
        throw const WarpNoInverseException(folded: false);
      }
      return table;
    case WarpWorkingTable.none:
      return null;
  }
}

/// The inverted working table of [full]: where the full table says to which
/// place a node of the panel moves, this one says from which place the
/// projector takes the picture of a node. Some older models work with it.
///
/// Every node on the panel is looked up in the bent grid, cell by cell, and
/// carried back by the projective map from the bent cell to the nominal one.
/// Nodes outside the panel are neutral. The header ends in the marker of the
/// working table, the rest of it is kept.
///
/// Throws a [WarpNoInverseException] for a grid that folds, and when a value
/// is not finite.
WarpTable invertedWorkingTable(WarpTable full, WarpGeometry geometry) =>
    WarpTable(
      columns: full.columns,
      rows: full.rows,
      header: warpHeaderWithLast(full.header, warpHeaderLastFpga),
      planes: [for (final p in full.planes) _invertedPlane(p, geometry)],
    );

WarpPlane _invertedPlane(WarpPlane full, WarpGeometry geometry) {
  final columns = geometry.lastInsideColumn + 1;
  final rows = geometry.lastInsideRow + 1;
  final stepX = geometry.stepX;
  final stepY = geometry.stepY;
  // The projector's own software keeps the bent corners as 32-bit floats: the
  // borders of a cell, and so the cell a node is found in, follow from it.
  final bent = Float32List(columns * rows * 2);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < columns; c++) {
      bent[(r * columns + c) * 2] = full.x(c, r);
      bent[(r * columns + c) * 2 + 1] = full.y(c, r);
    }
  }
  if (_folds(bent, columns, rows)) {
    throw const WarpNoInverseException(folded: true);
  }

  final out = Float64List(full.points.length);
  for (var r = 0; r < full.rows; r++) {
    for (var c = 0; c < full.columns; c++) {
      final o = (r * full.columns + c) * 2;
      final x = (c * stepX).toDouble();
      final y = (r * stepY).toDouble();
      if (c >= columns || r >= rows) {
        out[o] = x;
        out[o + 1] = y;
        continue;
      }
      final cell = _cellOf(bent, columns, rows, c, r, x, y);
      _carryBack(
        bent,
        columns,
        cell % (columns - 1),
        cell ~/ (columns - 1),
        x,
        y,
        stepX,
        stepY,
        out,
        o,
      );
      if (!out[o].isFinite || !out[o + 1].isFinite) {
        throw const WarpNoInverseException(folded: false);
      }
    }
  }
  return WarpPlane(
    name: full.name,
    columns: full.columns,
    rows: full.rows,
    points: out,
  );
}

/// Whether one of the two triangles of some cell is turned over or empty.
bool _folds(Float32List bent, int columns, int rows) {
  for (var r = 0; r < rows - 1; r++) {
    for (var c = 0; c < columns - 1; c++) {
      final a = (r * columns + c) * 2;
      final b = a + columns * 2;
      final dx = bent[b + 2] - bent[a];
      final dy = bent[b + 3] - bent[a + 1];
      final right =
          (bent[a + 2] - bent[a]) * dy - (bent[a + 3] - bent[a + 1]) * dx;
      final left = dx * (bent[b + 1] - bent[a + 1]) - dy * (bent[b] - bent[a]);
      // Written so that a value that is no number counts as a fold.
      if (!(right > 0 && left > 0)) return true;
    }
  }
  return false;
}

/// The number (row-major) of the bent cell that holds ([x], [y]), looked for
/// from the cell of node ([column], [row]) on, one step at a time towards the
/// point. When no cell holds it, or the search comes back to a cell it was in
/// lately, the last cell counts: outside the picture its map goes on.
///
/// The y test looks at the top right corner on both sides. That is how the
/// projector's own software searches, and it decides which cell counts for
/// some nodes: do not even it out.
int _cellOf(
  Float32List bent,
  int columns,
  int rows,
  int column,
  int row,
  double x,
  double y,
) {
  final lastI = columns - 2;
  final lastJ = rows - 2;
  var i = math.min(column, lastI);
  var j = math.min(row, lastJ);
  // The last four cells the search was in.
  var seen0 = -1;
  var seen1 = -1;
  var seen2 = -1;
  var seen3 = -1;
  while (true) {
    final id = j * (columns - 1) + i;
    seen3 = seen2;
    seen2 = seen1;
    seen1 = seen0;
    seen0 = id;
    final a = (j * columns + i) * 2;
    final b = a + columns * 2;
    final tlX = bent[a];
    final tlY = bent[a + 1];
    final trX = bent[a + 2];
    final trY = bent[a + 3];
    final blX = bent[b];
    final blY = bent[b + 1];
    final brX = bent[b + 2];
    final brY = bent[b + 3];

    final top = (trX - tlX) * (y - tlY) - (trY - tlY) * (x - tlX);
    final right = (brX - trX) * (y - trY) - (brY - trY) * (x - trX);
    final bottom = (blX - brX) * (y - brY) - (blY - brY) * (x - brX);
    final left = (tlX - blX) * (y - blY) - (tlY - blY) * (x - blX);
    final someOut = top < 0 || right < 0 || bottom < 0 || left < 0;
    final someIn = top > 0 || right > 0 || bottom > 0 || left > 0;
    if (!(someOut && someIn)) return id;

    final di = x < tlX || x < blX
        ? -1
        : trX < x || brX < x
        ? 1
        : 0;
    final dj = y < tlY || y < trY
        ? -1
        : trY < y || brY < y
        ? 1
        : 0;
    final ni = math.max(0, math.min(lastI, i + di));
    final nj = math.max(0, math.min(lastJ, j + dj));
    final next = nj * (columns - 1) + ni;
    if (next == seen0 || next == seen1 || next == seen2 || next == seen3) {
      return id;
    }
    i = ni;
    j = nj;
  }
}

/// Writes the place of ([x], [y]) under the projective map from the bent cell
/// ([i], [j]) to the nominal one into [out] at [o].
void _carryBack(
  Float32List bent,
  int columns,
  int i,
  int j,
  double x,
  double y,
  int stepX,
  int stepY,
  Float64List out,
  int o,
) {
  final a = (j * columns + i) * 2;
  final b = a + columns * 2;
  final x0 = bent[a];
  final y0 = bent[a + 1];
  final x1 = bent[a + 2];
  final y1 = bent[a + 3];
  final x2 = bent[b + 2];
  final y2 = bent[b + 3];
  final x3 = bent[b];
  final y3 = bent[b + 1];

  // The map of the unit square to the bent cell, corners clockwise from the
  // top left.
  final sx = x0 - x1 + x2 - x3;
  final sy = y0 - y1 + y2 - y3;
  final dx1 = x1 - x2;
  final dx2 = x3 - x2;
  final dy1 = y1 - y2;
  final dy2 = y3 - y2;
  final den = dx1 * dy2 - dx2 * dy1;
  final g = (sx * dy2 - dx2 * sy) / den;
  final h = (dx1 * sy - sx * dy1) / den;
  final m0 = x1 - x0 + g * x1;
  final m1 = x3 - x0 + h * x3;
  final m3 = y1 - y0 + g * y1;
  final m4 = y3 - y0 + h * y3;

  // Its inverse, up to a factor that the division takes out.
  final u = (m4 - y0 * h) * x + (x0 * h - m1) * y + (m1 * y0 - x0 * m4);
  final v = (y0 * g - m3) * x + (m0 - x0 * g) * y + (x0 * m3 - m0 * y0);
  final w = (m3 * h - m4 * g) * x + (m1 * g - m0 * h) * y + (m0 * m4 - m1 * m3);
  out[o] = i * stepX + stepX * u / w;
  out[o + 1] = j * stepY + stepY * v / w;
}
