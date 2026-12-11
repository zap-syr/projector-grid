/// Pure layout rules of the Arrange commands: where the selected cards go
/// for Align, Distribute and Arrange in Grid, and how the result is kept on
/// the canvas and clear of the cards that were not selected. No state, so
/// every rule is a function over positions.
library;

import 'dart:math' show max, min;
import 'dart:ui' show Offset, Rect, Size;

import 'arrange_rules.dart';
import 'card_layout.dart';
import 'ip_sort.dart';
import 'projector_node.dart';

/// The order Arrange in Grid fills its cells in, row by row.
enum GridOrder {
  /// Left to right, then top to bottom, as the cards read on the canvas.
  onScreen,

  /// By projector name, A to Z.
  name,

  /// By address, the lowest first.
  ipAddress,
}

/// What the Arrange in Grid dialog asks for.
class ArrangeGridOptions {
  const ArrangeGridOptions({
    required this.columns,
    required this.horizontalGap,
    required this.verticalGap,
    required this.order,
  });

  final int columns;

  /// Gap between two cards of a row, in canvas pixels.
  final double horizontalGap;

  /// Gap between two rows, in canvas pixels.
  final double verticalGap;
  final GridOrder order;
}

/// The nodes of [selected] in the order the grid fills them.
List<ProjectorNode> gridOrdered(
  Iterable<ProjectorNode> selected,
  GridOrder order,
) {
  switch (order) {
    case GridOrder.onScreen:
      return layoutOrder(selected);
    case GridOrder.name:
      return [...selected]..sort((a, b) {
        final byName = compareNames(a.name, b.name);
        return byName != 0
            ? byName
            : ipSortKey(a.ipAddress).compareTo(ipSortKey(b.ipAddress));
      });
    case GridOrder.ipAddress:
      return [...selected]..sort((a, b) {
        final byIp = ipSortKey(a.ipAddress).compareTo(ipSortKey(b.ipAddress));
        return byIp != 0 ? byIp : compareNames(a.name, b.name);
      });
  }
}

final _nameParts = RegExp(r'\d+|\D+');

/// [a] before [b] by name: ignoring case, and a run of digits counts as the
/// number it spells (`PT-2` before `PT-10`).
int compareNames(String a, String b) {
  final left = _nameParts.allMatches(a.toLowerCase()).map((m) => m[0]!);
  final right = _nameParts.allMatches(b.toLowerCase()).map((m) => m[0]!);
  final l = left.iterator;
  final r = right.iterator;
  while (true) {
    final hasL = l.moveNext();
    final hasR = r.moveNext();
    if (!hasL || !hasR) return hasL == hasR ? 0 : (hasL ? 1 : -1);
    final x = l.current;
    final y = r.current;
    final digits = x.codeUnitAt(0) >= 0x30 && x.codeUnitAt(0) <= 0x39;
    final bothDigits =
        digits && y.codeUnitAt(0) >= 0x30 && y.codeUnitAt(0) <= 0x39;
    int c;
    if (bothDigits) {
      final nx = x.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      final ny = y.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      c = nx.length != ny.length
          ? nx.length.compareTo(ny.length)
          : nx.compareTo(ny);
    } else {
      c = x.compareTo(y);
    }
    if (c != 0) return c;
  }
}

