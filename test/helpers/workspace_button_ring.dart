import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import 'focus_ring_probe.dart';

/// Keeps Flutter's highlight mode on `traditional` whatever the last pointer
/// was, so a click test cannot pass just because the mode flipped to touch.
/// Call from `setUp`; the strategy goes back in `tearDown`.
void pinTraditionalHighlight() {
  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });
}

/// Presses Tab until the focus sits on [target] or inside it (at most [limit]
/// presses). False when it never gets there.
Future<bool> tabOnto(
  WidgetTester tester,
  Finder target, {
  int limit = 120,
}) async {
  for (var i = 0; i < limit; i++) {
    if (hasFocusInside(tester, target)) return true;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  return hasFocusInside(tester, target);
}

/// Gives the focus to the first focusable node inside [target], for a button
/// the Tab order of the page under test does not reach (the main window's
/// toolbar sits outside the body's focus scope).
bool focusInside(WidgetTester tester, Finder target) {
  final root = tester.element(target);
  for (final node in FocusManager.instance.rootScope.descendants) {
    final context = node.context;
    if (context == null || !node.canRequestFocus || node.skipTraversal) {
      continue;
    }
    var inside = false;
    context.visitAncestorElements((e) {
      inside = e == root;
      return !inside;
    });
    if (inside) {
      node.requestFocus();
      return true;
    }
  }
  return false;
}

/// How many focus rings paint something right now, anywhere on screen.
int shownRingCount(WidgetTester tester) {
  var shown = 0;
  for (final ring in tester.widgetList<FocusRing>(find.byType(FocusRing))) {
    // The first painter below a ring is its own.
    final paint = tester.widget<CustomPaint>(
      find
          .descendant(
            of: find.byWidget(ring),
            matching: find.byType(CustomPaint),
          )
          .first,
    );
    if (paint.foregroundPainter != null) shown++;
  }
  return shown;
}

/// The ring look of one button, end to end, on the Windows target:
/// Tab reaches it and shows exactly one ring, outside, 2 px away, [radius]
/// round, as big as the button's own box (and [face], when given); the focus
/// tint is off while hover stays; a mouse press hides the ring and the next key
/// brings it back. Nothing is pressed: the pointer is cancelled.
Future<void> expectRingedButton(
  WidgetTester tester,
  Finder button, {
  required double radius,
  Size? face,
  bool viaTab = true,
  double distance = 2,
}) async {
  expect(button, findsOneWidget);
  if (!hasFocusInside(tester, button)) {
    expect(shownFocusRing(tester, button), isNull, reason: 'no ring at rest');
  }
  if (viaTab) {
    expect(
      await tabOnto(tester, button),
      isTrue,
      reason: 'Tab reaches the button',
    );
  } else {
    expect(focusInside(tester, button), isTrue);
    await tester.pump();
  }
  // Focus that came from an earlier click is not keyboard focus yet.
  await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  final ring = shownFocusRing(tester, button);
  expect(ring, isNotNull, reason: 'the focused button wears the ring');
  expect(shownRingCount(tester), 1, reason: 'one ring on screen');
  expect(ring!.outside, isTrue);
  expect(ring.distance, distance);
  expect(ring.radius, radius);
  final box = tester.getSize(button);
  expect(
    tester.getSize(find.byWidget(ring)),
    box,
    reason: 'the ring is around the button, nothing between',
  );
  if (face != null) expect(box, face);
  expect(
    clipCuttingRing(tester, button, reach: distance + 2),
    isNull,
    reason: 'no clip or viewport cuts it',
  );
  // A ring that is not a stadium or a circle must not exceed half the face.
  expect(radius, lessThanOrEqualTo(box.shortestSide / 2));

  final ink = tester
      .widgetList<InkWell>(
        find.descendant(of: button, matching: find.byType(InkWell)),
      )
      .first;
  expect(
    ink.overlayColor!.resolve({WidgetState.focused})!.a,
    0,
    reason: 'no Material focus tint',
  );
  expect(
    ink.overlayColor!.resolve({WidgetState.hovered})?.a ?? 0,
    greaterThan(0),
    reason: 'hover keeps its look',
  );

  final press = await tester.startGesture(
    tester.getCenter(button),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  expect(shownRingCount(tester), 0, reason: 'no ring after a mouse press');
  await press.cancel();
  await tester.pump();
  expect(shownRingCount(tester), 0);
  await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  expect(
    shownFocusRing(tester, button),
    isNotNull,
    reason: 'the next key brings the ring back',
  );
  expect(shownRingCount(tester), 1);
}

/// The first clip around [button] (a clipping `Material`, `ClipRRect`,
/// `ClipRect` or `ClipPath`, or a scroll viewport: a `ListView`, a
/// `SingleChildScrollView`, which clip hard) that cuts the ring: the button's
/// box grown by [reach] (the gap and the 2 px stroke, 4 px by default) must
/// fit inside it. Null when none does.
String? clipCuttingRing(
  WidgetTester tester,
  Finder button, {
  double reach = 4,
}) {
  return clipCuttingRingOf(tester.renderObject<RenderBox>(button), reach);
}

/// [clipCuttingRing] for a render box.
String? clipCuttingRingOf(RenderBox box, double reach) {
  final ring = (box.localToGlobal(Offset.zero) & box.size).inflate(reach);
  RenderObject? up = box.parent;
  while (up != null) {
    final clips = switch (up) {
      RenderClipRect(:final clipBehavior) => clipBehavior != Clip.none,
      RenderClipRRect(:final clipBehavior) => clipBehavior != Clip.none,
      RenderClipPath(:final clipBehavior) => clipBehavior != Clip.none,
      RenderPhysicalModel(:final clipBehavior) => clipBehavior != Clip.none,
      RenderPhysicalShape(:final clipBehavior) => clipBehavior != Clip.none,
      // A viewport that does not clip (a list that leaves its ring room to a
      // mask around it) is not a cut; the mask is, at its own bounds.
      RenderViewport(:final clipBehavior) => clipBehavior != Clip.none,
      RenderShaderMask() => true,
      RenderAbstractViewport() => true,
      _ => false,
    };
    if (clips && up is RenderBox) {
      final rect = up.localToGlobal(Offset.zero) & up.size;
      final fits =
          rect.left <= ring.left + 0.01 &&
          rect.top <= ring.top + 0.01 &&
          rect.right >= ring.right - 0.01 &&
          rect.bottom >= ring.bottom - 0.01;
      if (!fits) return '${up.runtimeType} $rect cuts the ring $ring';
    }
    up = up.parent;
  }
  return null;
}

/// Presses Tab (Shift+Tab with [reverse]) [steps] times and, at every stop
/// inside [within], measures what Tab left on screen: the focused control's
/// ring must not be cut by a clip or scroll viewport (see [clipCuttingRing]).
/// Returns one line per cut stop, and the number of stops inside [within] in
/// [stopsInside], so a walk that never entered it cannot pass.
Future<({List<String> cuts, int stopsInside})> tabWalkCuts(
  WidgetTester tester,
  Finder within, {
  int steps = 80,
  bool reverse = false,
}) async {
  final cuts = <String>[];
  var inside = 0;
  for (var i = 0; i < steps; i++) {
    if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    if (context == null || !hasFocusInside(tester, within)) continue;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) continue;
    // Only a control that wears the ring: the InkWell controls (a colour
    // swatch) have no ring to cut.
    final ring = context.findAncestorWidgetOfExactType<FocusRing>();
    if (ring == null) continue;
    inside++;
    final cut = clipCuttingRingOf(box, ring.distance + 2);
    if (cut != null) {
      cuts.add('stop $i ${box.localToGlobal(Offset.zero) & box.size}: $cut');
    }
  }
  return (cuts: cuts, stopsInside: inside);
}

/// Every button below [within] (or on screen): the [ButtonStyleButton]s and
/// the [IconButton]s, an icon button counted once (it builds a
/// [ButtonStyleButton] of its own).
Finder buttonsIn([Finder? within]) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is IconButton ||
        (w is ButtonStyleButton &&
            !w.runtimeType.toString().startsWith('_IconButton')),
  );
  return within == null ? all : find.descendant(of: within, matching: all);
}

/// The buttons ([ButtonStyleButton] and [IconButton]) on screen that are not
/// inside a [RingFocus] of their own, as `Type#key at rect` lines. Menu items
/// (a [MenuItemButton] builds a [TextButton]) and the dropdown field's arrow
/// are other controls with their own look and are skipped.
List<String> buttonsWithoutRing(WidgetTester tester, {Finder? within}) {
  final lines = <String>[];
  for (final element in buttonsIn(within).evaluate()) {
    var ringed = false;
    var exempt = false;
    element.visitAncestorElements((a) {
      final w = a.widget;
      if (w is RingFocus) {
        ringed = true;
        return false;
      }
      if (w is MenuItemButton || w is SubmenuButton || w is DropdownMenu) {
        exempt = true;
        return false;
      }
      return true;
    });
    if (ringed || exempt) continue;
    final box = element.renderObject! as RenderBox;
    final at = box.localToGlobal(Offset.zero) & box.size;
    lines.add('${element.widget.runtimeType}#${element.widget.key} at $at');
  }
  return lines;
}
