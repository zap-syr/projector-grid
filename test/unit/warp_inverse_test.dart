import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_inverse.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

// 1920 x 1200, step 16: 121 x 76 nodes on the panel, 128 x 78 in the table.
final WarpModelCaps _caps = lookupWarpModelCaps('6e_00_26')!;
final WarpGeometry _g = _caps.geometry;

const _neutralPoints = <(double, double)>[
  (0, 0),
  (960, 0),
  (1920, 0),
  (0, 600),
  (960, 600),
  (1920, 600),
  (0, 1200),
  (960, 1200),
  (1920, 1200),
];

/// The full table of a 3 x 3 grid. The reference values were taken from
/// tables rounded to 1/256 px, so this one is too.
WarpTable _table(List<(double, double)> points) {
  final table = tableFromControlGrid(
    WarpControlGrid(
      columns: 3,
      rows: 3,
      panelWidth: 1920,
      panelHeight: 1200,
      points: Float64List.fromList([
        for (final (x, y) in points) ...[x, y],
      ]),
    ),
    _g,
  );
  final values = table.planes.single.points;
  for (var i = 0; i < values.length; i++) {
    values[i] = warpRound(values[i], 256) / 256;
  }
  return table;
}

List<(double, double)> _moved(Map<int, (double, double)> by) => [
  for (final (i, (x, y)) in _neutralPoints.indexed)
    (x + (by[i]?.$1 ?? 0), y + (by[i]?.$2 ?? 0)),
];

/// How far the bent grid of [full], taken at each node of [inverse], is from
/// the node itself, where the inverse lies on the panel.
double _worstForwardAgain(WarpTable full, WarpTable inverse) {
  var worst = 0.0;
  final plane = inverse.planes.single;
  for (var r = 0; r <= _g.lastInsideRow; r++) {
    for (var c = 0; c <= _g.lastInsideColumn; c++) {
      final x = plane.x(c, r);
      final y = plane.y(c, r);
      if (x < 0 || y < 0 || x > 1920 || y > 1200) continue;
      final at = sampleWarpPlane(full.planes.single, x, y, _g);
      final dx = at.x - c * 16;
      final dy = at.y - r * 16;
      worst = math.max(worst, math.sqrt(dx * dx + dy * dy));
    }
  }
  return worst;
}

