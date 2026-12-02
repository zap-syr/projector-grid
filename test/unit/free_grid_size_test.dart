import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_size.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

const _geo = WarpGeometry(
  panelWidth: 1920,
  panelHeight: 1200,
  columns: 128,
  rows: 78,
  stepX: 16,
  stepY: 16,
);

WarpControlGrid _identity(int columns, int rows) => WarpControlGrid.identity(
  columns: columns,
  rows: rows,
  panelWidth: 1920,
  panelHeight: 1200,
);

WarpControlGrid _moved(int columns, int rows) {
  var grid = _identity(columns, rows);
  for (final (index, dx, dy) in [
    (columns + 1, 50.0, 30.0),
    (2 * columns + 2, -35.0, 55.0),
  ]) {
    grid = moveControlSelection(
      grid,
      {index},
      dx,
      dy,
      rangeX: 600,
      rangeY: 600,
    ).grid;
  }
  return grid;
}

void main() {
  test('grid steppers clamp to 2..33 and 2..21', () {
    expect(clampFreeGridColumns(1), 2);
    expect(clampFreeGridColumns(2), 2);
    expect(clampFreeGridColumns(3), 3);
    expect(clampFreeGridColumns(17), 17);
    expect(clampFreeGridColumns(33), 33);
    expect(clampFreeGridColumns(34), 33);
    expect(clampFreeGridRows(0), 2);
    expect(clampFreeGridRows(2), 2);
    expect(clampFreeGridRows(21), 21);
    expect(clampFreeGridRows(22), 21);
  });

  test('grid 2x and 1/2 steps and clamps', () {
    // 2x: 2n - 1 points.
    expect(doubledFreeGridSize(2, 2), (columns: 3, rows: 3));
    expect(doubledFreeGridSize(3, 3), (columns: 5, rows: 5));
    expect(doubledFreeGridSize(5, 5), (columns: 9, rows: 9));
    expect(doubledFreeGridSize(9, 9), (columns: 17, rows: 17));
    expect(doubledFreeGridSize(17, 11), (columns: 33, rows: 21));
    // Each axis stops at its own limit.
    expect(doubledFreeGridSize(33, 21), (columns: 33, rows: 21));
    expect(doubledFreeGridSize(17, 17), (columns: 33, rows: 21));
    expect(doubledFreeGridSize(9, 20), (columns: 17, rows: 21));
    // An odd count stays on the 2n - 1 rule.
    expect(doubledFreeGridSize(4, 6), (columns: 7, rows: 11));

    // 1/2: cells halved rounding up, at least one cell.
    expect(halveFreeGridPoints(33), 17);
    expect(halveFreeGridPoints(21), 11);
    expect(halveFreeGridPoints(11), 6);
    expect(halveFreeGridPoints(6), 4);
    expect(halveFreeGridPoints(4), 3);
    expect(halveFreeGridPoints(3), 2);
    expect(halveFreeGridPoints(2), 2);
    expect(halvedFreeGridSize(33, 21), (columns: 17, rows: 11));
    expect(halvedFreeGridSize(3, 4), (columns: 2, rows: 3));
    expect(halvedFreeGridSize(2, 2), (columns: 2, rows: 2));
    // Halving always lands in the stepper range.
    for (var n = freeGridMinPoints; n <= warpGridMaxColumns; n++) {
      expect(halveFreeGridPoints(n), inInclusiveRange(freeGridMinPoints, n));
    }
  });

  group('resize', () {
    test('resize makes every edge straight', () {
      final grid = _moved(5, 4);
      var source = WarpCurveGrid(grid: grid, curves: WarpCurves.straight(5, 4));
      // One edge with handles of its own, the rest straight.
      const custom = WarpEdgeCurve(h1x: 150, h1y: 40, h2x: -90, h2y: -25);
      source = WarpCurveGrid(
        grid: source.grid,
        curves: source.curves.withEdge(
          vertical: false,
          row: 1,
          column: 1,
          curve: custom,
        ),
      );
      final resized = resizeFreeGrid(source, _geo, columns: 9, rows: 7);
      expect(resized.grid.columns, 9);
      expect(resized.grid.rows, 7);
      expect(resized.curves.hor.length, 7);
      expect(resized.curves.hor.first.length, 8);
      expect(resized.curves.ver.length, 6);
      expect(resized.curves.ver.first.length, 9);
      expect(resized.curves.curvedCount, 0, reason: 'no handles, Bezier off');
      // The points keep the shape: each is the old table at its nominal
      // position.
      final before = denseFromCurveGrid(source, _geo);
      for (var j = 0; j < 7; j++) {
        for (var i = 0; i < 9; i++) {
          final s = sampleWarpPlane(before, 1920 * i / 8, 1200 * j / 6, _geo);
          final p = resized.grid.index(i, j);
          expect(resized.grid.xAt(p), closeTo(s.x, 1e-6), reason: '$i,$j x');
          expect(resized.grid.yAt(p), closeTo(s.y, 1e-6), reason: '$i,$j y');
        }
      }
    });

    test('resize of a grid without curves is the plain resample', () {
      final grid = _moved(5, 4);
      final resized = resizeFreeGrid(
        WarpCurveGrid(grid: grid, curves: WarpCurves.straight(5, 4)),
        _geo,
        columns: 9,
        rows: 7,
      );
      expect(resized.curves.curvedCount, 0);
      final plain = resampleControlGrid(grid, columns: 9, rows: 7);
      for (var i = 0; i < plain.points.length; i++) {
        expect(resized.grid.points[i], closeTo(plain.points[i], 1e-9));
      }
    });

    test('resize clamps the size and keeps the grid when it is the same', () {
      final source = WarpCurveGrid(
        grid: _moved(5, 4),
        curves: WarpCurves.straight(5, 4),
      );
      expect(
        identical(resizeFreeGrid(source, _geo, columns: 5, rows: 4), source),
        isTrue,
      );
      final big = resizeFreeGrid(source, _geo, columns: 99, rows: 99);
      expect(big.grid.columns, 33);
      expect(big.grid.rows, 21);
      final small = resizeFreeGrid(source, _geo, columns: 1, rows: 2);
      expect(small.grid.columns, 2);
      expect(small.grid.rows, 2);
    });
  });

  group('two points per axis', () {
    // A 2 x 2 grid: the four corners, one cell, a skewed quad.
    WarpControlGrid corners() {
      final points = Float64List.fromList([
        40, 25, // top left
        1900, -10, // top right
        -20, 1210, // bottom left
        1950, 1180, // bottom right
      ]);
      return WarpControlGrid(
        columns: 2,
        rows: 2,
        panelWidth: 1920,
        panelHeight: 1200,
        points: points,
      );
    }

    test('a table built from it reads back as the same 2 x 2 grid', () {
      final grid = corners();
      final table = tableFromControlGrid(grid, _geo);
      final fit = controlFromDense(
        table.planes.first,
        _geo,
        columns: 2,
        rows: 2,
      );
      expect(fit.residual, lessThan(0.05));
      expect(hasUndescribedDetail(fit.residual), isFalse);
      for (var i = 0; i < grid.points.length; i++) {
        expect(fit.grid.points[i], closeTo(grid.points[i], 0.05), reason: '$i');
      }
    });

    test('an identity 2 x 2 grid is the neutral table', () {
      final grid = _identity(2, 2);
      final dense = denseFromControl(grid, _geo);
      final neutral = identityWarpTable(_geo).planes.first;
      for (var i = 0; i < dense.points.length; i++) {
        expect(dense.points[i], closeTo(neutral.points[i], 1e-9));
      }
    });

    test('3 x 3 to 2 x 2 to 3 x 3 keeps the corners and flattens the rest', () {
      final big = WarpCurveGrid(
        grid: _moved(3, 3),
        curves: WarpCurves.straight(3, 3),
      );
      final small = resizeFreeGrid(big, _geo, columns: 2, rows: 2);
      expect(small.grid.columns, 2);
      expect(small.grid.rows, 2);
      expect(small.curves.hor.length, 2);
      expect(small.curves.hor.first.length, 1);
      expect(small.curves.ver.length, 1);
      expect(small.curves.ver.first.length, 2);
      // The corners stay where they were.
      for (final (c, r) in [(0, 0), (1, 0), (0, 1), (1, 1)]) {
        final from = big.grid.index(c * 2, r * 2);
        final to = small.grid.index(c, r);
        expect(small.grid.xAt(to), closeTo(big.grid.xAt(from), 1e-6));
        expect(small.grid.yAt(to), closeTo(big.grid.yAt(from), 1e-6));
      }
      // Back to 3 x 3: the new points are on the 2 x 2 surface, so each
      // middle point is the mean of the corners it lies between.
      final back = resizeFreeGrid(small, _geo, columns: 3, rows: 3);
      final g = small.grid;
      double mean(double Function(int) at, List<int> ps) =>
          ps.map(at).reduce((a, b) => a + b) / ps.length;
      expect(
        back.grid.xAt(back.grid.index(1, 0)),
        closeTo(mean(g.xAt, [0, 1]), 1e-6),
      );
      expect(
        back.grid.yAt(back.grid.index(0, 1)),
        closeTo(mean(g.yAt, [0, 2]), 1e-6),
      );
      expect(
        back.grid.xAt(back.grid.index(1, 1)),
        closeTo(mean(g.xAt, [0, 1, 2, 3]), 1e-6),
      );
      expect(
        back.grid.yAt(back.grid.index(1, 1)),
        closeTo(mean(g.yAt, [0, 1, 2, 3]), 1e-6),
      );
    });

    test('a 2 x 2 grid doubles to 3 x 3 and halves back', () {
      final source = WarpCurveGrid(
        grid: corners(),
        curves: WarpCurves.straight(2, 2),
      );
      final size = doubledFreeGridSize(2, 2);
      final up = resizeFreeGrid(
        source,
        _geo,
        columns: size.columns,
        rows: size.rows,
      );
      expect((up.grid.columns, up.grid.rows), (3, 3));
      final half = halvedFreeGridSize(up.grid.columns, up.grid.rows);
      final down = resizeFreeGrid(
        up,
        _geo,
        columns: half.columns,
        rows: half.rows,
      );
      expect((down.grid.columns, down.grid.rows), (2, 2));
      for (var i = 0; i < source.grid.points.length; i++) {
        expect(down.grid.points[i], closeTo(source.grid.points[i], 1e-6));
      }
    });

    test('Bezier edges on a 2 x 2 grid build a table and read back', () {
      final base = corners();
      var curved = WarpCurveGrid(grid: base, curves: WarpCurves.straight(2, 2));
      curved = setBezierOnSelection(curved, {0, 1, 2, 3}, on: true);
      expect(curved.curves.curvedCount, 4);
      // The default handles leave the image as the bilinear table has it.
      final straight = denseFromControl(base, _geo);
      final engine = denseFromCurveGrid(curved, _geo);
      for (var i = 0; i < straight.points.length; i++) {
        expect(
          engine.points[i],
          closeTo(straight.points[i], 0.1),
          reason: '$i',
        );
      }
      // Bend the top edge: the table changes only where the edge reaches.
      const bent = WarpEdgeCurve(h1x: 300, h1y: -120, h2x: -300, h2y: -120);
      final bentGrid = WarpCurveGrid(
        grid: base,
        curves: curved.curves.withEdge(
          vertical: false,
          row: 0,
          column: 0,
          curve: bent,
        ),
      );
      final bentDense = denseFromCurveGrid(bentGrid, _geo);
      expect(
        bentDense.points,
        isNot(orderedEquals(engine.points)),
        reason: 'the bent edge changes the table',
      );
      // The curves that were saved with it fit the table back.
      final read = curveGridFromDense(
        bentDense,
        bentGrid.curves,
        _geo,
        columns: 2,
        rows: 2,
      );
      expect(read.residual, lessThan(0.5));
      for (var i = 0; i < base.points.length; i++) {
        expect(read.curveGrid.grid.points[i], closeTo(base.points[i], 0.5));
      }
      // The handles of the plain table fit to the default ones.
      final fitted = curvesFromDense(denseFromControl(base, _geo), base, _geo);
      expect(fitted.curves.hor.length, 2);
      expect(fitted.curves.ver.first.length, 2);
    });

    test('mirror on a 2 x 2 grid pairs the corners across the axis', () {
      final grid = _identity(2, 2);
      final moved = moveControlSelection(
        grid,
        {0},
        30,
        20,
        rangeX: 600,
        rangeY: 600,
      ).grid;
      final across = mirrorControlOffsets(moved, {0}, horizontal: true);
      // Point 1 (top right) mirrors point 0: x offset flips, y stays.
      expect(across.offsetAt(1).dx, closeTo(-30, 1e-9));
      expect(across.offsetAt(1).dy, closeTo(20, 1e-9));
      final down = mirrorControlOffsets(moved, {0}, horizontal: false);
      expect(down.offsetAt(2).dx, closeTo(30, 1e-9));
      expect(down.offsetAt(2).dy, closeTo(-20, 1e-9));
      // The curve version moves the handles with the points.
      var curved = WarpCurveGrid(
        grid: moved,
        curves: WarpCurves.straight(2, 2),
      );
      curved = setBezierOnSelection(curved, {0}, on: true);
      final mirrored = mirrorCurveGridOffsets(curved, {0}, horizontal: true);
      expect(mirrored.grid.offsetAt(1).dx, closeTo(-30, 1e-9));
      expect(mirrored.curves.hor[0][0], isNotNull);
      expect(mirrored.curves.ver[0][1], isNotNull);
    });
  });
}
