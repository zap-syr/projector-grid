import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/card_layout.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

Rect _card(double x, double y) => Rect.fromLTWH(x, y, kCardWidth, kCardHeight);

/// The block's rects when its bounding box top-left is moved to [at].
List<Rect> _placed(List<Rect> block, Offset at) {
  final shift = at - boundsOf(block).topLeft;
  return [for (final r in block) r.shift(shift)];
}

/// Every card of [block] keeps [kCardClearGap] from every rect of [others].
bool _clearOfOthers(List<Rect> block, List<Rect> others) => !block.any(
  (b) => others.any((o) => rectsOverlap(b, o.inflate(kCardClearGap))),
);

void main() {
  test('rectsOverlap treats touching edges as free', () {
    expect(rectsOverlap(_card(0, 0), _card(140, 0)), isFalse);
    expect(rectsOverlap(_card(0, 0), _card(0, 100)), isFalse);
    expect(
      rectsOverlap(_card(0, 0), _card(140, 100)),
      isFalse,
      reason: 'corner',
    );
    expect(rectsOverlap(_card(0, 0), _card(139, 0)), isTrue);
    expect(rectsOverlap(_card(0, 0), _card(0, 99)), isTrue);
    expect(rectsOverlap(_card(50, 50), _card(50, 50)), isTrue);
  });

  test('freeGridSlots is unchanged', () {
    ProjectorNode n(double x, double y) =>
        ProjectorNode(id: '$x$y', name: 'n', ipAddress: '10.0.0.1', x: x, y: y);
    // A card 139 px right of slot 0 still overlaps it; 140 px only touches.
    expect(freeGridSlots([n(40 + 139, 40)], 1), [(360, 40)]);
    expect(freeGridSlots([n(40 + 140, 40)], 1), [(40, 40)]);
    expect(freeGridSlots(const [], 3), [(40, 40), (200, 40), (360, 40)]);
  });

  group('nearestFreeOffset', () {
    test('keeps a drop that overlaps nothing, also 10 px from a card', () {
      final others = [_card(300, 40)];
      final block = [_card(150, 40)]; // right edge 290, 10 px from 300
      expect(
        nearestFreeOffset(
          block: block,
          others: others,
          start: const Offset(40, 40),
          pointer: const Offset(220, 90),
        ),
        const Offset(150, 40),
      );
      expect(blockHitsOtherCard(block, others), isFalse);
    });

    test('settles a card dropped onto another into the nearest spot 20 px '
        'clear', () {
      final others = [_card(300, 400)];
      final block = [_card(300, 380)];
      final result = nearestFreeOffset(
        block: block,
        others: others,
        start: const Offset(40, 40),
        pointer: const Offset(370, 430),
      );
      // Up is the nearest side: 20 px above the other card's top edge.
      expect(result, const Offset(300, 280));
      expect(_clearOfOthers(_placed(block, result), others), isTrue);
    });

    test('breaks a tie toward the pointer side, then right, below, left, '
        'above', () {
      // Square rects so all four sides are the same distance.
      Rect sq(double x, double y) => Rect.fromLTWH(x, y, 100, 100);
      Offset settle(List<Rect> others, Offset pointer) => nearestFreeOffset(
        block: [sq(1000, 1000)],
        others: others,
        start: const Offset(40, 40),
        pointer: pointer,
      );
      const middle = Offset(1050, 1050);
      final centre = [sq(1000, 1000)];

      expect(settle(centre, middle), const Offset(1120, 1000), reason: 'right');
      expect(
        settle([...centre, sq(1120, 1000)], middle),
        const Offset(1000, 1120),
        reason: 'below once right is taken',
      );
      expect(
        settle([...centre, sq(1120, 1000), sq(1000, 1120)], middle),
        const Offset(880, 1000),
        reason: 'left once right and below are taken',
      );
      expect(
        settle([
          ...centre,
          sq(1120, 1000),
          sq(1000, 1120),
          sq(880, 1000),
        ], middle),
        const Offset(1000, 880),
        reason: 'above last',
      );

      // A pointer off the middle picks its own side of the overlap.
      expect(settle(centre, const Offset(1010, 1050)), const Offset(880, 1000));
      expect(settle(centre, const Offset(1050, 1010)), const Offset(1000, 880));
      expect(
        settle(centre, const Offset(1050, 1090)),
        const Offset(1000, 1120),
      );
      expect(
        settle(centre, const Offset(1090, 1050)),
        const Offset(1120, 1000),
      );
    });

    test('returns the start when no nearer spot is free', () {
      // One rect covering the whole canvas: nothing is free but the start.
      final wall = [const Rect.fromLTWH(0, 0, 3000, 3000)];
      expect(
        nearestFreeOffset(
          block: [_card(1500, 1500)],
          others: wall,
          start: const Offset(60, 80),
          pointer: const Offset(1570, 1550),
        ),
        const Offset(60, 80),
      );
    });

    test('moves a block as one with its layout kept and ignores overlaps '
        'inside it', () {
      // The two block cards overlap each other (an old project).
      final block = [_card(1000, 1000), _card(1040, 1010)];
      final others = [_card(1120, 1000)];
      expect(blockHitsOtherCard(block, others), isTrue);
      final result = nearestFreeOffset(
        block: block,
        others: others,
        start: const Offset(40, 40),
        pointer: const Offset(1070, 1050),
      );
      // The block's box is 180 wide: left is the nearest free side.
      expect(result, const Offset(920, 1000));
      final placed = _placed(block, result);
      expect(
        placed[1].topLeft - placed[0].topLeft,
        const Offset(40, 10),
        reason: 'layout',
      );
      expect(_clearOfOthers(placed, others), isTrue);
    });

    test("keeps off-grid offsets of an old project's block", () {
      final others = [_card(1100, 1000)];
      final block = [_card(1033, 1007)];
      final result = nearestFreeOffset(
        block: block,
        others: others,
        start: const Offset(40, 40),
        pointer: const Offset(1100, 1050),
      );
      // The lattice is aligned with the drop spot, not with 0: 100 px left.
      expect(result, const Offset(933, 1007));
      expect(_clearOfOthers(_placed(block, result), others), isTrue);
    });

    test('stays within the canvas', () {
      // Dropped on a card at the top-left corner: up and left do not exist.
      final others = [_card(0, 0)];
      final result = nearestFreeOffset(
        block: [_card(0, 0)],
        others: others,
        start: const Offset(2000, 2000),
        pointer: const Offset(70, 50),
      );
      expect(result.dx, greaterThanOrEqualTo(0));
      expect(result.dy, greaterThanOrEqualTo(0));
      expect(_clearOfOthers(_placed([_card(0, 0)], result), others), isTrue);
    });

    test('stays fast with 200 cards', () {
      final others = [
        for (var i = 0; i < 200; i++)
          _card(40 + (i % 18) * 160.0, 40 + (i ~/ 18) * 140.0),
      ];
      final stopwatch = Stopwatch()..start();
      final result = nearestFreeOffset(
        block: [_card(1000, 600)],
        others: others,
        start: const Offset(2800, 2900),
        pointer: const Offset(1070, 650),
      );
      stopwatch.stop();
      expect(stopwatch.elapsedMilliseconds, lessThan(1000));
      expect(
        _clearOfOthers(_placed([_card(1000, 600)], result), others),
        isTrue,
      );
    });
  });

  group('block clamp', () {
    test('block clamp keeps the layout at the canvas edge', () {
      final bounds = boundsOf([_card(100, 100), _card(300, 100)]);
      expect(
        clampShiftToCanvas(bounds, const Offset(-200, 50)),
        const Offset(-100, 50),
      );
      expect(
        clampShiftToCanvas(bounds, const Offset(5000, 0)),
        const Offset(2560, 0),
        reason: 'right edge: the box ends at 3000, cards at 2660 and 2860',
      );
      expect(
        clampShiftToCanvas(bounds, const Offset(0, 9000)),
        const Offset(0, 2800),
      );
      // A shift that fits is left alone.
      expect(
        clampShiftToCanvas(bounds, const Offset(20, -40)),
        const Offset(20, -40),
      );
    });

    test('a single card clamps as before', () {
      final bounds = _card(2800, 40);
      expect(
        clampShiftToCanvas(bounds, const Offset(500, -500)),
        const Offset(60, -40),
      );
    });
  });

  test('snapShift snaps the leading card and keeps the others offsets', () {
    // Leader at 33, 47: its target 62, 52 snaps to 60, 60.
    expect(
      snapShift(const Offset(33, 47), const Offset(29, 5)),
      const Offset(27, 13),
    );
  });
}
