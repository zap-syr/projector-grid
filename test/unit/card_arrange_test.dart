import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/arrange_grid_plan.dart';
import 'package:projector_grid/features/workspace/domain/arrange_rules.dart';
import 'package:projector_grid/features/workspace/domain/card_arrange.dart';
import 'package:projector_grid/features/workspace/domain/card_layout.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

ProjectorNode _n(String id, double x, double y, {String? name, String? ip}) =>
    ProjectorNode(
      id: id,
      name: name ?? 'P$id',
      ipAddress: ip ?? '10.0.0.$id',
      x: x,
      y: y,
    );

/// The result of [command] on [nodes] with nothing else on the canvas.
Map<String, Offset> _run(
  ArrangeCommand command,
  List<ProjectorNode> nodes, {
  List<Rect> others = const [],
  ArrangeGridOptions? grid,
}) {
  final result = arrangeResult(command, nodes, others, grid: grid);
  expect(result, isNotNull);
  return result!;
}

Rect _card(double x, double y) => Rect.fromLTWH(x, y, kCardWidth, kCardHeight);

void main() {
  group('align', () {
    test('align left moves every card to the left edge of the selection', () {
      final result = _run(ArrangeCommand.alignLeft, [
        _n('1', 100, 40),
        _n('2', 160, 180),
        _n('3', 60, 320),
      ]);
      expect(result, {
        '1': const Offset(60, 40),
        '2': const Offset(60, 180),
        '3': const Offset(60, 320),
      });
    });

    test('align right, top and bottom use their own edge of the bounds', () {
      final nodes = [_n('1', 100, 40), _n('2', 400, 300)];
      expect(_run(ArrangeCommand.alignRight, nodes), {
        '1': const Offset(400, 40),
        '2': const Offset(400, 300),
      });
      expect(_run(ArrangeCommand.alignTop, nodes), {
        '1': const Offset(100, 40),
        '2': const Offset(400, 40),
      });
      expect(_run(ArrangeCommand.alignBottom, nodes), {
        '1': const Offset(100, 300),
        '2': const Offset(400, 300),
      });
    });

    test(
      'align horizontal centers uses the centre of the selection bounds',
      () {
        final result = _run(ArrangeCommand.alignHorizontalCenters, [
          _n('1', 40, 40),
          _n('2', 340, 300),
        ]);
        // Bounds 40 to 480, centre 260: a card's left edge is 190.
        expect(result['1'], const Offset(190, 40));
        expect(result['2'], const Offset(190, 300));
      },
    );

    test('align vertical centers uses the centre of the selection bounds', () {
      final result = _run(ArrangeCommand.alignVerticalCenters, [
        _n('1', 40, 40),
        _n('2', 400, 340),
      ]);
      // Bounds 40 to 440, centre 240: a card's top edge is 190.
      expect(result['1'], const Offset(40, 190));
      expect(result['2'], const Offset(400, 190));
    });

    test('centres land on whole pixels', () {
      final result = _run(ArrangeCommand.alignHorizontalCenters, [
        _n('1', 40, 40),
        _n('2', 341, 300),
      ]);
      expect(result['1']!.dx, result['1']!.dx.roundToDouble());
      expect(result['2']!.dx, result['2']!.dx.roundToDouble());
    });

    test('align top on a stacked column spreads the cards side by side 20 px '
        'apart in their old order', () {
      final result = _run(ArrangeCommand.alignTop, [
        _n('1', 60, 40),
        _n('2', 70, 180),
        _n('3', 50, 320),
      ]);
      expect(result['1'], const Offset(60, 40), reason: 'the first stays');
      expect(result['2'], const Offset(220, 40), reason: '20 px past 1');
      expect(result['3'], const Offset(380, 40), reason: '20 px past 2');
    });

    test('align left on a row spreads the cards one under another 40 px '
        'apart', () {
      final result = _run(ArrangeCommand.alignLeft, [
        _n('1', 40, 40),
        _n('2', 200, 40),
        _n('3', 360, 40),
      ]);
      expect(result['1'], const Offset(40, 40));
      expect(result['2'], const Offset(40, 180));
      expect(result['3'], const Offset(40, 320));
    });

    test('a card that overlaps nothing keeps its other-axis place', () {
      final result = _run(ArrangeCommand.alignTop, [
        _n('1', 40, 40),
        _n('2', 100, 200), // overlaps 1 in x once at the same top
        _n('3', 900, 300), // far away: stays at x 900
      ]);
      expect(result['3'], const Offset(900, 40));
    });

    test('a spread that reaches the canvas edge stays one line, pulled '
        'inside', () {
      final result = _run(ArrangeCommand.alignTop, [
        _n('1', 2700, 40),
        _n('2', 2720, 180),
        _n('3', 2740, 320),
      ]);
      // Built at 2700, 2860 and 3020, then moved 160 px left as a block.
      expect(result['1'], const Offset(2540, 40));
      expect(result['2'], const Offset(2700, 40));
      expect(result['3'], const Offset(2860, 40));
    });

    test('a row near the bottom edge aligned left becomes one column', () {
      final result = _run(ArrangeCommand.alignLeft, [
        for (var i = 0; i < 5; i++) _n('$i', 100.0 + i * 200, 2800),
      ]);
      expect({for (final p in result.values) p.dx}, {100.0});
      // 40 px apart one under another, moved up so the column fits.
      expect(
        [for (var i = 0; i < 5; i++) result['$i']!.dy],
        [2340, 2480, 2620, 2760, 2900],
      );
    });

    test('a column near the right edge aligned top becomes one row', () {
      final result = _run(ArrangeCommand.alignTop, [
        for (var i = 0; i < 5; i++) _n('$i', 2800, 100.0 + i * 200),
      ]);
      expect({for (final p in result.values) p.dy}, {100.0});
      expect(
        [for (var i = 0; i < 5; i++) result['$i']!.dx],
        [2220, 2380, 2540, 2700, 2860],
      );
    });

    test('a spread longer than the canvas wraps onto a new line', () {
      // 20 cards side by side need 3180 px: 18 fit, the last two wrap and
      // start at the first card's left, 40 px below the line.
      final result = _run(ArrangeCommand.alignTop, [
        for (var i = 0; i < 20; i++) _n('$i', 40, 40.0 + i * 110),
      ]);
      expect(result['17'], const Offset(40 + 17 * 160, 40));
      expect(result['18'], const Offset(40, 180));
      expect(result['19'], const Offset(200, 180));
    });

    test('a one-under-another spread longer than the canvas wraps to the '
        'right with a 20 px gap', () {
      // 22 cards one under another need 3060 px: 21 fit, the last starts a
      // new column 20 px right of the first.
      final result = _run(ArrangeCommand.alignLeft, [
        for (var i = 0; i < 22; i++) _n('$i', 40.0 + i * 20, 40),
      ]);
      expect(result['20'], const Offset(40, 40 + 20 * 140));
      expect(result['21'], const Offset(40 + 140 + 20, 40));
    });

    test(
      'align left pushes a card touching the one above to the 40 px gap',
      () {
        final touching = _run(ArrangeCommand.alignLeft, [
          _n('3', 360, 40),
          _n('9', 780, 140),
        ]);
        expect(touching, {
          '3': const Offset(360, 40),
          '9': const Offset(360, 180),
        });
        final sixtyApart = _run(ArrangeCommand.alignLeft, [
          _n('3', 360, 40),
          _n('9', 780, 200),
        ]);
        expect(sixtyApart, {
          '3': const Offset(360, 40),
          '9': const Offset(360, 200),
        });
      },
    );

    test('align left pushes a card 0 to 39 px below another to the 40 px '
        'gap', () {
      for (final gap in [0.0, 1.0, 20.0, 39.0]) {
        final result = _run(ArrangeCommand.alignLeft, [
          _n('1', 360, 40),
          _n('2', 780, 40 + kCardHeight + gap),
        ]);
        expect(result['1'], const Offset(360, 40), reason: 'gap $gap');
        expect(result['2'], const Offset(360, 180), reason: 'gap $gap');
      }
    });

    test('align left keeps a card 40 px or more away where it is', () {
      for (final gap in [40.0, 41.0, 100.0]) {
        final y = 40 + kCardHeight + gap;
        final result = _run(ArrangeCommand.alignLeft, [
          _n('1', 360, 40),
          _n('2', 780, y),
        ]);
        expect(result['1'], const Offset(360, 40), reason: 'gap $gap');
        expect(result['2'], Offset(360, y), reason: 'gap $gap');
      }
    });

    test('a push that closes a gap cascades to the next card', () {
      final three = _run(ArrangeCommand.alignLeft, [
        _n('3', 360, 40),
        _n('9', 780, 140),
        _n('6', 580, 280),
      ]);
      expect(three, {
        '3': const Offset(360, 40),
        '6': const Offset(360, 280),
        '9': const Offset(360, 420),
      });
      final four = _run(ArrangeCommand.alignLeft, [
        _n('1', 100, 40),
        _n('2', 500, 100),
        _n('3', 900, 200),
        _n('4', 1300, 360),
      ]);
      expect(four, {
        '1': const Offset(100, 40),
        '2': const Offset(100, 180),
        '3': const Offset(100, 320),
        '4': const Offset(100, 460),
      });
    });

    test('align top pushes a card closer than 20 px to the side gap', () {
      for (final gap in [0.0, 10.0, 19.0]) {
        final result = _run(ArrangeCommand.alignTop, [
          _n('1', 100, 40),
          _n('2', 100 + kCardWidth + gap, 300),
        ]);
        expect(result['1'], const Offset(100, 40), reason: 'gap $gap');
        expect(result['2'], const Offset(260, 40), reason: 'gap $gap');
      }
      for (final gap in [20.0, 30.0]) {
        final x = 100 + kCardWidth + gap;
        final result = _run(ArrangeCommand.alignTop, [
          _n('1', 100, 40),
          _n('2', x, 300),
        ]);
        expect(result['2'], Offset(x, 40), reason: 'gap $gap');
      }
    });

    test('vertical centers, horizontal centers and right use the same gap '
        'rule', () {
      final side = _run(ArrangeCommand.alignVerticalCenters, [
        _n('1', 100, 40),
        _n('2', 240, 300),
      ]);
      // Bounds 40 to 400, centre 220: top edge 170; 2 touches 1, so 260.
      expect(side['1'], const Offset(100, 170));
      expect(side['2'], const Offset(260, 170));
      final centers = _run(ArrangeCommand.alignHorizontalCenters, [
        _n('1', 360, 40),
        _n('2', 780, 140),
      ]);
      // Bounds 360 to 920, centre 640: left edge 570.
      expect(centers['1'], const Offset(570, 40));
      expect(centers['2'], const Offset(570, 180));
      final right = _run(ArrangeCommand.alignRight, [
        _n('1', 360, 40),
        _n('2', 780, 140),
      ]);
      expect(right['1'], const Offset(780, 40));
      expect(right['2'], const Offset(780, 180));
    });

    test('unselected cards never move and are not in the result', () {
      final result = _run(
        ArrangeCommand.alignLeft,
        [_n('1', 100, 40), _n('2', 160, 180)],
        others: [_card(900, 500)],
      );
      expect(result.keys.toSet(), {'1', '2'});
    });
  });

  group('distribute', () {
    test('distribute horizontally keeps the outer cards and gives equal '
        'gaps', () {
      final result = _run(ArrangeCommand.distributeHorizontally, [
        _n('1', 100, 40),
        _n('2', 150, 60),
        _n('3', 600, 50),
        _n('4', 820, 70),
      ]);
      expect(result['1'], const Offset(100, 40));
      expect(result['2'], const Offset(340, 60), reason: 'y stays');
      expect(result['3'], const Offset(580, 50));
      expect(result['4'], const Offset(820, 70));
    });

    test('distribute orders by position, not by the order of the list', () {
      final result = _run(ArrangeCommand.distributeHorizontally, [
        _n('4', 820, 40),
        _n('2', 150, 40),
        _n('1', 100, 40),
        _n('3', 600, 40),
      ]);
      expect(result['2']!.dx, 340);
      expect(result['3']!.dx, 580);
    });

    test('distribute gives the leftover pixels to the first gaps', () {
      // Span: 4 cards of 140 and 301 px of room over 3 gaps.
      final result = _run(ArrangeCommand.distributeHorizontally, [
        _n('1', 100, 40),
        _n('2', 200, 40),
        _n('3', 300, 40),
        _n('4', 821, 40),
      ]);
      expect(result['1']!.dx, 100);
      expect(result['2']!.dx, 100 + 140 + 101);
      expect(result['3']!.dx, 100 + 140 + 101 + 140 + 100);
      expect(result['4']!.dx, 821);
    });

    test('distribute with too little room uses 20 px gaps and grows to the '
        'right', () {
      final result = _run(ArrangeCommand.distributeHorizontally, [
        _n('1', 100, 40),
        _n('2', 120, 40),
        _n('3', 150, 40),
      ]);
      expect(result['1']!.dx, 100);
      expect(result['2']!.dx, 260);
      expect(result['3']!.dx, 420, reason: 'the last card moves too');
    });

    test('distribute vertically with too little room uses 40 px gaps and '
        'grows downward', () {
      final result = _run(ArrangeCommand.distributeVertically, [
        _n('1', 40, 100),
        _n('2', 80, 120),
        _n('3', 60, 160),
      ]);
      expect(result['1'], const Offset(40, 100));
      expect(result['2'], const Offset(80, 240));
      expect(result['3'], const Offset(60, 380));
    });

    test('distribute vertically gives equal gaps and keeps x', () {
      final result = _run(ArrangeCommand.distributeVertically, [
        _n('1', 40, 40),
        _n('2', 90, 100),
        _n('3', 60, 700),
      ]);
      // Span 40 to 800: 760 - 300 = 460 over 2 gaps = 230.
      expect(result['2'], const Offset(90, 40 + 100 + 230));
      expect(result['3'], const Offset(60, 700));
    });

    test('distribute needs 3 cards', () {
      expect(
        arrangeResult(ArrangeCommand.distributeHorizontally, [
          _n('1', 40, 40),
          _n('2', 400, 40),
        ], const []),
        isNull,
      );
    });
  });

  group('arrange in grid', () {
    ArrangeGridOptions options(
      int columns, {
      double h = 20,
      double v = 40,
      GridOrder order = GridOrder.onScreen,
    }) => ArrangeGridOptions(
      columns: columns,
      horizontalGap: h,
      verticalGap: v,
      order: order,
    );

    test('arrange in grid fills rows from the top left of the selection in '
        'on-screen order', () {
      final result = _run(ArrangeCommand.arrangeInGrid, [
        _n('6', 440, 460),
        _n('1', 60, 40),
        _n('2', 260, 20),
        _n('3', 460, 120),
        _n('4', 100, 300),
        _n('5', 280, 340),
      ], grid: options(3));
      // The bounds start at x 60, y 20; columns every 160, rows every 140.
      expect(result['1'], const Offset(60, 20)); // reads first
      expect(result['2'], const Offset(220, 20));
      expect(result['3'], const Offset(380, 20));
      expect(result['4'], const Offset(60, 160));
      expect(result['5'], const Offset(220, 160));
      expect(result['6'], const Offset(380, 160));
    });

    test('arrange in grid uses the typed gaps', () {
      final result = _run(ArrangeCommand.arrangeInGrid, [
        _n('1', 40, 40),
        _n('2', 300, 40),
        _n('3', 600, 40),
      ], grid: options(2, h: 0, v: 10));
      expect(result['2'], const Offset(180, 40));
      expect(result['3'], const Offset(40, 150));
    });

    test('arrange in grid orders by name and by ip address', () {
      final nodes = [
        _n('1', 40, 40, name: 'PT-10', ip: '10.0.0.9'),
        _n('2', 200, 40, name: 'pt-2', ip: '10.0.0.30'),
        _n('3', 360, 40, name: 'PT-1', ip: '10.0.0.100'),
      ];
      List<String> idsInOrder(GridOrder order) {
        final result = _run(
          ArrangeCommand.arrangeInGrid,
          nodes,
          grid: options(3, order: order),
        );
        return (result.entries.toList()
              ..sort((a, b) => a.value.dx.compareTo(b.value.dx)))
            .map((e) => e.key)
            .toList();
      }

      expect(idsInOrder(GridOrder.name), ['3', '2', '1'], reason: '1, 2, 10');
      expect(idsInOrder(GridOrder.ipAddress), ['1', '2', '3'], reason: '9, 30');
      expect(idsInOrder(GridOrder.onScreen), ['1', '2', '3']);
    });

    test('equal names and addresses tie by the other one', () {
      final nodes = [
        _n('a', 40, 40, name: 'Same', ip: '10.0.0.5'),
        _n('b', 200, 40, name: 'Same', ip: '10.0.0.2'),
      ];
      expect(
        [for (final n in gridOrdered(nodes, GridOrder.name)) n.id],
        ['b', 'a'],
      );
      final byIp = [
        _n('a', 40, 40, name: 'B', ip: '10.0.0.2'),
        _n('b', 200, 40, name: 'A', ip: '10.0.0.2'),
      ];
      expect(
        [for (final n in gridOrdered(byIp, GridOrder.ipAddress)) n.id],
        ['b', 'a'],
      );
    });

    test('a grid on top of an unselected card settles as one block 20 px '
        'clear', () {
      final nodes = [_n('1', 40, 40), _n('2', 400, 40)];
      // The grid would put card 2 at x 200, y 40: an unselected card sits
      // there.
      final others = [_card(200, 40)];
      final result = _run(
        ArrangeCommand.arrangeInGrid,
        nodes,
        others: others,
        grid: options(2),
      );
      final placed = [for (final p in result.values) _card(p.dx, p.dy)];
      expect(
        blockHitsOtherCard(placed, [
          for (final o in others) o.inflate(kCardClearGap),
        ]),
        isFalse,
      );
      expect(result['2']! - result['1']!, const Offset(160, 0));
    });

    test('a grid with no free spot anywhere changes nothing', () {
      final result = arrangeResult(
        ArrangeCommand.arrangeInGrid,
        [_n('1', 40, 40), _n('2', 400, 40)],
        [const Rect.fromLTWH(0, 0, 3000, 3000)],
        grid: options(2),
      );
      expect(result, isNull);
    });

    test('a block that leaves the canvas is pulled back as a whole', () {
      final result = _run(ArrangeCommand.arrangeInGrid, [
        _n('1', 2800, 40),
        _n('2', 2850, 300),
      ], grid: options(2));
      // Two columns are 300 wide: the block ends at the canvas edge.
      expect(result['1'], const Offset(2700, 40));
      expect(result['2'], const Offset(2860, 40));
    });
  });

  group('grid dialog numbers', () {
    test('grid defaults follow the count', () {
      ({int columns, int rows}) defaults(int count) {
        final columns = defaultGridColumns(count);
        return (columns: columns, rows: defaultGridRows(count, columns));
      }

      expect(defaults(2), (columns: 2, rows: 1));
      expect(defaults(6), (columns: 3, rows: 2));
      expect(defaults(42), (columns: 7, rows: 6));
      expect(defaults(50), (columns: 8, rows: 7));
      expect(defaults(99), (columns: 10, rows: 10));
    });

    test('defaults fit the canvas for 325 to 378 projectors', () {
      // 378 cards is the most the canvas holds: 18 columns of 21 rows.
      for (var count = 325; count <= 378; count++) {
        final columns = defaultGridColumns(count);
        final p = ArrangeGridPlan(
          count: count,
          rows: defaultGridRows(count, columns),
          columns: columns,
          horizontalGap: 20,
          verticalGap: 40,
        );
        expect(columns, 18, reason: '$count');
        expect(p.error, isNull, reason: '$count');
      }
    });

    test('the default columns follow the horizontal gap', () {
      // (3000 + 100) ~/ (140 + 100) = 12 columns fit at a gap of 100.
      expect(defaultGridColumns(200, horizontalGap: 100), 12);
      expect(defaultGridColumns(20, horizontalGap: 100), 5);
      expect(maxGridColumns(200), 9);
    });

    test('a grid with no fitting size keeps its too tall error', () {
      final columns = defaultGridColumns(400);
      final p = ArrangeGridPlan(
        count: 400,
        rows: defaultGridRows(400, columns),
        columns: columns,
        horizontalGap: 20,
        verticalGap: 40,
      );
      expect(p.problem, ArrangeGridProblem.tooTall);
    });

    test('the problem names what stops the grid', () {
      ArrangeGridPlan plan(int rows, int columns, {int h = 20, int v = 40}) =>
          ArrangeGridPlan(
            count: 99,
            rows: rows,
            columns: columns,
            horizontalGap: h,
            verticalGap: v,
          );
      expect(plan(2, 3).problem, ArrangeGridProblem.tooSmall);
      expect(plan(10, 10, h: 200).problem, ArrangeGridProblem.tooWide);
      expect(plan(99, 1).problem, ArrangeGridProblem.tooTall);
      expect(plan(10, 10).problem, isNull);
    });

    ArrangeGridPlan plan(
      int count,
      int rows,
      int columns, {
      int h = 20,
      int v = 40,
    }) => ArrangeGridPlan(
      count: count,
      rows: rows,
      columns: columns,
      horizontalGap: h,
      verticalGap: v,
    );

    test('help line reads the result', () {
      expect(plan(6, 2, 3).help, '6 projectors in 2 rows of 3');
      expect(plan(50, 7, 8).help, '50 projectors in 7 rows of 8, last row 2');
      expect(plan(4, 1, 4).help, '4 projectors in 1 row of 4');
      // More rows typed than are filled: the rows actually filled.
      expect(plan(6, 5, 3).help, '6 projectors in 2 rows of 3');
    });

    test('help line names no last row when only one row is filled', () {
      expect(plan(6, 2, 20).help, '6 projectors in 1 row of 20');
      // Two or more filled rows with a partial last one keep the note.
      expect(plan(7, 3, 4).help, '7 projectors in 2 rows of 4, last row 3');
      expect(plan(50, 7, 8).help, '50 projectors in 7 rows of 8, last row 2');
    });

    test('a grid too small for the count says so', () {
      final p = plan(6, 2, 2);
      expect(p.holdsAll, isFalse);
      expect(p.error, '2 x 2 holds 4 of 6 projectors');
      expect(p.caption, '2 x 2, 4 of 6 fit');
      expect(p.canArrange, isFalse);
    });

    test('grid preview scale and label mode follow the drawn card size', () {
      ArrangeGridPlan square(int n) => plan(n * n, n, n);
      // 4 x 4 at the default gaps: number and the last address part.
      expect(square(4).previewScale, closeTo(0.373, 0.001));
      expect(square(4).previewLabels, PreviewLabels.numberAndIp);
      // 6 x 7 (42 projectors): number only.
      expect(plan(42, 6, 7).previewLabels, PreviewLabels.numberOnly);
      expect(plan(42, 6, 7).previewScale, closeTo(0.2127, 0.001));
      // 7 x 7 is the largest square that still has numbers.
      expect(square(7).previewLabels, PreviewLabels.numberOnly);
      // 7 rows x 8 columns (50 projectors): plain rectangles.
      expect(plan(50, 7, 8).previewScale, closeTo(0.1857, 0.001));
      expect(plan(50, 7, 8).previewLabels, PreviewLabels.none);
      // Never above half size, however small the grid.
      expect(plan(2, 1, 2).previewScale, 0.5);
      expect(plan(6, 2, 3).previewScale, 0.5);
      // 99 x 99 still fits the frame.
      final big = plan(99, 99, 99);
      final size = big.size;
      expect(size.width * big.previewScale, lessThanOrEqualTo(234 + 1e-9));
      expect(size.height * big.previewScale, lessThanOrEqualTo(194 + 1e-9));
      expect(big.previewScale, lessThan(0.05));
      expect(big.previewLabels, PreviewLabels.none);
    });

    test(
      'the label mode follows the card, so a wider gap steps down sooner',
      () {
        expect(plan(16, 4, 4).previewLabels, PreviewLabels.numberAndIp);
        expect(plan(16, 4, 4, h: 60).previewLabels, PreviewLabels.numberOnly);
      },
    );

    test('grid too wide or too tall for the canvas is refused', () {
      // 22 columns at 200 px: 22 * 140 + 21 * 200 = 7280.
      final wide = plan(22, 1, 22, h: 200);
      expect(wide.error, 'Too wide for the canvas: 7280 of 3000 px');
      expect(wide.canArrange, isFalse);
      expect(wide.caption, '1 x 22');
      // 99 rows of one card: 99 * 100 + 98 * 40 = 13820.
      final tall = plan(99, 99, 1);
      expect(tall.error, 'Too tall for the canvas: 13820 of 3000 px');
      expect(tall.canArrange, isFalse);
      expect(plan(6, 2, 3).error, isNull);
      // A grid that only fills 2 of 99 columns is as wide as 2 columns.
      expect(plan(2, 1, 99).error, isNull);
    });

    test('a block larger than the canvas is refused by the layout too', () {
      expect(
        settleArranged({
          for (var i = 0; i < 25; i++) '$i': Offset(i * 160.0, 40),
        }, const []),
        isNull,
      );
    });

    test('the neighbour warning starts above 60 px', () {
      expect(plan(6, 2, 3, h: 60).gapOverNeighbourLimit, isFalse);
      expect(plan(6, 2, 3, h: 61).gapOverNeighbourLimit, isTrue);
      expect(plan(6, 2, 3, v: 61).gapOverNeighbourLimit, isTrue);
    });

    test('the last address part', () {
      expect(lastAddressPart('192.168.0.21'), '.21');
      expect(lastAddressPart('projector'), 'projector');
    });
  });

  group('rules', () {
    test('arrange enabled rule names monitoring, alignment mode and the count '
        'in that order', () {
      String? reason(
        ArrangeCommand c, {
        bool monitoring = false,
        bool alignment = false,
        int selected = 5,
      }) => arrangeDisabledReason(
        c,
        monitoringView: monitoring,
        alignmentActive: alignment,
        selectedCount: selected,
      );

      expect(reason(ArrangeCommand.alignLeft), isNull);
      expect(reason(ArrangeCommand.distributeVertically), isNull);
      expect(
        reason(ArrangeCommand.alignLeft, monitoring: true, alignment: true),
        'Only in the Controls view',
        reason: 'the view first',
      );
      expect(
        reason(ArrangeCommand.alignLeft, alignment: true, selected: 0),
        'Not available in Alignment mode',
      );
      expect(
        reason(ArrangeCommand.alignLeft, selected: 1),
        'Select 2 or more projectors',
      );
      expect(
        reason(ArrangeCommand.arrangeInGrid, selected: 1),
        'Select 2 or more projectors',
      );
      expect(
        reason(ArrangeCommand.distributeHorizontally, selected: 2),
        'Select 3 or more projectors',
      );
      expect(reason(ArrangeCommand.alignLeft, selected: 2), isNull);
    });

    test('the menu groups hold the nine commands in order', () {
      expect(
        arrangeMenuGroups.expand((g) => g).toList(),
        ArrangeCommand.values,
      );
      expect(ArrangeCommand.arrangeInGrid.label, 'Arrange in Grid...');
    });
  });
}