/// Where each of [selected] goes for [command], and null when nothing can
/// change: fewer cards than the command needs, or no free place on the
/// canvas. [others] are the rects of every card that is not selected. The
/// cards of the result keep their layout, lie inside the canvas and clear
/// every card of [others] by [kCardClearGap] when the plain result would
/// overlap one. The map holds every selected card, also those that stay.
Map<String, Offset>? arrangeResult(
  ArrangeCommand command,
  List<ProjectorNode> selected,
  List<Rect> others, {
  ArrangeGridOptions? grid,
}) {
  if (selected.length < command.minSelected) return null;
  final Map<String, Offset> proposed;
  switch (command) {
    case ArrangeCommand.alignLeft:
    case ArrangeCommand.alignHorizontalCenters:
    case ArrangeCommand.alignRight:
    case ArrangeCommand.alignTop:
    case ArrangeCommand.alignVerticalCenters:
    case ArrangeCommand.alignBottom:
      proposed = alignCards(selected, command);
    case ArrangeCommand.distributeHorizontally:
    case ArrangeCommand.distributeVertically:
      proposed = distributeCards(selected, command);
    case ArrangeCommand.arrangeInGrid:
      final options = grid;
      if (options == null) return null;
      final origin = boundsOf([for (final n in selected) cardRect(n.x, n.y)])
          .topLeft;
      proposed = gridPositions(
        gridOrdered(selected, options.order),
        columns: options.columns,
        horizontalGap: options.horizontalGap,
        verticalGap: options.verticalGap,
        origin: origin,
      );
  }
  return settleArranged(proposed, others);
}

/// [proposed] (card id to top-left) kept inside the canvas as a whole, and,
/// when that overlaps a card of [others], moved as one block to the nearest
/// free spot 20 px clear of them. Null when the block is larger than the
/// canvas or no spot is free anywhere.
Map<String, Offset>? settleArranged(
  Map<String, Offset> proposed,
  List<Rect> others,
) {
  if (proposed.isEmpty) return proposed;
  final rects = [for (final p in proposed.values) cardRect(p.dx, p.dy)];
  final bounds = boundsOf(rects);
  var shift = clampShiftToCanvas(bounds, Offset.zero);
  final inside = bounds.shift(shift);
  if (inside.left < 0 ||
      inside.top < 0 ||
      inside.right > kCanvasWidth ||
      inside.bottom > kCanvasHeight) {
    return null;
  }
  final moved = [for (final r in rects) r.shift(shift)];
  if (blockHitsOtherCard(moved, others)) {
    final settled = nearestFreeSpot(
      block: moved,
      others: others,
      pointer: inside.center,
    );
    if (settled == null) return null;
    shift += settled - inside.topLeft;
  }
  return {for (final e in proposed.entries) e.key: e.value + shift};
}

/// The ids of [nodes] ranked as the canvas reads them, for tie-breaks.
Map<String, int> _readingRank(List<ProjectorNode> nodes) => {
  for (final (i, n) in layoutOrder(nodes).indexed) n.id: i,
};

// Align

/// [selected] aligned to the edge or centre of their bounding box named by
/// [command] (one of the six Align commands). Only the aligned axis changes,
/// in whole pixels. Cards that then overlap or end closer than the spread gap
/// move along the other axis to the standard gap, so aligned cards end at
/// least that far apart and cards already farther apart keep their place, see
/// [_spreadOverlaps].
Map<String, Offset> alignCards(
  List<ProjectorNode> selected,
  ArrangeCommand command,
) {
  final bounds = boundsOf([for (final n in selected) cardRect(n.x, n.y)]);
  final aligned = <String, Offset>{};
  for (final n in selected) {
    aligned[n.id] = switch (command) {
      ArrangeCommand.alignLeft => Offset(bounds.left, n.y),
      ArrangeCommand.alignRight => Offset(bounds.right - kCardWidth, n.y),
      ArrangeCommand.alignHorizontalCenters => Offset(
        (bounds.center.dx - kCardWidth / 2).roundToDouble(),
        n.y,
      ),
      ArrangeCommand.alignTop => Offset(n.x, bounds.top),
      ArrangeCommand.alignBottom => Offset(n.x, bounds.bottom - kCardHeight),
      ArrangeCommand.alignVerticalCenters => Offset(
        n.x,
        (bounds.center.dy - kCardHeight / 2).roundToDouble(),
      ),
      _ => throw ArgumentError.value(
        command,
        'command',
        'not an Align command',
      ),
    };
  }
  // Aligned on x (Left, Centers, Right): the cards share a column and can
  // overlap in y, so they spread down; aligned on y they spread to the right.
  final spreadDown =
      command == ArrangeCommand.alignLeft ||
      command == ArrangeCommand.alignHorizontalCenters ||
      command == ArrangeCommand.alignRight;
  return _spreadOverlaps(selected, aligned, spreadDown: spreadDown);
}

