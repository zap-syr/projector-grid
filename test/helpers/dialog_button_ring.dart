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
/// Call from `main`; the strategy goes back after each test.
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
/// the Tab order of the screen under test does not reach.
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

/// The visible face of [button]: the `Material` its `ButtonStyleButton`
/// paints (fill, shape and ink), whatever box the button's own widget has.
Finder faceOf(Finder button) =>
    find.descendant(of: button, matching: find.byType(Material)).first;

/// The corner radius of [button]'s face, read from its own shape: half the
/// height of a stadium, half the width of a circle, the corner of a rounded
/// rectangle (never more than half the shortest side).
double faceRadius(WidgetTester tester, Finder button) {
  final face = tester.widget<Material>(faceOf(button));
  final size = tester.getSize(faceOf(button));
  final half = size.shortestSide / 2;
  final shape = face.shape;
  final radius = switch (shape) {
    StadiumBorder() => half,
    CircleBorder() => half,
    RoundedRectangleBorder(:final borderRadius) =>
      borderRadius.resolve(TextDirection.ltr).topLeft.x,
    _ => throw StateError('no radius for $shape'),
  };
  return radius > half ? half : radius;
}

/// The ring look of one button, end to end, on the Windows target: Tab (or
/// [viaTab] false: a direct focus) reaches it and shows exactly one ring,
/// outside, 2 px away, as round as the button's own face and as big as its
/// box (and [face] when given), clipped by nothing; the Material focus tint
/// is off while hover stays; a mouse press hides the ring and the next key
/// brings it back. Nothing is pressed: the pointer is cancelled.
///
/// [radius] is what the code is meant to pass; it is also checked against the
/// face's own shape, so a wrong radius fails here. [height] checks the face's
/// height alone, for a button whose width follows its label. [stationary]
/// false lets a button in a scroll body move with the scroll (its size must
/// still not change).
Future<void> expectRingedButton(
  WidgetTester tester,
  Finder button, {
  required double radius,
  Size? face,
  double? height,
  bool viaTab = true,
  bool stationary = true,
  bool focusSurvivesPress = true,
}) async {
  expect(button, findsOneWidget);
  if (!hasFocusInside(tester, button)) {
    expect(shownFocusRing(tester, button), isNull, reason: 'no ring at rest');
  }
  final rest = tester.getRect(button);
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
  expect(ring.distance, 2);
  expect(ring.radius, radius);
  expect(
    ring.radius,
    closeTo(faceRadius(tester, button), 0.01),
    reason:
        'the ring is as round as the face (face '
        '${tester.getSize(faceOf(button))}, button box '
        '${tester.getSize(button)})',
  );
  final box = tester.getSize(button);
  // The ring paints only: the button keeps its rect when it takes focus. Not
  // for a button in a scroll body, which Tab may scroll into view.
  if (stationary) {
    expect(tester.getRect(button), rest, reason: 'focus moves nothing');
  } else {
    expect(box, rest.size, reason: 'focus resizes nothing');
  }
  expect(
    tester.getSize(find.byWidget(ring)),
    box,
    reason: 'the ring is around the button, nothing between',
  );
  expect(
    tester.getSize(faceOf(button)),
    box,
    reason: 'the button box is its visible face',
  );
  if (face != null) expect(box, face);
  if (height != null) expect(box.height, height, reason: 'face height');
  expect(clipCuttingRing(tester, button), isNull, reason: 'no clip cuts it');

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

  await expectRingHidesOnPress(
    tester,
    button,
    focusSurvivesPress: focusSurvivesPress,
  );
}

