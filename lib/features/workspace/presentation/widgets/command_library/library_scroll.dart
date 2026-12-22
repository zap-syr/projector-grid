import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../common/scroll_fade.dart';

/// Scrolls the scroll view [controller] drives so that [item] (a row of it)
/// stands whole between the two fades, with room for a 2 px focus ring round
/// it. `Scrollable.ensureVisible` stops at the viewport's edge, where the row
/// would sit under a fade with its ring clipped.
///
/// Does nothing when the row is already clear, or has no box yet.
void revealClearOfFade(BuildContext item, ScrollController controller) {
  if (!controller.hasClients) return;
  final box = item.findRenderObject();
  final viewport = Scrollable.maybeOf(item)?.context.findRenderObject();
  if (box is! RenderBox || viewport is! RenderBox || !box.attached) return;
  final height = viewport.size.height;
  if (height == 0) return;
  // The fade is its extent, or a sixth of a short viewport; 2 px more for
  // the ring.
  final margin = math.min(ScrollFade.defaultExtent, height / 6) + 2;
  final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
  final bottom = top + box.size.height;
  final delta = top < margin
      ? top - margin
      : bottom > height - margin
      ? bottom - (height - margin)
      : 0.0;
  if (delta == 0) return;
  final position = controller.position;
  final target = (position.pixels + delta).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if (target == position.pixels) return;
  controller.animateTo(
    target,
    duration: const Duration(milliseconds: 120),
    curve: Curves.easeOut,
  );
}
