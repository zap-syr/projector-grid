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
}
