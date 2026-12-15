import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';

import 'focus_ring_probe.dart';

/// One Tab, then the frame after the scroll that follows focus.
Future<void> tabOnce(WidgetTester tester, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.pump();
}

/// Tabs until the focus is inside [target]; false when [max] stops pass.
Future<bool> tabTo(
  WidgetTester tester,
  Finder target, {
  int max = 80,
  bool shift = false,
}) async {
  for (var i = 0; i < max; i++) {
    await tabOnce(tester, shift: shift);
    if (hasFocusInside(tester, target)) return true;
  }
  return false;
}

/// The viewport of the first dialog scroll body under [inside] (the whole
/// screen's when null).
Rect bodyViewport(WidgetTester tester, {Finder? inside}) => tester.getRect(
  find
      .descendant(
        of: inside ?? find.byType(DialogScrollBody).first,
        matching: find.byType(Scrollable),
      )
      .first,
);

/// The outer edge of the ring around [appSwitch]'s track.
Rect switchRing(WidgetTester tester, Finder appSwitch) => tester
    .getRect(
      find.descendant(of: appSwitch, matching: find.byType(FocusRing)).first,
    )
    .inflate(AppSwitch.ringReach);

/// [ring] ends at least [clear] px above the bottom fade of the scroll body
/// under [inside]. A body scrolled to its end has no bottom fade: the ring
/// only has to be inside it then.
void expectClearOfBottomFade(
  WidgetTester tester,
  Rect ring, {
  required Finder inside,
  double clear = 4,
}) {
  final scrollable = find
      .descendant(of: inside, matching: find.byType(Scrollable))
      .first;
  final viewport = tester.getRect(scrollable);
  final position = tester.state<ScrollableState>(scrollable).position;
  final atEnd = position.pixels >= position.maxScrollExtent - 0.5;
  final limit = atEnd
      ? viewport.bottom
      : viewport.bottom - ScrollFade.defaultExtent - clear;
  expect(
    ring.bottom,
    lessThanOrEqualTo(limit),
    reason: 'ring $ring clear of the bottom of $viewport (atEnd: $atEnd)',
  );
}

/// [ring] lies fully inside [viewport] (a control scrolled to from above or
/// wrapped to is in view, ring included).
void expectInView(Rect ring, Rect viewport) {
  expect(ring.top, greaterThanOrEqualTo(viewport.top), reason: 'top of $ring');
  expect(
    ring.bottom,
    lessThanOrEqualTo(viewport.bottom),
    reason: 'bottom of $ring in $viewport',
  );
}
