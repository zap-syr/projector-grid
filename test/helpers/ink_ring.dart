import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import 'focus_ring_probe.dart';
import 'workspace_button_ring.dart' as ws;

/// Whether [w] can take keyboard focus: a handler is set and it asks for it.
bool _inkTakesFocus(InkWell w) =>
    w.canRequestFocus &&
    (w.onTap != null ||
        w.onDoubleTap != null ||
        w.onLongPress != null ||
        w.onTapDown != null ||
        w.onSecondaryTap != null);

/// The `InkWell`s on screen (below [within], when given) that take keyboard
/// focus and are not in a ring of their own, as `creator chain at rect` lines.
///
/// A ring is the nearest [RingFocus] or [FocusRing] above the `InkWell` that
/// is as big as the `InkWell` (or up to 2 px bigger, a card whose 1 px border
/// sits around its `InkWell`): one further up around something bigger is
/// not its own. Skipped: an `InkWell` that is part of a Material control
/// with a look of its own (a button, a menu item, a dropdown, a switch or a
/// checkbox), and one that is not on screen (under a `Visibility`, `Offstage`
/// or `ExcludeFocus` that hides it, or a laid-out-but-unpainted copy).
List<String> inkWellsWithoutRing(WidgetTester tester, {Finder? within}) {
  final lines = <String>[];
  final all = within == null
      ? find.byType(InkWell)
      : find.descendant(of: within, matching: find.byType(InkWell));
  for (final element in all.evaluate()) {
    final ink = element.widget as InkWell;
    if (!_inkTakesFocus(ink)) continue;
    final box = element.renderObject;
    if (box is! RenderBox || !box.attached || !box.hasSize) continue;
    var ringed = false;
    var exempt = false;
    element.visitAncestorElements((a) {
      final w = a.widget;
      if (w is RingFocus || w is FocusRing) {
        final ringBox = a.renderObject;
        ringed =
            ringBox is RenderBox &&
            (ringBox.size.width - box.size.width).abs() <= 2 &&
            (ringBox.size.height - box.size.height).abs() <= 2;
        return false;
      }
      if (w is ButtonStyleButton ||
          w is IconButton ||
          w is MenuItemButton ||
          w is SubmenuButton ||
          w is DropdownMenu ||
          w is Switch ||
          w is Checkbox ||
          w is PopupMenuButton ||
          (w is Visibility && !w.visible) ||
          (w is Offstage && w.offstage) ||
          (w is ExcludeFocus && w.excluding)) {
        exempt = true;
        return false;
      }
      return true;
    });
    if (ringed || exempt) continue;
    final at = box.localToGlobal(Offset.zero) & box.size;
    lines.add('InkWell in ${_ancestorTypes(element)} at $at');
  }
  return lines;
}

/// The types of the widgets above [element], nearest first, so a line names
/// the app widget an `InkWell` belongs to.
String _ancestorTypes(Element element) {
  final types = <String>[];
  element.visitAncestorElements((a) {
    types.add('${a.widget.runtimeType}');
    return types.length < 24;
  });
  return types.join(' < ');
}

/// The `InkWell` at [control], or the first one below it.
Finder inkOf(Finder control) => control.evaluate().first.widget is InkWell
    ? control
    : find.descendant(of: control, matching: find.byType(InkWell)).first;

/// The corner radius of an `InkWell`'s own shape: its custom border, else its
/// border radius, never more than half the shortest side. This is what the
/// ring's radius must equal: the control's shape and its ring read one value.
double inkFaceRadius(WidgetTester tester, Finder ink) {
  final widget = tester.widget<InkWell>(ink);
  final half = tester.getSize(ink).shortestSide / 2;
  final border = widget.customBorder;
  final radius = switch (border) {
    StadiumBorder() || CircleBorder() => half,
    RoundedRectangleBorder(:final borderRadius) =>
      borderRadius.resolve(TextDirection.ltr).topLeft.x,
    null => (widget.borderRadius ?? BorderRadius.zero).topLeft.x,
    _ => throw StateError('no radius for $border'),
  };
  return radius > half ? half : radius;
}

/// A value that changes when [control] is activated, for [expectRingedInk]:
/// a counter (it must go up by one per press) or any other state (it must
/// change).
typedef ActivationState = Object Function();