/// Spreads cards of [aligned] that overlap or end closer than the spread gap
/// after an alignment, in their old order: by their old position along the
/// aligned axis (a column Align Top turns into a row keeps its top-to-bottom
/// order), ties by the spread axis, then as the canvas reads them. The first
/// keeps its place; each next one whose span on the other axis overlaps a
/// placed card and that is closer to it than the gap (touching counts) moves
/// along the spread axis to the gap past it, [kGridHGap] side by side or
/// [kGridVGap] below, and is tested again. A card already that far from every
/// placed card keeps its position, so aligned cards end at least the standard
/// gap apart without a wider gap being squeezed. A line that would be longer than
/// the canvas wraps: the card goes to the start of a new line, below the line
/// with a [kGridVGap] gap (side by side) or right of it with a [kGridHGap]
/// gap (one below another), order kept. A shorter line stays whole even where
/// it passes the canvas edge, because the clamp of the whole block pulls it
/// inside.
Map<String, Offset> _spreadOverlaps(
  List<ProjectorNode> selected,
  Map<String, Offset> aligned, {
  required bool spreadDown,
}) {
  double along(Offset o) => spreadDown ? o.dy : o.dx;
  double across(Offset o) => spreadDown ? o.dx : o.dy;
  Offset at(double along, double across) =>
      spreadDown ? Offset(across, along) : Offset(along, across);
  final sizeAlong = spreadDown ? kCardHeight : kCardWidth;
  final sizeAcross = spreadDown ? kCardWidth : kCardHeight;
  final gapAlong = spreadDown ? kGridVGap : kGridHGap;
  final gapAcross = spreadDown ? kGridHGap : kGridVGap;
  final canvasAlong = spreadDown ? kCanvasHeight : kCanvasWidth;

  final rank = _readingRank(selected);
  final order = [...selected]
    ..sort((a, b) {
      final oldA = Offset(a.x, a.y);
      final oldB = Offset(b.x, b.y);
      // A column that Align Top turns into a row reads top to bottom: the
      // old order is along the axis that was aligned.
      final byAligned = across(oldA).compareTo(across(oldB));
      if (byAligned != 0) return byAligned;
      final bySpread = along(oldA).compareTo(along(oldB));
      return bySpread != 0 ? bySpread : rank[a.id]!.compareTo(rank[b.id]!);
    });
  final lineStart = order.map((n) => along(Offset(n.x, n.y))).reduce(min);

  final placed = <Rect>[];
  final result = <String, Offset>{};
  for (final node in order) {
    final home = aligned[node.id]!;
    late Offset spot;
    for (var line = 0; ; line++) {
      var a = line == 0 ? along(home) : lineStart;
      final b = across(home) + line * (sizeAcross + gapAcross);
      while (true) {
        final corner = at(a, b);
        final rect = cardRect(corner.dx, corner.dy);
        // A placed card is a hit when it overlaps on the other axis and ends
        // closer than the spread gap along this one (touching counts), so
        // widening it by the gap along the spread axis finds both cases.
        final hits = placed
            .where(
              (p) => rectsOverlap(
                spreadDown
                    ? Rect.fromLTRB(
                        p.left,
                        p.top - gapAlong,
                        p.right,
                        p.bottom + gapAlong,
                      )
                    : Rect.fromLTRB(
                        p.left - gapAlong,
                        p.top,
                        p.right + gapAlong,
                        p.bottom,
                      ),
                rect,
              ),
            )
            .toList();
        if (hits.isEmpty) break;
        a =
            hits.map((p) => spreadDown ? p.bottom : p.right).reduce(max) +
            gapAlong;
      }
      final moved = line > 0 || a != along(home);
      // Only a line that is itself longer than the canvas wraps. One that
      // merely reaches past the edge from where the cards stand is built
      // whole and pulled inside by the clamp of the whole block.
      final wraps =
          moved &&
          a + sizeAlong - lineStart > canvasAlong &&
          line < selected.length;
      if (wraps) continue;
      spot = at(a, b);
      break;
    }
    placed.add(cardRect(spot.dx, spot.dy));
    result[node.id] = spot;
  }
  return result;
}

