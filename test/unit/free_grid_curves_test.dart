import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_curves.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';

final _stored = DateTime.utc(2026, 11, 28, 10, 5, 7);

WarpCurves _curves(int columns, int rows) => WarpCurves.straight(columns, rows)
    .withEdge(
      vertical: false,
      row: 1,
      column: 0,
      curve: const WarpEdgeCurve(
        h1x: 106.666667,
        h1y: -3.14159,
        h2x: -106.664,
        h2y: 0,
      ),
    )
    .withEdge(
      vertical: true,
      row: 0,
      column: 2,
      curve: const WarpEdgeCurve(h1x: 0, h1y: 133.333, h2x: 12.5, h2y: -66.6),
    );

FreeGridMemoryCurves _memory({
  DateTime? storedAt,
  int columns = 3,
  int rows = 3,
  WarpCurves? curves,
}) => FreeGridMemoryCurves(
  storedAt: storedAt ?? _stored,
  columns: columns,
  rows: rows,
  curves: curves ?? _curves(columns, rows),
);

void main() {
  group('the project field', () {
    test('curves round trip', () {
      var field = FreeGridCurves.withMemory(null, WarpSlot.pc1, _memory());
      field = FreeGridCurves.withMemory(
        field,
        WarpSlot.pc3,
        _memory(columns: 9, rows: 7, storedAt: DateTime.utc(2026, 11, 29, 8)),
      );
      final json = jsonDecode(jsonEncode(field!.toJson()));
      final back = FreeGridCurves.fromJson(json);

      expect(back[WarpSlot.pc2], isNull);
      for (final slot in [WarpSlot.pc1, WarpSlot.pc3]) {
        final a = field[slot]!;
        final b = back[slot]!;
        expect(b.storedAt, a.storedAt);
        expect(b.storedAt.isUtc, isTrue);
        expect(b.columns, a.columns);
        expect(b.rows, a.rows);
        expect(b.curves.curvedCount, 2);
      }
      // The handles come back rounded to 0.01 px.
      expect(
        back[WarpSlot.pc1]!.curves.hor[1][0],
        const WarpEdgeCurve(h1x: 106.67, h1y: -3.14, h2x: -106.66, h2y: 0),
      );
      expect(
        back[WarpSlot.pc1]!.curves.ver[0][2],
        const WarpEdgeCurve(h1x: 0, h1y: 133.33, h2x: 12.5, h2y: -66.6),
      );
      // Reading what was written gives the same field again.
      expect(FreeGridCurves.fromJson(back.toJson()), back);
    });

    test('the JSON says which memory, size, time and edges', () {
      final field = FreeGridCurves.withMemory(null, WarpSlot.pc2, _memory())!;
      final json = field.toJson();
      expect(json.keys, ['pc2']);
      final pc2 = json['pc2']! as Map<String, Object?>;
      expect(pc2['storedAt'], '2026-11-28T10:05:07.000Z');
      expect(pc2['columns'], 3);
      expect(pc2['rows'], 3);
      expect(pc2['hor'], [
        [null, null],
        [
          [106.67, -3.14, -106.66, 0],
          null,
        ],
        [null, null],
      ]);
      expect(pc2['ver'], [
        [
          null,
          null,
          [0, 133.33, 12.5, -66.6],
        ],
        [null, null, null],
      ]);
    });

    test('a memory without curved edges has no entry', () {
      var field = FreeGridCurves.withMemory(null, WarpSlot.pc1, _memory());
      expect(field, isNotNull);
      final straight = _memory(curves: WarpCurves.straight(3, 3));
      expect(
        FreeGridCurves.withMemory(null, WarpSlot.pc1, straight),
        isNull,
        reason: 'nothing to keep',
      );
      field = FreeGridCurves.withMemory(field, WarpSlot.pc1, straight);
      expect(field, isNull, reason: 'the last memory cleared leaves no field');

      final two = FreeGridCurves.withMemory(
        FreeGridCurves.withMemory(null, WarpSlot.pc1, _memory()),
        WarpSlot.pc2,
        _memory(),
      );
      final one = FreeGridCurves.withMemory(two, WarpSlot.pc1, null);
      expect(one![WarpSlot.pc1], isNull);
      expect(one[WarpSlot.pc2], isNotNull);
    });

    test('equal fields are equal', () {
      final a = FreeGridCurves.withMemory(null, WarpSlot.pc1, _memory());
      final b = FreeGridCurves.withMemory(null, WarpSlot.pc1, _memory());
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          FreeGridCurves.withMemory(
            null,
            WarpSlot.pc1,
            _memory(storedAt: DateTime.utc(2026, 11, 28, 10, 5, 8)),
          ),
        ),
      );
    });

    test('a 2 x 2 memory round trips, a 1 x 1 one is refused', () {
      final two = _memory(
        columns: 2,
        rows: 2,
        curves: WarpCurves.straight(2, 2).withEdge(
          vertical: false,
          row: 0,
          column: 0,
          curve: const WarpEdgeCurve(h1x: 10, h1y: 5, h2x: -10, h2y: 5),
        ),
      );
      final field = FreeGridCurves.withMemory(null, WarpSlot.pc1, two)!;
      final back = FreeGridCurves.fromJson(jsonDecode(jsonEncode(field)));
      expect((back[WarpSlot.pc1]!.columns, back[WarpSlot.pc1]!.rows), (2, 2));
      expect(back[WarpSlot.pc1]!.curves.curvedCount, 1);
      final json =
          jsonDecode(jsonEncode(field.toJson())) as Map<String, Object?>;
      (json['pc1']! as Map<String, Object?>)['columns'] = 1;
      expect(() => FreeGridCurves.fromJson(json), throwsFormatException);
    });

    test('bad fields throw a FormatException', () {
      final good = FreeGridCurves.withMemory(
        null,
        WarpSlot.pc1,
        _memory(),
      )!.toJson();
      Map<String, Object?> pc1([void Function(Map<String, Object?>)? edit]) {
        final copy =
            jsonDecode(jsonEncode(good['pc1'])) as Map<String, Object?>;
        edit?.call(copy);
        return {'pc1': copy};
      }

      final bad = <String, Object?>{
        'not an object': 'oops',
        'empty': <String, Object?>{},
        'time': pc1((m) => m['storedAt'] = 'yesterday'),
        'local time': pc1((m) => m['storedAt'] = '2026-11-28T10:05:07'),
        'size': pc1((m) => m['columns'] = 40),
        'size type': pc1((m) => m['rows'] = '3'),
        'hor shape': pc1((m) => m['hor'] = [[]]),
        'edge shape': pc1(
          (m) => m['ver'] = [
            [
              null,
              null,
              [1, 2, 3],
            ],
            [null, null, null],
          ],
        ),
        'edge value': pc1(
          (m) => m['ver'] = [
            [
              null,
              null,
              ['a', 2, 3, 4],
            ],
            [null, null, null],
          ],
        ),
        'no curve': pc1((m) {
          m['hor'] = WarpCurves.straight(3, 3).hor;
          m['ver'] = WarpCurves.straight(3, 3).ver;
        }),
      };
      for (final MapEntry(:key, :value) in bad.entries) {
        expect(
          () => FreeGridCurves.fromJson(value),
          throwsFormatException,
          reason: key,
        );
      }
    });
  });

  test('curves used only when stored time and grid size match', () {
    final field = FreeGridCurves.withMemory(
      null,
      WarpSlot.pc1,
      _memory(columns: 9, rows: 7),
    );
    final curves = field![WarpSlot.pc1]!.curves;

    expect(curvesForMemory(field, WarpSlot.pc1, _stored, 9, 7), curves);
    // The same moment in another zone is the same stored time.
    expect(
      curvesForMemory(field, WarpSlot.pc1, _stored.toLocal(), 9, 7),
      curves,
    );
    expect(
      curvesForMemory(
        field,
        WarpSlot.pc1,
        _stored.add(const Duration(seconds: 1)),
        9,
        7,
      ),
      isNull,
      reason: 'stored again since',
    );
    expect(curvesForMemory(field, WarpSlot.pc1, _stored, 9, 9), isNull);
    expect(curvesForMemory(field, WarpSlot.pc1, _stored, 7, 7), isNull);
    expect(curvesForMemory(field, WarpSlot.pc2, _stored, 9, 7), isNull);
    expect(curvesForMemory(field, WarpSlot.pc1, null, 9, 7), isNull);
    expect(curvesForMemory(null, WarpSlot.pc1, _stored, 9, 7), isNull);
  });
}