/// The ring look of one keyboard-focusable `InkWell` control, end to end on
/// the Windows target. Focus reaches it ([viaTab] false: handed over directly
/// where Tab does not reach, the main window's toolbar and status bar) and it
/// shows exactly one ring, [distance] px away, [outside] it, as round as the
/// `InkWell`'s own shape (and [radius] when given) and as big as the
/// `InkWell`. Nothing between the ring and the screen clips it ([reach] px
/// out), the control keeps its rect and its Tab order, and the InkWell's own
/// focus fill is off. A mouse press hides the ring and the next key brings
/// it back; a mouse click leaves none.
///
/// [faceInset] is how much smaller the `InkWell` is than the face the ring
/// goes around, on every side: a card's 1 px border (the ring is as big as
/// the card, its radius the `InkWell`'s plus the inset).
///
/// [scrollsOnFocus]: the control sits in a scroll view that scrolls it clear
/// of the fades when focus arrives, so only its size is compared with rest.
///
/// The pointer press that checks the ring is cancelled, so nothing is
/// activated by it.
Future<void> expectRingedInk(
  WidgetTester tester,
  Finder control, {
  double? radius,
  double distance = 2,
  bool outside = true,
  bool viaTab = true,
  double? reach,
  double faceInset = 0,
  bool scrollsOnFocus = false,
}) async {
  expect(control, findsWidgets);
  final ink = inkOf(control);
  expect(ink, findsOneWidget);
  expect(shownFocusRingOrNull(tester, ink), isNull, reason: 'no ring at rest');
  final rest = tester.getRect(ink);
  if (viaTab) {
    expect(await ws.tabOnto(tester, ink), isTrue, reason: 'Tab reaches it');
  } else {
    expect(ws.focusInside(tester, ink), isTrue);
    await tester.pump();
  }
  // Focus that came from an earlier click is not keyboard focus yet.
  await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  final ring = shownFocusRingOrNull(tester, ink);
  expect(ring, isNotNull, reason: 'the focused control wears the ring');
  expect(ws.shownRingCount(tester), 1, reason: 'one ring on screen');
  expect(ring!.outside, outside);
  expect(ring.distance, distance);
  expect(
    ring.radius,
    closeTo(inkFaceRadius(tester, ink) + faceInset, 0.01),
    reason: 'the ring is as round as the control own shape',
  );
  if (radius != null) expect(ring.radius, radius);
  if (scrollsOnFocus) {
    expect(tester.getSize(ink), rest.size, reason: 'the ring resizes nothing');
  } else {
    expect(tester.getRect(ink), rest, reason: 'the ring moves nothing');
  }
  expect(
    tester.getSize(find.byWidget(ring)),
    tester.getSize(ink) + Offset(2 * faceInset, 2 * faceInset),
    reason: 'the ring is around the InkWell, nothing between',
  );
  if (outside) {
    expect(
      ws.clipCuttingRing(tester, find.byWidget(ring), reach: reach ?? 4),
      isNull,
      reason: 'no clip or viewport cuts the ring',
    );
  }
  expect(
    tester.widget<InkWell>(ink).focusColor,
    Colors.transparent,
    reason: 'no InkWell focus fill: the ring is the focus look',
  );
  expect(
    tester.widget<InkWell>(ink).overlayColor?.resolve({WidgetState.focused}),
    anyOf(isNull, predicate<Color>((c) => c.a == 0)),
    reason: 'no Material focus tint',
  );

  // A press hides the ring, the next key brings it back.
  final press = await tester.startGesture(
    tester.getCenter(ink),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  expect(ws.shownRingCount(tester), 0, reason: 'no ring after a press');
  await press.cancel();
  await tester.pump();
  expect(ws.shownRingCount(tester), 0);
  await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  expect(
    shownFocusRingOrNull(tester, ink),
    isNotNull,
    reason: 'the next key brings the ring back',
  );
}

/// [shownFocusRing] that also tolerates a control with no ring around it.
FocusRing? shownFocusRingOrNull(WidgetTester tester, Finder ink) {
  final around = find.ancestor(of: ink, matching: find.byType(FocusRing));
  return around.evaluate().isEmpty ? null : shownFocusRing(tester, ink);
}

/// With focus on [control] (by Tab, or [viaTab] false: handed over), Enter
/// activates it once, and Space once more ([spaceToo] false for a control
/// that is gone or has handed the focus on after the first; [enter] false
/// presses Space only). [state] is read before and after each press: a
/// counter must go up by one, any other value must change.
Future<void> expectActivatedByKeys(
  WidgetTester tester,
  Finder control, {
  required ActivationState state,
  bool viaTab = true,
  bool spaceToo = true,
  bool enter = true,
}) async {
  final ink = inkOf(control);
  if (viaTab) {
    expect(await ws.tabOnto(tester, ink), isTrue, reason: 'Tab reaches it');
  } else {
    expect(ws.focusInside(tester, ink), isTrue);
    await tester.pump();
  }
  var last = state();
  for (final (name, key) in [
    if (enter) ('Enter', LogicalKeyboardKey.enter),
    if (spaceToo) ('Space', LogicalKeyboardKey.space),
  ]) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    final now = state();
    expect(now, isNot(last), reason: '$name activates it');
    if (last is int) expect(now, last + 1, reason: '$name acts once');
    last = now;
  }
}

/// Presses Tab [steps] times (once round the scene at most) and, after every
/// stop, expects at most one ring on screen: a control that holds focusable
/// parts (a card with a switch, a row with fields) must hand its ring over to
/// them. Returns the number of stops measured.
Future<int> expectAtMostOneRingPerStop(
  WidgetTester tester,
  String where, {
  int steps = 40,
}) async {
  final bad = <String>[];
  var stops = 0;
  Object? first;
  for (var i = 0; i < steps; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final node = FocusManager.instance.primaryFocus;
    if (node == null) continue;
    // Back on the first stop: the walk went round.
    if (i > 0 && identical(node, first)) break;
    first ??= node;
    stops++;
    final rings = ws.shownRingCount(tester);
    if (rings > 1) {
      bad.add('stop $i on ${node.context?.widget.runtimeType}: $rings rings');
    }
  }
  expect(bad, isEmpty, reason: '$where: more than one ring at a stop');
  return stops;
}

/// A mouse click on [control] leaves no ring on it, however the focus moved.
Future<void> expectNoRingAfterClick(WidgetTester tester, Finder control) async {
  await tester.tap(control, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  expect(ws.shownRingCount(tester), 0, reason: 'a mouse click shows no ring');
}
