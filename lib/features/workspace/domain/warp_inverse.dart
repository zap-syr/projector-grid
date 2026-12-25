import 'dart:math' as math;
import 'dart:typed_data';

import 'warp_codec.dart';
import 'warp_model_caps.dart';
import 'warp_table.dart';

/// Raised when a table has no inverted working table: the projector must not
/// get a wrong one instead.
class WarpNoInverseException implements Exception {
  const WarpNoInverseException({required this.folded});

  /// True when the grid folds over itself. False when a value of the inverse
  /// is not a number, or the table ends short of the panel.
  final bool folded;

  /// In words, for a log row.
  String get reason =>
      folded ? 'the grid folds over itself' : 'the grid has no inverse';

  @override
  String toString() => 'WarpNoInverseException: $reason';
}

/// The working table that goes to a projector of this model with [full], or
/// null for a model that gets none (see [WarpModelCaps.workingTable]).
///
/// Throws a [WarpNoInverseException] when the model needs the inverse and
/// there is none.
WarpTable? workingTableFor(WarpTable full, WarpModelCaps caps) =>
    switch (caps.workingTable) {
      WarpWorkingTable.plain => fpgaTableFromFull(full, caps.geometry),
      WarpWorkingTable.inverted => invertedWorkingTable(
        full,
        caps.geometry,
        caps.bits,
      ),
      WarpWorkingTable.none => null,
    };

/// Why a projector of this model cannot get its working table for [full]; null
/// when it can, and for a model that gets none or the plain one.
WarpNoInverseException? whyNoWorkingTable(WarpTable full, WarpModelCaps caps) {
  if (caps.workingTable != WarpWorkingTable.inverted) return null;
  try {
    invertedWorkingTable(full, caps.geometry, caps.bits);
    return null;
  } on WarpNoInverseException catch (e) {
    return e;
  }
}

/// The inverted working table of [full]: where the full table says to which
/// place a node of the panel moves, this one says from which place the
/// projector takes the picture of a node. Some older models work with it.
///
/// Every node on the panel is looked up in the bent grid, cell by cell, and
/// carried back by the projective map from the bent cell to the nominal one,
/// or in a cell that is not convex, where that map breaks, triangle by
/// triangle. A node that no cell holds lies outside the picture: it gets a
/// place off the panel, so it stays black, within what a table with [bits] can
/// hold. Nodes outside the panel are neutral. The header ends in the marker of
/// the working table, the rest of it is kept.
///
/// Throws a [WarpNoInverseException] for a grid that folds, for one that ends
/// short of the panel, and when a value does not fit the format after all: the
/// result can always be encoded.
WarpTable invertedWorkingTable(
  WarpTable full,
  WarpGeometry geometry,
  int bits,
) {
  final inverse = WarpTable(
    columns: full.columns,
    rows: full.rows,
    header: warpHeaderWithLast(full.header, warpHeaderLastFpga),
    planes: [for (final p in full.planes) _invertedPlane(p, geometry, bits)],
  );
  if (!checkWarpEncodable(inverse, bits, fpgaTable: true).ok) {
    throw const WarpNoInverseException(folded: false);
  }
  return inverse;
}

WarpPlane _invertedPlane(WarpPlane full, WarpGeometry geometry, int bits) {
  final columns = geometry.lastInsideColumn + 1;
  final rows = geometry.lastInsideRow + 1;
  final stepX = geometry.stepX;
  final stepY = geometry.stepY;
  // A table that ends short of the panel says nothing about the rest of it.
  if (full.columns < columns || full.rows < rows) {
    throw const WarpNoInverseException(folded: false);
  }
  final bent = _bentOf(full, columns, rows);
  if (_folds(bent, columns, rows)) {
    throw const WarpNoInverseException(folded: true);
  }

  final width = (columns - 1) * stepX;
  final height = (rows - 1) * stepY;
  final min = warpEncodableRange(bits).min;
  final max = warpLargestWord(bits);
  final out = Float64List(full.points.length);
  // Only a grid that the walk does not get through needs these.
  Int32List? owners;
  List<_BorderNode>? outline;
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
      var cell = _walk(bent, columns, rows, c, r, x, y);
      var held = cell >= 0;
      if (!held) {
        owners ??= _ownersOf(bent, columns, rows, stepX, stepY);
        final owner = owners[r * columns + c];
        held = owner >= 0;
        cell = held ? owner : ~cell;
      }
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
      final finite = out[o].isFinite && out[o + 1].isFinite;
      if (held) {
        if (!finite) throw const WarpNoInverseException(folded: false);
        continue;
      }
      // Outside the picture the map of the last cell goes on, as long as it
      // leads off the panel: a place on it would show a piece of the picture
      // in the black border. Past the vanishing line of the map (not finite
      // here) it leads to the other side of the panel, and the way between
      // two nodes across the picture.
      if (!finite ||
          (out[o] >= 0 &&
              out[o + 1] >= 0 &&
              out[o] <= width &&
              out[o + 1] <= height)) {
        outline ??= _outlineOf(bent, columns, rows, stepX, stepY);
        final (px, py) = _beyond(outline, x, y);
        out[o] = px;
        out[o + 1] = py;
      }
      // Nothing is shown there, so nothing is lost by the limit of the format.
      out[o] = out[o].clamp(min, max);
      out[o + 1] = out[o + 1].clamp(min, max);
    }
  }
  return WarpPlane(
    name: full.name,
    columns: full.columns,
    rows: full.rows,
    points: out,
  );
}

