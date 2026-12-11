import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/card_layout.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

ProjectorNode _n(String id, double x, double y) =>
    ProjectorNode(id: id, name: id, ipAddress: '10.0.0.1', x: x, y: y);

/// The auto-layout grid from WorkspaceNotifier.addProjectors: 140×100 cards,
/// 20 px horizontal / 40 px vertical gaps.
List<ProjectorNode> _grid(int cols, int rows) => [
  for (var r = 0; r < rows; r++)
    for (var c = 0; c < cols; c++) _n('$r$c', 40 + c * 160.0, 40 + r * 140.0),
];

void main() {
  group('layoutOrder', () {
    test('reads left→right, top→bottom', () {
      final nodes = _grid(3, 2).reversed.toList();
      expect(layoutOrder(nodes).map((n) => n.id), [
        '00',
        '01',
        '02',
        '10',
        '11',
        '12',
      ]);
    });

    test('a card slightly lower stays in its row', () {
      final nodes = [_n('b', 200, 80), _n('a', 40, 40), _n('c', 40, 200)];
      expect(layoutOrder(nodes).map((n) => n.id), ['a', 'b', 'c']);
    });
  });

  group('neighbours', () {
    test('default auto-grid: four sides of a middle card', () {
      final nodes = _grid(3, 3);
      final middle = nodes.firstWhere((n) => n.id == '11');
      expect(neighbours(middle, nodes), {'01', '10', '12', '21'});
    });

    test('diagonals add the corners', () {
      final nodes = _grid(3, 3);
      final middle = nodes.firstWhere((n) => n.id == '11');
      expect(neighbours(middle, nodes, diagonals: true), {
        '00',
        '01',
        '02',
        '10',
        '12',
        '20',
        '21',
        '22',
      });
    });

    test('corner card of the grid', () {
      final nodes = _grid(3, 3);
      expect(neighbours(nodes.first, nodes), {'01', '10'});
    });

    test('staggered row: half a row lower still counts, a full row not', () {
      final a = _n('a', 0, 0);
      final half = _n('half', 160, 50); // 50 px vertical overlap, 50 %
      final far = _n('far', 0, 250); // below, gap 150
      expect(neighbours(a, [a, half, far]), {'half'});
      final less = _n('less', 160, 60); // 40 px overlap < 50 %
      expect(neighbours(a, [a, less]), isEmpty);
    });

    test('gap wider than 60 px is not a neighbour', () {
      final a = _n('a', 0, 0);
      expect(neighbours(a, [a, _n('b', 201, 0)]), isEmpty);
      expect(neighbours(a, [a, _n('b', 200, 0)]), {'b'});
    });

    test('only the nearest card per side', () {
      final nodes = [_n('a', 0, 0), _n('b', 160, 0), _n('c', 320, 0)];
      expect(neighbours(nodes.first, nodes), {'b'});
    });

    test('single card has no neighbours', () {
      final a = _n('a', 0, 0);
      expect(neighbours(a, [a]), isEmpty);
    });
  });

  group('freeGridSlots', () {
    bool overlap((double, double) a, (double, double) b) =>
        (a.$1 - b.$1).abs() < kCardWidth && (a.$2 - b.$2).abs() < kCardHeight;

    test('free slots on an empty workspace are the grid from the origin', () {
      expect(freeGridSlots(const [], 3), [(40, 40), (200, 40), (360, 40)]);
      expect(freeGridSlots(const [], 0), isEmpty);
    });

    test('cards left at the origin are skipped, new ones follow them', () {
      final existing = [_n('a', 40, 40), _n('b', 200, 40)];
      expect(freeGridSlots(existing, 2), [(360, 40), (520, 40)]);
    });

    test('moved cards leave holes that are filled first, in reading order', () {
      // Slots 0, 2 and 11 are taken; 1, 3 and 10 are holes.
      final existing = [_n('a', 40, 40), _n('b', 360, 40), _n('c', 200, 180)];
      final slots = freeGridSlots(existing, 4);
      expect(slots, [(200, 40), (520, 40), (680, 40), (840, 40)]);
      // Row 1's holes come first, then row 2 with its taken slot skipped.
      final more = freeGridSlots(existing, 10);
      expect(more[7], (1480, 40));
      expect(more[8], (40, 180));
      expect(more[9], (360, 180));
    });

    test('a card off the grid that covers part of a slot makes it taken', () {
      // Overlaps slot 1 (200, 40) by 10 px on each axis.
      final existing = [_n('a', 70, 10), _n('b', 330, 130)];
      final slots = freeGridSlots(existing, 3);
      // a takes slots 0 and 1 (it reaches x 210, past slot 1's left edge at
      // 200); b takes slot 2 (30 px right, 90 px below its top).
      expect(slots.first, (520, 40));
    });

    test('edge-touching rects do not take a slot', () {
      // Left edge touches slot 0's right edge; bottom edge touches its top.
      final existing = [_n('a', 180, 40), _n('b', 40, -60)];
      expect(freeGridSlots(existing, 1), [(40, 40)]);
    });

    test('a batch larger than one row continues on the next row', () {
      final slots = freeGridSlots(const [], 12);
      expect(slots[9], (1480, 40));
      expect(slots[10], (40, 180));
      expect(slots[11], (200, 180));
    });

    test('many cards: 25 existing in a scattered layout, 30 new, none '
        'overlaps anything', () {
      final existing = [
        for (var i = 0; i < 25; i++)
          _n('e$i', 10.0 + (i * 97) % 1500, 15.0 + (i * 61) % 700),
      ];
      final slots = freeGridSlots(existing, 30);
      expect(slots, hasLength(30));
      for (var i = 0; i < slots.length; i++) {
        for (final e in existing) {
          expect(overlap(slots[i], (e.x, e.y)), isFalse, reason: 'slot $i');
        }
        for (var j = i + 1; j < slots.length; j++) {
          expect(overlap(slots[i], slots[j]), isFalse, reason: '$i vs $j');
        }
      }
    });
  });

  group('nearestFreeSpot', () {
    Rect card(double x, double y) =>
        Rect.fromLTWH(x, y, kCardWidth, kCardHeight);

    test('nearest free spot without a start searches the whole canvas', () {
      // A wall of cards around the block: the nearest free spot is the
      // closest one outside it, not a start.
      final others = [card(1000, 1000)];
      final block = [card(1020, 1000)];
      final spot = nearestFreeSpot(
        block: block,
        others: others,
        pointer: boundsOf(block).center,
      );
      expect(spot, isNotNull);
      final placed = block.first.shift(spot! - block.first.topLeft);
      expect(
        rectsOverlap(placed, others.first.inflate(kCardClearGap)),
        isFalse,
      );
      // 20 px clear is the nearest: no farther than that plus a lattice step.
      expect((spot - block.first.topLeft).distance, lessThan(300));
    });

    test('nearest free spot without a start finds a spot farther than a '
        'start would allow', () {
      // The whole left part of the canvas is walled off; the only free spot
      // is far to the right of the block.
      final others = [const Rect.fromLTWH(0, 0, 2500, 3000)];
      final block = [card(100, 100)];
      final spot = nearestFreeSpot(
        block: block,
        others: others,
        pointer: boundsOf(block).center,
      );
      expect(spot, isNotNull);
      expect(spot!.dx, 2520);
    });

    test('nearest free spot without a start returns none on a full canvas', () {
      final others = [const Rect.fromLTWH(0, 0, 3000, 3000)];
      final block = [card(100, 100)];
      expect(
        nearestFreeSpot(
          block: block,
          others: others,
          pointer: boundsOf(block).center,
        ),
        isNull,
      );
    });

    test('stays fast when every free spot is far away', () {
      // The canvas packed with 150 cards: the search has to walk far.
      final others = [
        for (var r = 0; r < 10; r++)
          for (var c = 0; c < 15; c++) card(c * 200.0, r * 300.0),
      ];
      final block = [card(1000, 1000)];
      final watch = Stopwatch()..start();
      final spot = nearestFreeSpot(
        block: block,
        others: others,
        pointer: boundsOf(block).center,
      );
      watch.stop();
      expect(spot, isNotNull);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });

    test('a block that hits nothing stays where it is', () {
      final block = [card(100, 100)];
      expect(
        nearestFreeSpot(
          block: block,
          others: [card(1000, 1000)],
          pointer: boundsOf(block).center,
        ),
        const Offset(100, 100),
      );
    });

    test('keeps the layout of a block and stays inside the canvas', () {
      final others = [card(2860, 100)];
      final block = [card(2700, 100), card(2860, 100 + 140)];
      final spot = nearestFreeSpot(
        block: block,
        others: others,
        pointer: boundsOf(block).center,
      );
      expect(spot, isNotNull);
      final placed = [
        for (final b in block) b.shift(spot! - boundsOf(block).topLeft),
      ];
      expect(
        blockHitsOtherCard(placed, [
          for (final o in others) o.inflate(kCardClearGap),
        ]),
        isFalse,
      );
      expect(boundsOf(placed).right, lessThanOrEqualTo(kCanvasWidth));
      expect(
        placed[1].topLeft - placed[0].topLeft,
        block[1].topLeft - block[0].topLeft,
        reason: 'layout kept',
      );
    });
  });
}