/// With [button] keyboard-focused and ringed: a mouse press anywhere on it
/// hides every ring, and the next key brings its ring back ([focusSurvivesPress]
/// false: where a press hands the focus to its row, only the hiding is
/// checked).
Future<void> expectRingHidesOnPress(
  WidgetTester tester,
  Finder button, {
  bool focusSurvivesPress = true,
}) async {
  final press = await tester.startGesture(
    tester.getCenter(button),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  expect(shownRingCount(tester), 0, reason: 'no ring after a mouse press');
  await press.cancel();
  await tester.pump();
  expect(shownRingCount(tester), 0);
  if (!focusSurvivesPress) return;
  await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  expect(
    shownFocusRing(tester, button),
    isNotNull,
    reason: 'the next key brings the ring back',
  );
  expect(shownRingCount(tester), 1);
}

/// [button]'s ring (its box grown by the 2 px gap and the 2 px stroke) lies
/// inside [container]'s rect on every side.
void expectRingInside(WidgetTester tester, Finder button, Finder container) {
  final ring = tester.getRect(button).inflate(4);
  final box = tester.getRect(container.first);
  expect(
    box.contains(ring.topLeft) && box.contains(ring.bottomRight),
    isTrue,
    reason: 'ring $ring inside $box',
  );
}

/// The first clip around [button] (a clipping `Material`, `ClipRRect`,
/// `ClipRect` or `ClipPath`, or a scroll viewport: a `ListView`, a dialog
/// body, which clip hard) that cuts the ring: the button's box grown by the
/// 2 px gap and the 2 px stroke must fit inside it. Null when none does.
String? clipCuttingRing(WidgetTester tester, Finder button) =>
    clipCuttingRingOf(tester.renderObject<RenderBox>(button));

/// [clipCuttingRing] for a render box.
String? clipCuttingRingOf(RenderBox box) {
  final ring = (box.localToGlobal(Offset.zero) & box.size).inflate(4);
  RenderObject? up = box.parent;
  while (up != null) {
    final clips = switch (up) {
      RenderClipRect(:final clipBehavior) => clipBehavior != Clip.none,
      RenderClipRRect(:final clipBehavior) => clipBehavior != Clip.none,
      RenderClipPath(:final clipBehavior) => clipBehavior != Clip.none,
      RenderPhysicalModel(:final clipBehavior) => clipBehavior != Clip.none,
      RenderPhysicalShape(:final clipBehavior) => clipBehavior != Clip.none,
      // A list that leaves its ring room to a mask and a clip around it does
      // not cut itself; the mask is the cut, at its own bounds.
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

/// Presses Tab [steps] times and, at every stop whose control wears a
/// [RingFocus] (a button), checks what Tab left on screen: the ring (4 px
/// past the control's box) must lie inside every clip and scroll viewport
/// around it, see [clipCuttingRing]. Returns one line per cut stop and the
/// number of ringed stops met, so a walk that never reached a button cannot
/// pass. Fields, switches and rows have no [RingFocus] and are not measured.
Future<({List<String> cuts, int stops})> tabWalkCuts(
  WidgetTester tester, {
  int steps = 60,
}) async {
  final cuts = <String>[];
  var stops = 0;
  for (var i = 0; i < steps; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) continue;
    Element? ring;
    focused.visitAncestorElements((e) {
      if (e.widget is RingFocus) {
        ring = e;
        return false;
      }
      return true;
    });
    final box = ring?.renderObject;
    if (box is! RenderBox || !box.attached) continue;
    stops++;
    final cut = clipCuttingRingOf(box);
    if (cut != null) {
      final at = box.localToGlobal(Offset.zero) & box.size;
      cuts.add('stop $i at $at: $cut');
    }
  }
  return (cuts: cuts, stops: stops);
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
/// inside a [RingFocus] of their own, as `Type#key at rect` lines. Skipped:
/// the parts of a menu or a dropdown (other controls with their own look),
/// and a button laid out invisibly only to size a neighbour (under a
/// `Visibility` that is off). Buttons below a widget [except] finds are
/// skipped too (a shared card another sweep owns).
List<String> buttonsWithoutRing(
  WidgetTester tester, {
  Finder? within,
  Finder? except,
}) {
  final lines = <String>[];
  final skipped = except?.evaluate().toSet() ?? const <Element>{};
  for (final element in buttonsIn(within).evaluate()) {
    var ringed = false;
    var exempt = false;
    final buttonBox = element.renderObject! as RenderBox;
    element.visitAncestorElements((a) {
      if (skipped.contains(a)) {
        exempt = true;
        return false;
      }
      final w = a.widget;
      if (w is RingFocus) {
        // The nearest ring is this button's own only when it is as big as
        // the button: a ring further up around something bigger is not.
        final ringBox = a.renderObject;
        final own =
            ringBox is RenderBox &&
            (ringBox.size.width - buttonBox.size.width).abs() <= 1 &&
            (ringBox.size.height - buttonBox.size.height).abs() <= 1;
        ringed = own;
        return false;
      }
      if (w is MenuItemButton || w is SubmenuButton || w is DropdownMenu) {
        exempt = true;
        return false;
      }
      if (w is Visibility && !w.visible) {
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
