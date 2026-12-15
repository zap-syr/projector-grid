import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';

/// True when the primary focus sits on [target] or somewhere inside it.
bool hasFocusInside(WidgetTester tester, Finder target) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  final root = tester.element(target);
  var inside = false;
  focused.visitAncestorElements((e) {
    inside = e == root;
    return !inside;
  });
  return inside;
}

/// The [FocusRing] at [target] (or the nearest one around it, else the first
/// one inside it) when it paints a ring right now; null while it paints
/// nothing.
FocusRing? shownFocusRing(WidgetTester tester, Finder target) {
  final widget = target.evaluate().first.widget;
  final Finder ring;
  if (widget is FocusRing) {
    ring = target;
  } else {
    final around = find.ancestor(of: target, matching: find.byType(FocusRing));
    ring = around.evaluate().isNotEmpty
        ? around
        : find.descendant(of: target, matching: find.byType(FocusRing));
  }
  final focusRing = tester.widget<FocusRing>(ring.first);
  final paint = find
      .descendant(
        of: find.byWidget(focusRing),
        matching: find.byType(CustomPaint),
      )
      .first;
  return tester.widget<CustomPaint>(paint).foregroundPainter == null
      ? null
      : focusRing;
}
