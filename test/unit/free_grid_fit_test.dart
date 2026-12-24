import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_fit.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_size.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

import '../helpers/warp_tables.dart';

void main() {
  // A row of each table size and number format of the older models.
  final models = [
    for (final id in ['6e_00_26', '59_00_22', '5a_00_28'])
      lookupWarpModelCaps(id)!,
  ];
  final caps = models.first;

  ({int columns, int rows})? sizeOf(WarpTable table, WarpModelCaps caps) =>
      closestFreeGridSize(
        storedTable(table, caps).planes.single,
        caps.geometry,
      );

  double residualOf(
    WarpTable table,
    WarpModelCaps caps,
    ({int columns, int rows}) size,
  ) => controlFromDense(
    table.planes.single,
    caps.geometry,
    columns: size.columns,
    rows: size.rows,
  ).residual;

  /// The table a grid of [size] points rebuilds from what is stored.
  WarpTable rebuilt(
    WarpTable stored,
    WarpModelCaps caps,
    ({int columns, int rows}) size,
  ) => tableFromControlGrid(
    controlFromDense(
      stored.planes.single,
      caps.geometry,
      columns: size.columns,
      rows: size.rows,
    ).grid,
    caps.geometry,
    header: stored.header,
  );

  double largestDifference(WarpTable a, WarpTable b) {
    final p = a.planes.single.points;
    final q = b.planes.single.points;
    var largest = 0.0;
    for (var i = 0; i < p.length; i++) {
      largest = math.max(largest, (p[i] - q[i]).abs());
    }
    return largest;
  }

  test('finds the size a table was stored from, on every table format', () {
    for (final caps in models) {
      for (final (columns, rows) in [
        ...[(3, 3), (4, 4), (5, 5), (9, 7), (7, 9), (2, 5), (7, 2), (17, 11)],
        ...[(33, 21), (33, 2), (2, 21), (32, 20), (31, 19), (12, 21)],
      ]) {
        final table = tableFromControlGrid(
          shakenGrid(caps, columns, rows, seed: columns),
          caps.geometry,
        );
        expect(sizeOf(table, caps), (
          columns: columns,
          rows: rows,
        ), reason: '${caps.id} $columns x $rows');
      }
    }
  });

  test('one moved point is enough: inside, on an edge, in a corner', () {
    for (final caps in models) {
      // Of a 9 x 7 grid, and by how much. The last two leave the panel.
      for (final (point, dx, dy) in [
        ...[(31, 30.0, 0.0), (10, 0.5, 0.5), (3, 0.0, 25.0), (27, 12.0, 0.0)],
        ...[(0, 9.0, 9.0), (62, 300.0, 200.0), (0, -300.0, -150.0)],
      ]) {
        final flat = flatGrid(caps, 9, 7);
        final grid = setControlPosition(
          flat,
          {point},
          x: flat.xAt(point) + dx,
          y: flat.yAt(point) + dy,
          rangeX: caps.movableRangeX,
          rangeY: caps.movableRangeY,
        );
        expect(sizeOf(tableFromControlGrid(grid, caps.geometry), caps), (
          columns: 9,
          rows: 7,
        ), reason: '${caps.id} point $point');
      }
    }
  });

  test('a smaller size that fits describes the same shape', () {
    for (final caps in models) {
      final small = shakenGrid(caps, 3, 3);
      // The same shape on a larger grid, as after 2x.
      final large = resampleControlGrid(small, columns: 9, rows: 5);
      final stored = storedTable(
        tableFromControlGrid(large, caps.geometry),
        caps,
      );
      final size = closestFreeGridSize(stored.planes.single, caps.geometry)!;
      expect(size, (columns: 3, rows: 3), reason: caps.id);
      expect(
        largestDifference(rebuilt(stored, caps, size), stored),
        lessThan(0.005),
      );
    }
  });

  test('a flat table is described by the smallest grid', () {
    expect(sizeOf(identityWarpTable(caps.geometry), caps), (
      columns: 2,
      rows: 2,
    ));
  });

  test('stored again without a change it is the same table, and stays it', () {
    for (final caps in models) {
      // One step of the format: 1/4096 or 1/256 px.
      final step = caps.bits == 4 ? 1 / 4096 : 1 / 256;
      for (final (columns, rows) in [(5, 5), (9, 7), (33, 21)]) {
        final first = storedTable(
          tableFromControlGrid(
            shakenGrid(caps, columns, rows, seed: 7),
            caps.geometry,
          ),
          caps,
        );
        var stored = first;
        for (var i = 0; i < 5; i++) {
          final size = closestFreeGridSize(
            stored.planes.single,
            caps.geometry,
          )!;
          expect(size, (columns: columns, rows: rows));
          stored = storedTable(rebuilt(stored, caps, size), caps);
          expect(
            largestDifference(stored, first),
            lessThanOrEqualTo(step),
            reason: '${caps.id} $columns x $rows, store ${i + 2}',
          );
        }
      }
    }
  });

  test('without a fit it is the closest of all sizes, as one by one', () {
    for (final caps in models) {
      final table = storedTable(bentTable(caps), caps);
      final size = closestFreeGridSize(table.planes.single, caps.geometry)!;
      final found = residualOf(table, caps, size);
      expect(hasUndescribedDetail(found), isTrue, reason: caps.id);
      expect(
        found,
        lessThan(residualOf(table, caps, (columns: 3, rows: 3)) / 4),
      );
      var least = double.infinity;
      for (var c = freeGridMinPoints; c <= warpGridMaxColumns; c++) {
        for (var r = freeGridMinPoints; r <= warpGridMaxRows; r++) {
          final size = (columns: c, rows: r);
          least = math.min(least, residualOf(table, caps, size));
        }
      }
      expect(found, closeTo(least, 1e-6), reason: caps.id);
    }
  });

  test('a table that determines no grid has no size', () {
    final g = caps.geometry;
    final short = WarpPlane.generate(
      name: 'W',
      columns: g.columns,
      rows: 1,
      point: (c, r) => ((c * g.stepX).toDouble(), (r * g.stepY).toDouble()),
    );
    expect(closestFreeGridSize(short, g), isNull);
  });
}
