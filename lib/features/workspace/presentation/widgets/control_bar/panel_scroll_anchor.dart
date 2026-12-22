import 'package:material_ui/material_ui.dart';

import 'panel_card_view.dart';

/// Keeps the card the user is looking at where it is on screen while the cards
/// above it change height: Edit mode puts rows into them, and without this the
/// list jumps by what they gained or lost.
///
/// [hold] is called while the tree still has the old layout, [restore] after
/// the frame that laid out the new one; the scroll offset moves by the shift
/// of the first card in view, with no animation.
class PanelScrollAnchor {
  PanelScrollAnchor({required this.controller, required this.body});

  final ScrollController controller;

  /// The key of the scrolling body: its top is the top of what is in view.
  final GlobalKey body;

  ({String id, double y})? _held;

  /// Remembers the first card whose bottom is below the top of the body, and
  /// where its top is.
  void hold() {
    _held = null;
    final root = body.currentContext;
    final bodyBox = root?.findRenderObject();
    if (root is! Element || bodyBox is! RenderBox) return;
    for (final (id, box) in _cards(root)) {
      final y = _top(box, bodyBox);
      if (y != null && y + box.size.height > 0) {
        _held = (id: id, y: y);
        return;
      }
    }
  }

  /// Scrolls so the held card is back at the y it had; nothing when it is
  /// gone, was never laid out, or did not move.
  void restore() {
    final held = _held;
    _held = null;
    final root = body.currentContext;
    final bodyBox = root?.findRenderObject();
    if (held == null || !controller.hasClients) return;
    if (root is! Element || bodyBox is! RenderBox) return;
    for (final (id, box) in _cards(root)) {
      if (id != held.id) continue;
      final y = _top(box, bodyBox);
      if (y == null) return;
      final shift = y - held.y;
      if (shift.abs() < 0.5) return;
      final p = controller.position;
      p.jumpTo((p.pixels + shift).clamp(p.minScrollExtent, p.maxScrollExtent));
      return;
    }
  }

  /// The y of [box]'s top in [bodyBox], scroll offset included; null before
  /// the first layout.
  static double? _top(RenderBox box, RenderBox bodyBox) {
    if (!box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: bodyBox).dy;
  }

  /// The cards under [root], top to bottom.
  static List<(String, RenderBox)> _cards(Element root) {
    final found = <(String, RenderBox)>[];
    void visit(Element e) {
      final w = e.widget;
      if (w is PanelCardView) {
        final box = e.renderObject;
        if (box is RenderBox) found.add((w.card.id, box));
        return;
      }
      e.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }
}
