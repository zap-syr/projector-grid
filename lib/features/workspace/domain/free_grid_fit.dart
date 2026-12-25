import 'dart:math' as math;
import 'dart:typed_data';

import 'free_grid_size.dart';
import 'warp_control_grid.dart';
import 'warp_table.dart';

/// The grid size, of all the editor offers, that describes [plane]: the one
/// with the fewest points that rebuilds it without lost detail (see
/// [hasUndescribedDetail]). When there is none, for a table with curved edges
/// or one of another program, it is the size that comes closest: with the
/// smallest of the largest differences. The shape is the same with any size
/// that fits, so nothing is lost when the table was stored from a larger one.
///
/// Null when the table determines no grid at all (it ends short of the panel).
///
/// It gives the size that a [controlFromDense] of every size would, without
/// solving 640 grids of up to 693 points: the least squares fit of a bilinear
/// grid to a full lattice is the fit along the rows, then along the columns.
({int columns, int rows})? closestFreeGridSize(
  WarpPlane plane,
  WarpGeometry geometry,
) {
  final nodesX = math.min(geometry.lastInsideColumn + 1, plane.columns);
  final nodesY = math.min(geometry.lastInsideRow + 1, plane.rows);
  List<_AxisFit?> fits(int nodes, int step, int length, int max) => [
    for (var points = freeGridMinPoints; points <= max; points++)
      _AxisFit.create(points, nodes: nodes, step: step, length: length),
  ];
  final alongX = fits(
    nodesX,
    geometry.stepX,
    geometry.panelWidth,
    warpGridMaxColumns,
  );
  final alongY = fits(
    nodesY,
    geometry.stepY,
    geometry.panelHeight,
    warpGridMaxRows,
  );
  final sizes = [
    for (final x in alongX)
      for (final y in alongY)
        if (x != null && y != null) (x: x, y: y),
  ];
  sizes.sort((a, b) {
    final points = (a.x.points * a.y.points).compareTo(b.x.points * b.y.points);
    return points != 0 ? points : a.x.points.compareTo(b.x.points);
  });

  // Every node row fitted with the points of a column count, x and y in turn:
  // it is the same for all row counts.
  final rowsFitted = <int, Float64List>{};
  Float64List fittedRows(_AxisFit x) => rowsFitted[x.points] ??= () {
    final width = x.points * 2;
    final out = Float64List(nodesY * width);
    for (var r = 0; r < nodesY; r++) {
      for (var xy = 0; xy < 2; xy++) {
        x.solve(
          plane.points,
          from: r * plane.columns * 2 + xy,
          stride: 2,
          into: out,
          at: r * width + xy,
          intoStride: 2,
        );
      }
    }
    return out;
  }();

  var least = double.infinity;
  ({int columns, int rows})? closest;
  for (final (:x, :y) in sizes) {
    final width = x.points * 2;
    final rows = fittedRows(x);
    final points = Float64List(y.points * width);
    for (var i = 0; i < width; i++) {
      y.solve(
        rows,
        from: i,
        stride: width,
        into: points,
        at: i,
        intoStride: width,
      );
    }
    final difference = _largestDifference(plane, points, x, y, below: least);
    if (difference >= least) continue;
    least = difference;
    closest = (columns: x.points, rows: y.points);
    if (!hasUndescribedDetail(difference)) break;
  }
  return closest;
}

/// The largest difference in px between [plane] and the surface of [points]
/// inside the panel. It stops at the first one that is not under [below].
double _largestDifference(
  WarpPlane plane,
  Float64List points,
  _AxisFit x,
  _AxisFit y, {
  required double below,
}) {
  final width = x.points * 2;
  final line = Float64List(width);
  var largest = 0.0;
  for (var r = 0; r < y.nodes; r++) {
    final top = y.cell[r] * width;
    final v = y.part[r];
    for (var i = 0; i < width; i++) {
      line[i] = points[top + i] * (1 - v) + points[top + width + i] * v;
    }
    for (var c = 0; c < x.nodes; c++) {
      final left = x.cell[c] * 2;
      final u = x.part[c];
      final dx = plane.x(c, r) - line[left] * (1 - u) - line[left + 2] * u;
      final dy = plane.y(c, r) - line[left + 1] * (1 - u) - line[left + 3] * u;
      largest = math.max(largest, math.max(dx.abs(), dy.abs()));
      if (largest >= below) return largest;
    }
  }
  return largest;
}

/// The least squares fit of [points] evenly spaced points, joined by straight
/// lines, to the values at the table nodes along one axis.
class _AxisFit {
  _AxisFit._(this.points, this.nodes)
    : cell = Int32List(nodes),
      part = Float64List(nodes),
      _diagonal = Float64List(points),
      _below = Float64List(points);

  final int points;
  final int nodes;

  /// Between which two points a node lies, and how far.
  final Int32List cell;
  final Float64List part;

  // The normal equations are tridiagonal: their Cholesky factor.
  final Float64List _diagonal;
  final Float64List _below;

  /// Null when a point has no node that says where it is.
  static _AxisFit? create(
    int points, {
    required int nodes,
    required int step,
    required int length,
  }) {
    final fit = _AxisFit._(points, nodes);
    final size = length / (points - 1);
    for (var n = 0; n < nodes; n++) {
      final at = n * step / size;
      final cell = math.min(points - 2, at.floor());
      final part = at - cell;
      fit.cell[n] = cell;
      fit.part[n] = part;
      fit._diagonal[cell] += (1 - part) * (1 - part);
      fit._diagonal[cell + 1] += part * part;
      fit._below[cell + 1] += part * (1 - part);
    }
    for (var i = 0; i < points; i++) {
      if (i > 0) {
        fit._below[i] /= fit._diagonal[i - 1];
        fit._diagonal[i] -= fit._below[i] * fit._below[i];
      }
      if (fit._diagonal[i] <= 1e-12) return null;
      fit._diagonal[i] = math.sqrt(fit._diagonal[i]);
    }
    return fit;
  }

  /// The points for the values in [values] at [from], [stride] apart, written
  /// to [into] at [at], [intoStride] apart.
  void solve(
    Float64List values, {
    required int from,
    required int stride,
    required Float64List into,
    required int at,
    required int intoStride,
  }) {
    for (var n = 0; n < nodes; n++) {
      final value = values[from + n * stride];
      final to = at + cell[n] * intoStride;
      into[to] += (1 - part[n]) * value;
      into[to + intoStride] += part[n] * value;
    }
    for (var i = 0; i < points; i++) {
      final here = at + i * intoStride;
      if (i > 0) into[here] -= _below[i] * into[here - intoStride];
      into[here] /= _diagonal[i];
    }
    for (var i = points - 1; i >= 0; i--) {
      final here = at + i * intoStride;
      if (i < points - 1) into[here] -= _below[i + 1] * into[here + intoStride];
      into[here] /= _diagonal[i];
    }
  }
}
