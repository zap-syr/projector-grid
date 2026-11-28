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
  test('grid steppers clamp to 3..33 and 3..21', () {
    expect(clampFreeGridColumns(2), 3);
    expect(clampFreeGridColumns(3), 3);
    expect(clampFreeGridColumns(17), 17);
    expect(clampFreeGridColumns(33), 33);
    expect(clampFreeGridColumns(34), 33);
    expect(clampFreeGridRows(0), 3);
    expect(clampFreeGridRows(21), 21);
    expect(clampFreeGridRows(22), 21);
  });

  test('grid 2x and 1/2 steps and clamps', () {
    // 2x: 2n - 1 points.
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

    // 1/2: cells halved rounding up, at least two cells.
    expect(halveFreeGridPoints(33), 17);
    expect(halveFreeGridPoints(21), 11);
    expect(halveFreeGridPoints(11), 6);
    expect(halveFreeGridPoints(6), 4);
    expect(halveFreeGridPoints(4), 3);
    expect(halveFreeGridPoints(3), 3);
    expect(halvedFreeGridSize(33, 21), (columns: 17, rows: 11));
    expect(halvedFreeGridSize(3, 4), (columns: 3, rows: 3));
    // Halving always lands in the stepper range.
    for (var n = freeGridMinPoints; n <= warpGridMaxColumns; n++) {
      expect(halveFreeGridPoints(n), inInclusiveRange(3, n));
    }
  });

  group('resize', () {
    test('resize resamples the shape and resets handles', () {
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
      expect(
        resized.curves.hor.expand((r) => r).whereType<WarpEdgeCurve>(),
        isNot(contains(custom)),
        reason: 'the old handles are not carried over',
      );
      // The shape is kept, within what a refit of the handles can hold.
      final before = denseFromCurveGrid(source, _geo);
      final after = denseFromCurveGrid(resized, _geo);
      for (var r = 0; r <= 75; r += 5) {
        for (var c = 0; c <= 120; c += 5) {
          expect(after.x(c, r), closeTo(before.x(c, r), 6), reason: '$c,$r x');
          expect(after.y(c, r), closeTo(before.y(c, r), 6), reason: '$c,$r y');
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
      expect(small.grid.columns, 3);
      expect(small.grid.rows, 3);
    });
  });
}