// Distribute

/// [selected] (3 or more) with equal gaps along one axis: the two outer cards
/// stay and the cards between keep their order. The gap is a whole number of
/// pixels and the leftover pixels go to the first gaps. When the cards are
/// wider than the span the gap is [kGridHGap] (horizontally) or [kGridVGap]
/// (vertically) and the row grows away from the first card, so the last card
/// moves too. Only the distributed axis changes.
Map<String, Offset> distributeCards(
  List<ProjectorNode> selected,
  ArrangeCommand command,
) {
  final horizontal = command == ArrangeCommand.distributeHorizontally;
  if (!horizontal && command != ArrangeCommand.distributeVertically) {
    throw ArgumentError.value(command, 'command', 'not a Distribute command');
  }
  double along(ProjectorNode n) => horizontal ? n.x : n.y;
  double across(ProjectorNode n) => horizontal ? n.y : n.x;
  final size = horizontal ? kCardWidth : kCardHeight;
  final minGap = horizontal ? kGridHGap : kGridVGap;

  final rank = _readingRank(selected);
  final order = [...selected]
    ..sort((a, b) {
      final byAlong = along(a).compareTo(along(b));
      if (byAlong != 0) return byAlong;
      final byAcross = across(a).compareTo(across(b));
      return byAcross != 0 ? byAcross : rank[a.id]!.compareTo(rank[b.id]!);
    });
  final n = order.length;
  final first = along(order.first);
  final lastEnd = along(order.last) + size;
  final room = lastEnd - first - n * size;

  final gaps = <double>[];
  if (room < 0) {
    gaps.addAll(List.filled(n - 1, minGap));
  } else {
    final whole = room.floor();
    final base = whole ~/ (n - 1);
    final extra = whole % (n - 1);
    for (var i = 0; i < n - 1; i++) {
      gaps.add((base + (i < extra ? 1 : 0)).toDouble());
    }
  }

  final result = <String, Offset>{};
  var position = first;
  for (var i = 0; i < n; i++) {
    final node = order[i];
    // The last card of a distribution that fits stays exactly where it is.
    final p = i == n - 1 && room >= 0 ? along(node) : position;
    result[node.id] = horizontal ? Offset(p, node.y) : Offset(node.x, p);
    if (i < n - 1) position += size + gaps[i];
  }
  return result;
}

// Grid

/// The cells of a grid with [columns] columns, filled row by row by
/// [ordered], the first cell with its top-left at [origin].
Map<String, Offset> gridPositions(
  List<ProjectorNode> ordered, {
  required int columns,
  required double horizontalGap,
  required double verticalGap,
  required Offset origin,
}) => {
  for (final (i, n) in ordered.indexed)
    n.id: Offset(
      origin.dx + (i % columns) * (kCardWidth + horizontalGap),
      origin.dy + (i ~/ columns) * (kCardHeight + verticalGap),
    ),
};

/// The canvas size of a grid of [columns] by [rows] cards.
Size gridSize({
  required int columns,
  required int rows,
  required double horizontalGap,
  required double verticalGap,
}) => Size(
  columns * kCardWidth + (columns - 1) * horizontalGap,
  rows * kCardHeight + (rows - 1) * verticalGap,
);
