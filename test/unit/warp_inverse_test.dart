import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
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

WarpTable _inverse(WarpTable full) =>
    invertedWorkingTable(full, _g, _caps.bits);

/// The control points of a neutral grid, turned by [degrees] around the
/// centre of the panel.
List<(double, double)> _points(int columns, int rows, {double degrees = 0}) {
  final a = degrees * math.pi / 180;
  return [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < columns; c++)
        () {
          final x = c / (columns - 1) * 1920 - 960;
          final y = r / (rows - 1) * 1200 - 600;
          return (
            960 + x * math.cos(a) - y * math.sin(a),
            600 + x * math.sin(a) + y * math.cos(a),
          );
        }(),
  ];
}

final List<(double, double)> _neutralPoints = _points(3, 3);

/// The full table of a grid. The reference values were taken from tables
/// rounded to 1/256 px, so this one is too.
WarpTable _table(
  List<(double, double)> points, {
  int columns = 3,
  int rows = 3,
}) {
  final table = tableFromControlGrid(
    WarpControlGrid(
      columns: columns,
      rows: rows,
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

List<(double, double)> _moved(
  Map<int, (double, double)> by, {
  double degrees = 0,
}) => [
  for (final (i, (x, y)) in _points(3, 3, degrees: degrees).indexed)
    (x + (by[i]?.$1 ?? 0), y + (by[i]?.$2 ?? 0)),
];

/// How far the bent grid of [full], taken at ([x], [y]), is from the node
/// ([c], [r]). A place off the panel shows nothing: infinitely far.
double _forwardError(WarpTable full, double x, double y, int c, int r) {
  const slack = 0.01;
  if (x < -slack || y < -slack || x > 1920 + slack || y > 1200 + slack) {
    return double.infinity;
  }
  final at = sampleWarpPlane(
    full.planes.single,
    x.clamp(0, 1920),
    y.clamp(0, 1200),
    _g,
  );
  final dx = at.x - c * 16;
  final dy = at.y - r * 16;
  return math.sqrt(dx * dx + dy * dy);
}

/// How far the nominal place ([x], [y]), taken through the projective map from
/// its own cell to the bent one, is from the node ([c], [r]): 0 when the place
/// came from the cell that holds the node. Infinite for a place off the panel.
double _cellError(WarpTable full, double x, double y, int c, int r) {
  if (x < -0.01 || y < -0.01 || x > 1920.01 || y > 1200.01) {
    return double.infinity;
  }
  final p = full.planes.single;
  final i = (x / 16).floor().clamp(0, 119);
  final j = (y / 16).floor().clamp(0, 74);
  final (u, v) = (x / 16 - i, y / 16 - j);
  final (x0, y0) = (p.x(i, j), p.y(i, j));
  final (x1, y1) = (p.x(i + 1, j), p.y(i + 1, j));
  final (x2, y2) = (p.x(i + 1, j + 1), p.y(i + 1, j + 1));
  final (x3, y3) = (p.x(i, j + 1), p.y(i, j + 1));
  final (sx, sy) = (x0 - x1 + x2 - x3, y0 - y1 + y2 - y3);
  final (ax, ay, bx, by) = (x1 - x2, y1 - y2, x3 - x2, y3 - y2);
  final d = ax * by - bx * ay;
  final g = (sx * by - bx * sy) / d;
  final h = (ax * sy - sx * ay) / d;
  final w = g * u + h * v + 1;
  final px = ((x1 - x0 + g * x1) * u + (x3 - x0 + h * x3) * v + x0) / w;
  final py = ((y1 - y0 + g * y1) * u + (y3 - y0 + h * y3) * v + y0) / w;
  return math.sqrt(math.pow(px - c * 16, 2) + math.pow(py - r * 16, 2));
}

/// Which nodes some bent cell of [full] holds, by the two triangles of each
/// cell: worked out on its own, not with the search under test. Null for a
/// node so near to the outline that it can be called either way.
List<bool?> _held(WarpTable full) {
  final p = full.planes.single;
  final held = List<bool?>.filled(121 * 76, false);
  double side((double, double) a, (double, double) b, double x, double y) {
    final dx = b.$1 - a.$1;
    final dy = b.$2 - a.$2;
    return (dx * (y - a.$2) - dy * (x - a.$1)) / math.sqrt(dx * dx + dy * dy);
  }

  for (var j = 0; j < 75; j++) {
    for (var i = 0; i < 120; i++) {
      final corners = [
        for (final (c, r) in [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)])
          (p.x(c, r), p.y(c, r)),
      ];
      final xs = corners.map((q) => q.$1);
      final ys = corners.map((q) => q.$2);
      final c0 = math.max(0, (xs.reduce(math.min) / 16).floor());
      final c1 = math.min(120, (xs.reduce(math.max) / 16).ceil());
      final r0 = math.max(0, (ys.reduce(math.min) / 16).floor());
      final r1 = math.min(75, (ys.reduce(math.max) / 16).ceil());
      for (var r = r0; r <= r1; r++) {
        for (var c = c0; c <= c1; c++) {
          final n = r * 121 + c;
          for (final (a, b, d) in [(0, 1, 2), (0, 2, 3)]) {
            final inner = [
              side(corners[a], corners[b], c * 16.0, r * 16.0),
              side(corners[b], corners[d], c * 16.0, r * 16.0),
              side(corners[d], corners[a], c * 16.0, r * 16.0),
            ].reduce(math.min);
            if (inner >= 0) {
              held[n] = true;
            } else if (inner > -0.05 && held[n] == false) {
              held[n] = null;
            }
          }
        }
      }
    }
  }
  return held;
}

/// How far ([x], [y]) is outside the bent grid of [full]; 0 inside.
double _outside(WarpTable full, double x, double y) {
  final p = full.planes.single;
  final outline = [
    for (var i = 0; i < 120; i++) (p.x(i, 0), p.y(i, 0)),
    for (var j = 0; j < 75; j++) (p.x(120, j), p.y(120, j)),
    for (var i = 120; i > 0; i--) (p.x(i, 75), p.y(i, 75)),
    for (var j = 75; j > 0; j--) (p.x(0, j), p.y(0, j)),
  ];
  var nearest = double.infinity;
  var inside = false;
  for (final (k, (ax, ay)) in outline.indexed) {
    final (bx, by) = outline[(k + 1) % outline.length];
    final (dx, dy) = (bx - ax, by - ay);
    final s = (((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)).clamp(
      0.0,
      1.0,
    );
    final (ox, oy) = (x - ax - s * dx, y - ay - s * dy);
    nearest = math.min(nearest, math.sqrt(ox * ox + oy * oy));
    if ((ay > y) != (by > y) && x < ax + (y - ay) * dx / dy) inside = !inside;
  }
  return inside ? 0 : nearest;
}

/// Points between the nodes, more than a step outside the picture, that show
/// picture from more than a step inside the panel. The projector goes from
/// node to node in a straight line.
int _ghostsBetween(WarpTable full, WarpTable inverse, List<bool?> held) {
  final p = inverse.planes.single;
  var ghosts = 0;
  for (var r = 0; r < 75; r++) {
    for (var c = 0; c < 120; c++) {
      final n = r * 121 + c;
      if ([n, n + 1, n + 121, n + 122].every((k) => held[k] ?? false)) continue;
      for (final (u, v) in [(.5, .5), (.5, .0), (.0, .5), (.25, .75)]) {
        double at(double Function(int, int) f) =>
            (1 - v) * ((1 - u) * f(c, r) + u * f(c + 1, r)) +
            v * ((1 - u) * f(c, r + 1) + u * f(c + 1, r + 1));
        final (x, y) = (at(p.x), at(p.y));
        if ([x, y, 1920 - x, 1200 - y].reduce(math.min) <= 16) continue;
        if (_outside(full, (c + u) * 16, (r + v) * 16) > 16) ghosts++;
      }
    }
  }
  return ghosts;
}

/// Holds [inverse] against [full] over the whole panel. `worst`: the largest
/// [_forwardError] of a node that a cell holds. `ghosts`: nodes that no cell
/// holds and that show a piece of the picture all the same, and the
/// [_ghostsBetween] them.
({double worst, int ghosts}) _judge(WarpTable full, WarpTable inverse) {
  final held = _held(full);
  final p = inverse.planes.single;
  var worst = 0.0;
  var ghosts = 0;
  for (var r = 0; r < 76; r++) {
    for (var c = 0; c < 121; c++) {
      final x = p.x(c, r);
      final y = p.y(c, r);
      switch (held[r * 121 + c]) {
        case true:
          worst = math.max(worst, _forwardError(full, x, y, c, r));
        case false when x > 0 && y > 0 && x < 1920 && y < 1200:
          ghosts++;
        case _:
          break;
      }
    }
  }
  return (worst: worst, ghosts: ghosts + _ghostsBetween(full, inverse, held));
}

/// How many cells of [full] on the panel are not convex.
int _concaveCells(WarpTable full) {
  final p = full.planes.single;
  var count = 0;
  for (var j = 0; j < 75; j++) {
    for (var i = 0; i < 120; i++) {
      final q = [
        for (final (c, r) in [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)])
          (p.x(c, r), p.y(c, r)),
      ];
      final convex = [
        for (var k = 0; k < 4; k++)
          () {
            final (a, b, c) = (q[k], q[(k + 1) % 4], q[(k + 2) % 4]);
            return (b.$1 - a.$1) * (c.$2 - b.$2) -
                    (b.$2 - a.$2) * (c.$1 - b.$1) >
                0;
          }(),
      ];
      if (convex.contains(false)) count++;
    }
  }
  return count;
}

/// Encodes [inverse] as a Store does: throws when a value does not fit.
void _encode(WarpTable inverse) {
  expect(checkWarpEncodable(inverse, _caps.bits, fpgaTable: true).ok, isTrue);
  encodeTable(inverse, fpgaEncodingFor(inverse, bits: _caps.bits), _caps.bits);
}

void _invertInIsolate((SendPort, List<(double, double)>) job) {
  final (port, points) = job;
  port.send(_inverse(_table(points)).planes.single.points);
}

/// The inverse of a 3 x 3 grid, made in an isolate that is killed when it does
/// not come to an end: the test then fails and does not hang.
Future<WarpTable> _inverseInTime(List<(double, double)> points) async {
  final port = ReceivePort();
  final isolate = await Isolate.spawn(_invertInIsolate, (
    port.sendPort,
    points,
  ));
  try {
    final values = await port.first.timeout(const Duration(seconds: 20));
    return WarpTable(
      columns: _g.columns,
      rows: _g.rows,
      header: defaultWarpHeader(1, last: 0xA1),
      planes: [
        WarpPlane(
          name: 'W',
          columns: _g.columns,
          rows: _g.rows,
          points: values as Float64List,
        ),
      ],
    );
  } on TimeoutException {
    fail('the search for a cell does not end');
  } finally {
    isolate.kill(priority: Isolate.immediate);
    port.close();
  }
}

void main() {
  group('the inverted working table', () {
    test('of a neutral table is the neutral table, exactly', () {
      final neutral = identityWarpTable(_g);
      final inverse = _inverse(neutral);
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
        final full = _table([
          for (final p in spec['points']! as List)
            (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()),
        ]);
        final plane = _inverse(full).planes.single;
        final want = spec['inverse']! as List;
        expect(want, hasLength((121 * 76 / every).ceil()));
        var other = 0;
        for (final (i, p) in want.indexed) {
          final node = i * every;
          final c = node % 121;
          final r = node ~/ 121;
          final x = ((p as List)[0] as num).toDouble();
          final y = (p[1] as num).toDouble();
          final (gotX, gotY) = (plane.x(c, r), plane.y(c, r));
          if ((gotX - x).abs() <= 0.002 && (gotY - y).abs() <= 0.002) continue;
          // The reference has some nodes from a cell that does not hold them.
          // Only there another value is right, and it has to be the right one.
          other++;
          final reason = 'node $c, $r: ($gotX, $gotY), reference ($x, $y)';
          expect(
            _cellError(full, x, y, c, r),
            greaterThan(0.01),
            reason: reason,
          );
          expect(
            _cellError(full, gotX, gotY, c, r),
            lessThan(1e-3),
            reason: reason,
          );
        }
        expect(other, lessThan(want.length / 5));
      });
    }

    test('forward again is the node itself', () {
      // The map inside a cell is projective, the picture of the full table
      // bilinear: at the creases next to a control point that moved far they
      // are a little apart.
      for (final (by, tolerance) in [
        (<int, (double, double)>{}, 1e-9),
        ({4: (40.0, 30.0)}, 0.6),
        ({4: (300.0, -200.0)}, 0.6),
        // The walk through the cells alone puts nodes far off here.
        ({4: (-517.0, 207.0)}, 0.6),
        ({0: (120.0, 80.0), 8: (-200.0, -110.0)}, 0.2),
        ({0: (-300.0, -200.0), 8: (400.0, 300.0)}, 0.3),
      ]) {
        final full = _table(_moved(by));
        final judged = _judge(full, _inverse(full));
        expect(judged.worst, lessThanOrEqualTo(tolerance), reason: '$by');
        expect(judged.ghosts, 0, reason: '$by');
      }
    });

    for (final (what, points) in [
      (
        'two points of the bottom edge moved',
        _moved({6: (306.0, 379.0), 7: (327.0, -339.0)}),
      ),
      (
        'turned by 10 degrees, one point moved',
        _moved({7: (-373.0, -392.0)}, degrees: 10),
      ),
      (
        'turned by 20 degrees, one point moved',
        _moved({7: (-375.0, 115.0)}, degrees: 20),
      ),
    ]) {
      test('the search comes to an end: $what', () async {
        final full = _table(points);
        final inverse = await _inverseInTime(points);
        final judged = _judge(full, inverse);
        expect(judged.worst, lessThan(1));
        expect(judged.ghosts, 0);
        _encode(inverse);
      });
    }

    test('a picture far from the edge still fits the format', () {
      // The left column pulled in by 600 px.
      final narrow = _table(
        _moved({0: (600.0, 0.0), 3: (600.0, 0.0), 6: (600.0, 0.0)}),
      );
      final inverse = _inverse(narrow);
      _encode(inverse);
      expect(_judge(narrow, inverse).ghosts, 0);

      // Shrunk to a fifth: the corners come from more than 1024 px outside,
      // which is as far as the format goes.
      final small = _table([
        for (final (x, y) in _neutralPoints)
          (960 + (x - 960) / 5, 600 + (y - 600) / 5),
      ]);
      final corners = _inverse(small);
      _encode(corners);
      final plane = corners.planes.single;
      expect((plane.x(0, 0), plane.y(0, 0)), (-1024.0, -1024.0));
      expect((plane.x(120, 75), plane.y(120, 75)), (3071.9375, 3071.9375));
      final judged = _judge(small, corners);
      expect(judged.worst, lessThan(0.1));
      expect(judged.ghosts, 0);
    });

    test('a cell that is not convex goes by its two triangles', () {
      // Column 2, row 17 of a 33 x 21 grid, moved until the cell above it is
      // no longer convex.
      final points = _points(33, 21);
      final (x, y) = points[16 * 33 + 1];
      points[16 * 33 + 1] = (x + 30, y + 38);
      final full = _table(points, columns: 33, rows: 21);
      expect(warpTableFolds(full, _g), isFalse);
      expect(_concaveCells(full), greaterThan(0));
      final inverse = _inverse(full);
      _encode(inverse);
      final judged = _judge(full, inverse);
      expect(judged.worst, lessThan(9));
      expect(judged.ghosts, 0);

      // One cell of the table by hand: the top left corner goes out and the
      // bottom right one in, past the line between the other two. The node at
      // (960, 480) then lies in the one or in the other triangle.
      for (final (topLeft, bottomRight, u, v) in [
        ((-4, -6), (-12, -8), 104 / 232, 96 / 232),
        ((-6, -4), (-8, -12), 96 / 232, 104 / 232),
      ]) {
        final bent = identityWarpTable(_g);
        final values = bent.planes.single.points;
        for (final (c, r, by) in [(60, 30, topLeft), (61, 31, bottomRight)]) {
          values[(r * _g.columns + c) * 2] += by.$1;
          values[(r * _g.columns + c) * 2 + 1] += by.$2;
        }
        expect(_concaveCells(bent), greaterThan(0));
        final plane = _inverse(bent).planes.single;
        expect(plane.x(60, 30), closeTo(960 + 16 * u, 1e-9));
        expect(plane.y(60, 30), closeTo(480 + 16 * v, 1e-9));
      }
    });

    test('a picture with a corner pulled in stays black around it', () {
      // The map of the last cell of the walk has its vanishing line there.
      for (final by in [150.0, 250.0, 350.0, 450.0]) {
        final full = _table(_moved({8: (-by, -by)}));
        if (warpTableFolds(full, _g)) continue;
        final judged = _judge(full, _inverse(full));
        expect(judged.ghosts, 0, reason: '$by');
      }
    });

    test('every grid that does not fold has a right one', () {
      final random = math.Random(20261224);
      (double, double) by((double, double) p, double most) => (
        p.$1 + (random.nextDouble() * 2 - 1) * most,
        p.$2 + (random.nextDouble() * 2 - 1) * most,
      );
      List<(double, double)> all(int columns, int rows, double most) => [
        for (final p in _points(columns, rows)) by(p, most),
      ];
      List<(double, double)> few(int columns, int rows, int n, double most) {
        final points = _points(columns, rows);
        for (var i = 0; i < n; i++) {
          final k = random.nextInt(points.length);
          points[k] = by(points[k], most);
        }
        return points;
      }

      List<(double, double)> one(double degrees, double most) {
        final points = _points(3, 3, degrees: degrees);
        final k = random.nextInt(9);
        return points..[k] = by(points[k], most);
      }

      // Grids with a cell that is not convex.
      var concave = 0;
      for (final (name, columns, rows, make, tolerance) in [
        // The tolerance is in px of the panel; a cell of the table is 16 px.
        ('3 x 3, one point', 3, 3, () => one(0, 600), 1.0),
        ('3 x 3, turned, one point', 3, 3, () => one(20, 400), 1.0),
        ('3 x 3, all points', 3, 3, () => all(3, 3, 250), 1.0),
        ('9 x 7, all points', 9, 7, () => all(9, 7, 60), 2.0),
        ('17 x 11, all points', 17, 11, () => all(17, 11, 25), 2.0),
        ('33 x 21, all points', 33, 21, () => all(33, 21, 14), 3.0),
        // So far that most of them fold.
        ('2 x 2, near to folding', 2, 2, () => all(2, 2, 600), 1.0),
        ('3 x 3, near to folding', 3, 3, () => all(3, 3, 450), 2.0),
        ('5 x 5, near to folding', 5, 5, () => all(5, 5, 170), 7.0),
        ('9 x 7, near to folding', 9, 7, () => all(9, 7, 90), 5.0),
        ('17 x 11, near to folding', 17, 11, () => few(17, 11, 12, 70), 6.0),
        ('33 x 21, near to folding', 33, 21, () => few(33, 21, 24, 42), 10.0),
      ]) {
        var worst = 0.0;
        for (var grids = 0; grids < 50;) {
          final full = _table(make(), columns: columns, rows: rows);
          if (warpTableFolds(full, _g)) continue;
          grids++;
          final inverse = _inverse(full);
          _encode(inverse);
          final judged = _judge(full, inverse);
          worst = math.max(worst, judged.worst);
          expect(judged.ghosts, 0, reason: '$name, grid $grids');
          if (_concaveCells(full) > 0) concave++;
        }
        expect(worst, lessThan(tolerance), reason: name);
      }
      expect(concave, greaterThan(20));
    });

    test('nodes outside the panel stay neutral', () {
      final plane = _inverse(_table(_moved({4: (100, 60), 8: (-90, -70)})))
          .planes
          .single;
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
      final inverse = _inverse(
        WarpTable(
          columns: full.columns,
          rows: full.rows,
          header: header,
          planes: full.planes,
        ),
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
      final inverse = _inverse(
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
      );
      expect(inverse.header, defaultWarpHeader(3, last: 0xA1));
      expect(inverse.planes.map((p) => p.name), ['R', 'G', 'B']);
      for (final (i, t) in shapes.indexed) {
        expect(inverse.planes[i].points, _inverse(t).planes.single.points);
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
        final full = _table(_moved(by));
        expect(
          () => _inverse(full),
          throwsA(
            isA<WarpNoInverseException>().having(
              (e) => e.folded,
              'folded',
              isTrue,
            ),
          ),
          reason: '$by',
        );
        expect(warpTableFolds(full, _g), isTrue, reason: '$by');
      }
      expect(warpTableFolds(_table(_moved({4: (300, 200)})), _g), isFalse);
    });

    test('a value that is no number has none', () {
      final full = _table(_neutralPoints);
      full.planes.single.points[4000] = double.nan;
      expect(() => _inverse(full), throwsA(isA<WarpNoInverseException>()));
    });

    test('a value that does not fit the format after all has none', () {
      // A panel wider than the format: even the neutral nodes are past it.
      final wide = lookupWarpModelCaps('001c_00_26')!.geometry;
      expect(
        () => invertedWorkingTable(identityWarpTable(wide), wide, 4),
        throwsA(
          isA<WarpNoInverseException>().having(
            (e) => e.folded,
            'folded',
            isFalse,
          ),
        ),
      );
    });

    test('a table that ends short of the panel has none', () {
      final full = WarpTable(
        columns: _g.columns,
        rows: 20,
        header: defaultWarpHeader(1),
        planes: [
          WarpPlane.generate(
            name: 'W',
            columns: _g.columns,
            rows: 20,
            point: (c, r) => (c * 16.0, r * 16.0),
          ),
        ],
      );
      expect(
        () => _inverse(full),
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

  group('the working table of a model', () {
    test('is inverted, plain or none', () {
      final full = _table(_moved({4: (40, 30)}));
      expect(
        workingTableFor(full, _caps)!.planes.single.points,
        _inverse(full).planes.single.points,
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

    test('only a model with the inverted one can lack it', () {
      final folded = _table(_moved({4: (1100, 0)}));
      expect(whyNoWorkingTable(folded, _caps)!.folded, isTrue);
      expect(whyNoWorkingTable(_table(_neutralPoints), _caps), isNull);
      final plain = lookupWarpModelCaps('000b_00_26')!;
      expect(whyNoWorkingTable(folded, plain), isNull);
    });
  });
}
