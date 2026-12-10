/// Card geometry on the Controls canvas and the pure layout rules built on
/// it: where a dropped card settles, reading order and neighbour detection
/// for Alignment mode.
library;

import 'dart:math' show max, min;
import 'dart:ui' show Offset, Rect, Size;

import 'projector_node.dart';

// 140 × 100 (owner, 2026-11-04): room for the Lens lock icon beside a model
// like PT-RQ35K2 without cutting it; the height stays as it was.
const double kCardWidth = 140;
const double kCardHeight = 100;

// The auto-layout grid new cards are placed on.
const double kGridOriginX = 40;
const double kGridOriginY = 40;
const double kGridHGap = 20;
const double kGridVGap = 40;
const int kGridColumns = 10;

/// The Controls canvas, and the step cards snap to on a drop.
const double kCanvasWidth = 3000;
const double kCanvasHeight = 3000;
const double kGridStep = 20;

/// The clear gap a card keeps from every card outside its block when it
/// settles after a drop.
const double kCardClearGap = 20;

/// The rect of a card whose top-left corner is ([x], [y]).
Rect cardRect(double x, double y) =>
    Rect.fromLTWH(x, y, kCardWidth, kCardHeight);

/// Whether [a] and [b] intersect. Rects that only touch at an edge or a
/// corner do not.
bool rectsOverlap(Rect a, Rect b) =>
    a.left < b.right &&
    b.left < a.right &&
    a.top < b.bottom &&
    b.top < a.bottom;

/// The smallest rect holding every rect of [rects] (not empty).
Rect boundsOf(Iterable<Rect> rects) {
  final it = rects.iterator..moveNext();
  var bounds = it.current;
  while (it.moveNext()) {
    bounds = bounds.expandToInclude(it.current);
  }
  return bounds;
}

/// The top-left corner of grid slot [index], row by row, left to right.
(double, double) gridSlot(int index) => (
  kGridOriginX + (index % kGridColumns) * (kCardWidth + kGridHGap),
  kGridOriginY + (index ~/ kGridColumns) * (kCardHeight + kGridVGap),
);

/// The first [count] grid slots, in reading order, whose card rect does not
/// intersect any of [existing] (rects that only touch at an edge do not).
/// Each slot handed out counts as taken for the next, so holes left by moved
/// cards fill first and the grid then continues below the last row. Rows are
/// not capped at the canvas: past its bottom the slots keep going down.
List<(double, double)> freeGridSlots(
  Iterable<ProjectorNode> existing,
  int count,
) {
  final taken = [for (final n in existing) cardRect(n.x, n.y)];
  final slots = <(double, double)>[];
  for (var i = 0; slots.length < count; i++) {
    final slot = gridSlot(i);
    final rect = cardRect(slot.$1, slot.$2);
    if (taken.any((t) => rectsOverlap(t, rect))) continue;
    slots.add(slot);
    taken.add(rect);
  }
  return slots;
}

/// [shift] limited so [bounds] (the box round the moving cards) stays inside
/// the canvas as a whole: a block keeps its layout at an edge instead of each
/// card being pushed in alone.
Offset clampShiftToCanvas(Rect bounds, Offset shift) {
  double clampAxis(double v, double lo, double hi) =>
      hi < lo ? lo : v.clamp(lo, hi);
  return Offset(
    clampAxis(shift.dx, -bounds.left, kCanvasWidth - bounds.right),
    clampAxis(shift.dy, -bounds.top, kCanvasHeight - bounds.bottom),
  );
}

/// [shift] adjusted so the card that was at [leaderStart] ends on the grid.
/// The rest of the block moves by the same amount, so the offsets of cards
/// that were never on the grid (old projects) survive.
Offset snapShift(Offset leaderStart, Offset shift, {double step = kGridStep}) {
  final target = leaderStart + shift;
  return Offset(
        (target.dx / step).round() * step,
        (target.dy / step).round() * step,
      ) -
      leaderStart;
}

/// Whether [block] overlaps a card of [others] (a real intersection: edges
/// that only touch, or a few pixels of air, do not count). This is the one
/// condition that sends a dropped block looking for another spot.
bool blockHitsOtherCard(Iterable<Rect> block, Iterable<Rect> others) =>
    block.any((b) => others.any((o) => rectsOverlap(b, o)));