/// The nodes of [full] on the panel. The projector's own software keeps them as
/// 32-bit floats: the borders of a cell, and so the cell a node is found in,
/// follow from it.
Float32List _bentOf(WarpPlane full, int columns, int rows) {
  final bent = Float32List(columns * rows * 2);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < columns; c++) {
      bent[(r * columns + c) * 2] = full.x(c, r);
      bent[(r * columns + c) * 2 + 1] = full.y(c, r);
    }
  }
  return bent;
}

/// Whether the grid of [full] folds over itself on the panel, so that it has no
/// inverted working table. Much cheaper than building that.
bool warpTableFolds(WarpTable full, WarpGeometry geometry) {
  final columns = math.min(geometry.lastInsideColumn + 1, full.columns);
  final rows = math.min(geometry.lastInsideRow + 1, full.rows);
  return full.planes.any(
    (p) => _folds(_bentOf(p, columns, rows), columns, rows),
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

/// Whether the bent cell ([i], [j]) holds ([x], [y]), its border included.
bool _holds(Float32List bent, int columns, int i, int j, double x, double y) {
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

  if (_isConcave(bent, a, b)) return _triangleAt(bent, a, b, x, y) != null;
  final top = (trX - tlX) * (y - tlY) - (trY - tlY) * (x - tlX);
  final right = (brX - trX) * (y - trY) - (brY - trY) * (x - trX);
  final bottom = (blX - brX) * (y - brY) - (blY - brY) * (x - brX);
  final left = (tlX - blX) * (y - blY) - (tlY - blY) * (x - blX);
  final someOut = top < 0 || right < 0 || bottom < 0 || left < 0;
  final someIn = top > 0 || right > 0 || bottom > 0 || left > 0;
  return !(someOut && someIn);
}

/// Whether the bent cell with its top left at [a] and its bottom left at [b] in
/// [bent] has no convex corner top left or bottom right. The other two corners
/// are convex in every grid that does not fold ([_folds]).
bool _isConcave(Float32List bent, int a, int b) {
  final tlX = bent[a];
  final tlY = bent[a + 1];
  final trX = bent[a + 2];
  final trY = bent[a + 3];
  final blX = bent[b];
  final blY = bent[b + 1];
  final brX = bent[b + 2];
  final brY = bent[b + 3];
  final atTopLeft = (tlX - blX) * (trY - tlY) - (tlY - blY) * (trX - tlX);
  final atBottomRight = (brX - trX) * (blY - brY) - (brY - trY) * (blX - brX);
  return !(atTopLeft > 0 && atBottomRight > 0);
}

enum _Triangle { topRight, bottomLeft }

/// The triangle of the bent cell at [a] and [b] (see [_isConcave]) that holds
/// ([x], [y]), its border included; null when neither does.
_Triangle? _triangleAt(Float32List bent, int a, int b, double x, double y) {
  bool left(int from, int to) =>
      (bent[to] - bent[from]) * (y - bent[from + 1]) -
          (bent[to + 1] - bent[from + 1]) * (x - bent[from]) >=
      0;
  if (left(a, a + 2) && left(a + 2, b + 2) && left(b + 2, a)) {
    return _Triangle.topRight;
  }
  if (left(a, b + 2) && left(b + 2, b) && left(b, a)) {
    return _Triangle.bottomLeft;
  }
  return null;
}

/// Most steps of [_walk]: well over the 120 from one corner of the panel to
/// the other, so only a search that goes round in circles gets there.
const int _maxSteps = 200;

/// Looks for the bent cell that holds ([x], [y]) from the cell of node
/// ([column], [row]) on, one step at a time towards the point. Its number
/// (row-major) when it was found; otherwise, when the search is back in a cell
/// it was in lately or took too many steps, `~` the number of the last cell.
///
/// This is the search of the projector's own software, so the nodes it finds
/// get the very values that one would send. On a grid that is bent far it can
/// end next to the right cell or never end, although a cell holds the point:
/// [_ownersOf] catches those.
int _walk(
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
  for (var step = 0; step < _maxSteps; step++) {
    final id = j * (columns - 1) + i;
    if (_holds(bent, columns, i, j, x, y)) return id;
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
    final brX = bent[b + 2];
    final brY = bent[b + 3];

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
      break;
    }
    i = ni;
    j = nj;
  }
  return ~(j * (columns - 1) + i);
}

/// The number of the bent cell that holds each node of the panel, -1 where
/// none does: one pass over all the cells, whatever the shape of the grid.
Int32List _ownersOf(
  Float32List bent,
  int columns,
  int rows,
  int stepX,
  int stepY,
) {
  final owners = Int32List(columns * rows)..fillRange(0, columns * rows, -1);
  for (var j = 0; j < rows - 1; j++) {
    for (var i = 0; i < columns - 1; i++) {
      final a = (j * columns + i) * 2;
      final b = a + columns * 2;
      double low(int k) => math.min(
        math.min(bent[a + k], bent[a + 2 + k]),
        math.min(bent[b + k], bent[b + 2 + k]),
      );
      double high(int k) => math.max(
        math.max(bent[a + k], bent[a + 2 + k]),
        math.max(bent[b + k], bent[b + 2 + k]),
      );
      // The nodes in the rectangle around the cell.
      final firstC = math.max(0, (low(0) / stepX).ceil());
      final lastC = math.min(columns - 1, (high(0) / stepX).floor());
      final firstR = math.max(0, (low(1) / stepY).ceil());
      final lastR = math.min(rows - 1, (high(1) / stepY).floor());
      for (var r = firstR; r <= lastR; r++) {
        for (var c = firstC; c <= lastC; c++) {
          final node = r * columns + c;
          if (owners[node] < 0 &&
              _holds(
                bent,
                columns,
                i,
                j,
                (c * stepX).toDouble(),
                (r * stepY).toDouble(),
              )) {
            owners[node] = j * (columns - 1) + i;
          }
        }
      }
    }
  }
  return owners;
}

/// One node of the border of the bent grid.
typedef _BorderNode = ({
  /// Where it is.
  double x,
  double y,

  /// Its place in the grid that is not bent.
  double nominalX,
  double nominalY,

  /// Which way is out of that grid.
  int outX,
  int outY,
});

/// The border of the bent grid, clockwise from the top left.
List<_BorderNode> _outlineOf(
  Float32List bent,
  int columns,
  int rows,
  int stepX,
  int stepY,
) {
  _BorderNode at(int i, int j, int outX, int outY) => (
    x: bent[(j * columns + i) * 2],
    y: bent[(j * columns + i) * 2 + 1],
    nominalX: (i * stepX).toDouble(),
    nominalY: (j * stepY).toDouble(),
    outX: outX,
    outY: outY,
  );
  return [
    for (var i = 0; i < columns - 1; i++) at(i, 0, 0, -1),
    for (var j = 0; j < rows - 1; j++) at(columns - 1, j, 1, 0),
    for (var i = columns - 1; i > 0; i--) at(i, rows - 1, 0, 1),
    for (var j = rows - 1; j > 0; j--) at(0, j, -1, 0),
  ];
}

/// A place off the panel for ([x], [y]), which lies outside the bent grid: the
/// nominal place of the nearest point of the border, moved out by the distance.
(double, double) _beyond(List<_BorderNode> outline, double x, double y) {
  var nearest = double.infinity;
  var place = (0.0, 0.0);
  for (var k = 0; k < outline.length; k++) {
    final a = outline[k];
    final b = outline[(k + 1) % outline.length];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final length2 = dx * dx + dy * dy;
    final s = length2 == 0
        ? 0.0
        : (((x - a.x) * dx + (y - a.y) * dy) / length2).clamp(0.0, 1.0);
    final offX = x - a.x - s * dx;
    final offY = y - a.y - s * dy;
    final distance = math.sqrt(offX * offX + offY * offY);
    if (distance < nearest) {
      nearest = distance;
      place = (
        a.nominalX + s * (b.nominalX - a.nominalX) + a.outX * distance,
        a.nominalY + s * (b.nominalY - a.nominalY) + a.outY * distance,
      );
    }
  }
  return place;
}

/// Writes the place of ([x], [y]) under the projective map from the bent cell
/// ([i], [j]) to the nominal one into [out] at [o]. No number where the map
/// says nothing: past its vanishing line, and outside a cell that is not
/// convex, which has one map for each of its triangles.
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

  if (_isConcave(bent, a, b)) {
    // One step to the right (ex) and one down (ey) along the edges of the
    // triangle: they lead from the top left corner to the bottom right one.
    final (exX, exY, eyX, eyY) = switch (_triangleAt(bent, a, b, x, y)) {
      _Triangle.topRight => (x1 - x0, y1 - y0, x2 - x1, y2 - y1),
      _Triangle.bottomLeft => (x2 - x3, y2 - y3, x3 - x0, y3 - y0),
      null => (double.nan, double.nan, double.nan, double.nan),
    };
    final area = exX * eyY - exY * eyX;
    out[o] = i * stepX + stepX * ((x - x0) * eyY - (y - y0) * eyX) / area;
    out[o + 1] = j * stepY + stepY * (exX * (y - y0) - exY * (x - x0)) / area;
    return;
  }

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
  double weight(double x, double y) =>
      (m3 * h - m4 * g) * x + (m1 * g - m0 * h) * y + (m0 * m4 - m1 * m3);
  final w = weight(x, y);
  // It changes its sign at the vanishing line, which never crosses the cell.
  if (!(w * weight((x0 + x2) / 2, (y0 + y2) / 2) > 0)) {
    out[o] = double.nan;
    out[o + 1] = double.nan;
    return;
  }
  out[o] = i * stepX + stepX * u / w;
  out[o + 1] = j * stepY + stepY * v / w;
}
