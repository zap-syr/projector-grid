import 'dart:math' as math;
import 'dart:typed_data';

import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

WarpControlGrid flatGrid(WarpModelCaps caps, int columns, int rows) =>
    WarpControlGrid.identity(
      columns: columns,
      rows: rows,
      panelWidth: caps.panelWidth,
      panelHeight: caps.panelHeight,
    );

/// A grid with every point moved by up to [by] of a cell, the outer ones past
/// the panel too.
WarpControlGrid shakenGrid(
  WarpModelCaps caps,
  int columns,
  int rows, {
  double by = 0.3,
  int seed = 1,
}) {
  final random = math.Random(seed);
  final flat = flatGrid(caps, columns, rows);
  final points = Float64List.fromList(flat.points);
  for (var i = 0; i < points.length; i += 2) {
    points[i] +=
        (random.nextDouble() * 2 - 1) * by * caps.panelWidth / (columns - 1);
    points[i + 1] +=
        (random.nextDouble() * 2 - 1) * by * caps.panelHeight / (rows - 1);
  }
  return WarpControlGrid(
    columns: columns,
    rows: rows,
    panelWidth: caps.panelWidth,
    panelHeight: caps.panelHeight,
    points: points,
  );
}

/// The table of a 5 x 4 grid whose top edges are bent: no grid with straight
/// edges describes it.
WarpTable bentTable(WarpModelCaps caps) {
  final grid = flatGrid(caps, 5, 4);
  final cell = caps.panelWidth / 4;
  var curves = WarpCurves.straight(5, 4);
  for (var column = 0; column < 4; column++) {
    curves = curves.withEdge(
      vertical: false,
      row: 0,
      column: column,
      curve: WarpEdgeCurve(h1x: cell / 3, h1y: 60, h2x: -cell / 3, h2y: 60),
    );
  }
  return tableFromCurveGrid(
    WarpCurveGrid(grid: grid, curves: curves),
    caps.geometry,
  );
}

/// The block of a full table as a memory holds it.
Uint8List blockOfTable(WarpTable table, WarpModelCaps caps) {
  final e = encodeTable(table, WarpEncoding.triple, caps.bits);
  return Uint8List.fromList([...e.head, ...e.points]);
}

/// [table] as it comes back from a memory: rounded to the format.
WarpTable storedTable(WarpTable table, WarpModelCaps caps) =>
    decodeTable(blockOfTable(table, caps), WarpEncoding.triple, caps.bits);