/// Where a dropped block settles. [block] is the moving cards' rects with
/// the block at the drop spot, [others] every card outside it, [start] the
/// top-left of the block's box before the drag and [pointer] the pointer's
/// position (canvas coordinates, block at the drop spot). The result is the
/// top-left of the block's box to use.
///
/// A block that hits no card of [others] stays where it is. Otherwise it goes
/// to the spot nearest to the drop spot (centre to centre) on a lattice of
/// [step] aligned with the drop spot where every card of the block keeps
/// [gap] from every card of [others] and the block lies inside [canvas]. The
/// start always counts as free, so a block never goes farther than back
/// where it came from, and the search stops at that distance. Equally near
/// spots: the side of the overlapped area the pointer is on; with the pointer
/// in the middle, right, below, left, above. Overlaps inside the block are
/// not looked at.
Offset nearestFreeOffset({
  required List<Rect> block,
  required List<Rect> others,
  required Offset start,
  required Offset pointer,
  double step = kGridStep,
  double gap = kCardClearGap,
  Size canvas = const Size(kCanvasWidth, kCanvasHeight),
}) => _searchNearestFree(
  block: block,
  others: others,
  start: start,
  pointer: pointer,
  step: step,
  gap: gap,
  canvas: canvas,
)!;

/// Where a block placed by a command (not dragged from anywhere) settles:
/// [nearestFreeOffset] without a start. The block has no place it came from
/// that counts as free, so the search covers the whole [canvas] and the
/// result is null when no spot on the lattice is free (a full canvas). Same
/// result as [nearestFreeOffset] when the block hits nothing: where it is.
Offset? nearestFreeSpot({
  required List<Rect> block,
  required List<Rect> others,
  required Offset pointer,
  double step = kGridStep,
  double gap = kCardClearGap,
  Size canvas = const Size(kCanvasWidth, kCanvasHeight),
}) => _searchNearestFree(
  block: block,
  others: others,
  start: null,
  pointer: pointer,
  step: step,
  gap: gap,
  canvas: canvas,
);

/// The search both public functions share. A non-null [start] counts as free
/// and bounds the search (the result is never null then); a null one leaves
/// the search bounded by the canvas alone.
Offset? _searchNearestFree({
  required List<Rect> block,
  required List<Rect> others,
  required Offset? start,
  required Offset pointer,
  required double step,
  required double gap,
  required Size canvas,
}) {
  final bounds = boundsOf(block);
  final proposed = bounds.topLeft;
  if (!blockHitsOtherCard(block, others)) return proposed;

  // The side the pointer is on, seen from the centre of what was overlapped.
  Rect? hit;
  for (final b in block) {
    for (final o in others) {
      if (!rectsOverlap(b, o)) continue;
      final part = b.intersect(o);
      hit = hit == null ? part : hit.expandToInclude(part);
    }
  }
  final towardPointer = pointer - hit!.center;
  final pointerOffMiddle =
      towardPointer.dx.abs() > step / 2 || towardPointer.dy.abs() > step / 2;

  final barriers = [for (final o in others) o.inflate(gap)];
  bool isFree(Offset shift) {
    final box = bounds.shift(shift);
    if (box.left < 0 ||
        box.top < 0 ||
        box.right > canvas.width ||
        box.bottom > canvas.height) {
      return false;
    }
    for (final barrier in barriers) {
      if (!rectsOverlap(box, barrier)) continue;
      if (block.any((b) => rectsOverlap(b.shift(shift), barrier))) {
        return false;
      }
    }
    return true;
  }

  int sideRank(Offset d) => d.dx.abs() >= d.dy.abs()
      ? (d.dx >= 0 ? 0 : 2) // right, left
      : (d.dy >= 0 ? 1 : 3); // below, above
  bool preferred(Offset a, Offset b) {
    if (pointerOffMiddle) {
      final sa = a.dx * towardPointer.dx + a.dy * towardPointer.dy;
      final sb = b.dx * towardPointer.dx + b.dy * towardPointer.dy;
      if ((sa - sb).abs() > 1e-6) return sa > sb;
    }
    return sideRank(a) < sideRank(b);
  }

  const eps = 1e-6;
  final first = start == null ? null : start - proposed;
  Offset? best = first;
  var bestDistance = first?.distance ?? double.infinity;
  void consider(Offset shift) {
    final distance = shift.distance;
    if (distance > bestDistance + eps) return;
    if (!isFree(shift)) return;
    final current = best;
    if (current == null ||
        distance < bestDistance - eps ||
        (distance <= bestDistance + eps && preferred(shift, current))) {
      best = shift;
      bestDistance = distance;
    }
  }

  // Ring r holds the lattice spots at most r steps away on both axes; none
  // of them is nearer than r steps. With no start the rings stop where no
  // spot can lie inside the canvas any more.
  final reach = max(canvas.width, canvas.height);
  for (
    var r = 1;
    r * step <=
        min(bestDistance, start == null ? reach : double.infinity) + eps;
    r++
  ) {
    for (var i = -r; i <= r; i++) {
      consider(Offset(i * step, -r * step));
      consider(Offset(i * step, r * step));
    }
    for (var j = -r + 1; j <= r - 1; j++) {
      consider(Offset(-r * step, j * step));
      consider(Offset(r * step, j * step));
    }
  }
  final found = best;
  return found == null ? null : proposed + found;
}