void main() {
  group('the inverted working table', () {
    test('of a neutral table is the neutral table, exactly', () {
      final neutral = identityWarpTable(_g);
      final inverse = invertedWorkingTable(neutral, _g);
      for (final (i, v) in inverse.planes.single.points.indexed) {
        expect(v, closeTo(neutral.planes.single.points[i], 1e-9));
      }
      // Byte for byte what the neutral table is.
      expect(
        encodeTable(inverse, WarpEncoding.word, 4).points,
        encodeTable(neutral, WarpEncoding.word, 4).points,
      );
    });

    final fixture = jsonDecode(
      File('test/fixtures/warp/inverse_vectors.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final every = fixture['every']! as int;
    for (final raw in fixture['cases']! as List) {
      final spec = raw as Map<String, Object?>;
      test('${spec['name']}: the reference values', () {
        final plane = invertedWorkingTable(
          _table([
            for (final p in spec['points']! as List)
              (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
          ]),
          _g,
        ).planes.single;
        final want = spec['inverse']! as List;
        expect(want, hasLength((121 * 76 / every).ceil()));
        for (final (i, p) in want.indexed) {
          final node = i * every;
          final c = node % 121;
          final r = node ~/ 121;
          final (x, y) = ((p as List)[0] as num, p[1] as num);
          expect(plane.x(c, r), closeTo(x, 0.002), reason: 'node $c, $r');
          expect(plane.y(c, r), closeTo(y, 0.002), reason: 'node $c, $r');
        }
      });
    }

    test('forward again is the node itself', () {
      // The map inside a cell is projective, the picture of the full table
      // bilinear: at the creases next to a control point that moved far they
      // are a few px apart.
      for (final (by, tolerance) in [
        (<int, (double, double)>{}, 1e-9),
        ({4: (40.0, 30.0)}, 0.6),
        ({4: (300.0, -200.0)}, 5.4),
        ({0: (120.0, 80.0), 8: (-200.0, -110.0)}, 0.2),
        ({0: (-300.0, -200.0), 8: (400.0, 300.0)}, 0.3),
      ]) {
        final full = _table(_moved(by));
        expect(
          _worstForwardAgain(full, invertedWorkingTable(full, _g)),
          lessThanOrEqualTo(tolerance),
          reason: '$by',
        );
      }
    });

    test('nodes outside the panel stay neutral', () {
      final plane = invertedWorkingTable(
        _table(_moved({4: (100, 60), 8: (-90, -70)})),
        _g,
      ).planes.single;
      for (var r = 0; r < plane.rows; r++) {
        for (var c = 0; c < plane.columns; c++) {
          if (c <= 120 && r <= 75) continue;
          expect((plane.x(c, r), plane.y(c, r)), (c * 16.0, r * 16.0));
        }
      }
    });

    test('the header is kept and ends in the working table marker', () {
      final header = Uint8List.fromList(List.generate(41, (i) => i));
      final full = _table(_neutralPoints);
      final inverse = invertedWorkingTable(
        WarpTable(
          columns: full.columns,
          rows: full.rows,
          header: header,
          planes: full.planes,
        ),
        _g,
      );
      expect(inverse.header.sublist(0, 40), header.sublist(0, 40));
      expect(inverse.header.last, 0xA1);
    });

    test('three planes are inverted one by one', () {
      final shapes = [
        _table(_neutralPoints),
        _table(_moved({4: (40, 30)})),
        _table(_moved({0: (120, 80)})),
      ];
      final inverse = invertedWorkingTable(
        WarpTable(
          columns: _g.columns,
          rows: _g.rows,
          header: defaultWarpHeader(3),
          planes: [
            for (final (i, t) in shapes.indexed)
              WarpPlane(
                name: 'RGB'[i],
                columns: _g.columns,
                rows: _g.rows,
                points: t.planes.single.points,
              ),
          ],
        ),
        _g,
      );
      expect(inverse.header, defaultWarpHeader(3, last: 0xA1));
      expect(inverse.planes.map((p) => p.name), ['R', 'G', 'B']);
      for (final (i, t) in shapes.indexed) {
        expect(
          inverse.planes[i].points,
          invertedWorkingTable(t, _g).planes.single.points,
        );
      }
    });

    test('a grid that folds has none', () {
      for (final by in [
        {4: (1100.0, 0.0)},
        {0: (1000.0, 0.0)},
        // Mirrored as a whole.
        {
          for (final (i, (x, _)) in _neutralPoints.indexed)
            i: (1920 - 2 * x, 0.0),
        },
        // Squeezed to a line.
        {for (final (i, (x, _)) in _neutralPoints.indexed) i: (960 - x, 0.0)},
      ]) {
        expect(
          () => invertedWorkingTable(_table(_moved(by)), _g),
          throwsA(
            isA<WarpNoInverseException>().having(
              (e) => e.folded,
              'folded',
              isTrue,
            ),
          ),
          reason: '$by',
        );
      }
    });

    test('a value that is no number has none', () {
      final full = _table(_neutralPoints);
      full.planes.single.points[4000] = double.nan;
      expect(
        () => invertedWorkingTable(full, _g),
        throwsA(isA<WarpNoInverseException>()),
      );
    });
  });

  group('the working table of a model', () {
    test('is inverted, plain or none', () {
      final full = _table(_moved({4: (40, 30)}));
      expect(
        workingTableFor(full, _caps)!.planes.single.points,
        invertedWorkingTable(full, _g).planes.single.points,
      );
      final rz12k = lookupWarpModelCaps('59_00_26')!;
      final wide = identityWarpTable(rz12k.geometry);
      expect(
        workingTableFor(wide, rz12k)!.planes.single.points,
        fpgaTableFromFull(wide, rz12k.geometry).planes.single.points,
      );
      final rq13k = lookupWarpModelCaps('5a_00_28')!;
      expect(workingTableFor(identityWarpTable(rq13k.geometry), rq13k), isNull);
    });

    test('an inverse too far out for the format is no inverse', () {
      // A picture shrunk to a fifth: the panel corners come from more than
      // 1024 px outside.
      final full = _table([
        for (final (x, y) in _neutralPoints)
          (960 + (x - 960) / 5, 600 + (y - 600) / 5),
      ]);
      expect(
        invertedWorkingTable(full, _g).planes.single.x(0, 0),
        closeTo(-3840, 2),
      );
      expect(
        () => workingTableFor(full, _caps),
        throwsA(
          isA<WarpNoInverseException>().having(
            (e) => e.folded,
            'folded',
            isFalse,
          ),
        ),
      );
    });
  });
}