/// Cards sorted left→right, top→bottom. Cards whose tops are within half a
/// card height of a row's first card count as the same row, so a card
/// dragged a few pixels lower doesn't jump to the next row.
List<ProjectorNode> layoutOrder(Iterable<ProjectorNode> nodes) {
  final byY = [...nodes]
    ..sort((a, b) {
      final dy = a.y.compareTo(b.y);
      return dy != 0 ? dy : a.x.compareTo(b.x);
    });
  final result = <ProjectorNode>[];
  var row = <ProjectorNode>[];
  double? rowTop;
  for (final n in byY) {
    if (rowTop != null && n.y - rowTop > kCardHeight / 2) {
      result.addAll(row..sort((a, b) => a.x.compareTo(b.x)));
      row = [];
      rowTop = null;
    }
    rowTop ??= n.y;
    row.add(n);
  }
  result.addAll(row..sort((a, b) => a.x.compareTo(b.x)));
  return result;
}

/// Ids of [focused]'s neighbours among [nodes]: per side (left / right /
/// above / below) the nearest card within [maxGap] edge to edge that
/// overlaps the focused card by at least [minOverlap] on the other axis.
/// With [diagonals], also the nearest card per corner that is within
/// [maxGap] on both axes but overlaps less than [minOverlap] on either.
Set<String> neighbours(
  ProjectorNode focused,
  Iterable<ProjectorNode> nodes, {
  double maxGap = 60,
  double minOverlap = 0.5,
  bool diagonals = false,
}) {
  final minH = kCardWidth * minOverlap;
  final minV = kCardHeight * minOverlap;
  final fcx = focused.x + kCardWidth / 2;
  final fcy = focused.y + kCardHeight / 2;

  // Best candidate per side / corner: key → (id, distance).
  final best = <String, (String, double)>{};
  void offer(String key, String id, double distance) {
    final current = best[key];
    if (current == null || distance < current.$2) best[key] = (id, distance);
  }

  for (final n in nodes) {
    if (n.id == focused.id) continue;
    // Edge-to-edge gaps; negative when the cards overlap on that axis.
    final hGap = max(
      n.x - (focused.x + kCardWidth),
      focused.x - (n.x + kCardWidth),
    );
    final vGap = max(
      n.y - (focused.y + kCardHeight),
      focused.y - (n.y + kCardHeight),
    );
    final hOverlap =
        min(n.x + kCardWidth, focused.x + kCardWidth) - max(n.x, focused.x);
    final vOverlap =
        min(n.y + kCardHeight, focused.y + kCardHeight) - max(n.y, focused.y);
    final right = n.x + kCardWidth / 2 > fcx;
    final below = n.y + kCardHeight / 2 > fcy;

    if (hGap <= maxGap && vOverlap >= minV && hGap >= vGap) {
      offer(right ? 'right' : 'left', n.id, hGap);
    } else if (vGap <= maxGap && hOverlap >= minH && vGap > hGap) {
      offer(below ? 'below' : 'above', n.id, vGap);
    } else if (diagonals &&
        hGap >= 0 &&
        vGap >= 0 &&
        hGap <= maxGap &&
        vGap <= maxGap &&
        hOverlap < minH &&
        vOverlap < minV) {
      offer('${below ? 'b' : 't'}${right ? 'r' : 'l'}', n.id, hGap + vGap);
    }
  }
  return {for (final c in best.values) c.$1};
}
