import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'focus_ring.dart';
import 'scroll_fade.dart';

/// Scrolls a control that takes keyboard focus inside [child] clear of the
/// [ScrollFade]s of the scroll view around this widget, and of the part of
/// its [FocusRing] painted outside the control.
///
/// Flutter's own scroll on focus stops when the control's box touches the
/// viewport edge: the fade then covers it and the viewport clips the ring.
/// This keeps [margin] free at the top and bottom edge, and does nothing
/// when the control is already clear of both. Only keyboard focus scrolls: a
/// click on a control the user can see must not move the list.
class FocusClearOfFade extends StatefulWidget {
  const FocusClearOfFade({
    super.key,
    required this.child,
    this.ringOutside = 7,
    this.snapToTop = 0,
  });

  final Widget child;

  /// When a control reached going up would leave no more than this many px
  /// of the content above the viewport (a page heading and its padding),
  /// scroll to the very top instead, so the heading is not left half cut by
  /// the fade. 0 never snaps.
  final double snapToTop;

  /// How far a focused control's ring is painted past its box.
  final double ringOutside;

  /// What is kept free between the viewport edge and the focused control: the
  /// fade, the ring and a few px of air.
  double get margin => ScrollFade.defaultExtent + ringOutside + 4;

  @override
  State<FocusClearOfFade> createState() => _FocusClearOfFadeState();

  /// The node [restoreFocusInPlace] is handing the focus to.
  static FocusNode? _restoring;
}

/// Puts the focus back on [node] after a popup that took it away (a menu or a
/// popover closing): the control was in view when the popup opened, so the
/// scroll view around it must not move to clear it of the fades.
void restoreFocusInPlace(FocusNode node) {
  FocusClearOfFade._restoring = node;
  node.requestFocus();
  // The focus change is told to the listeners in a microtask scheduled by the
  // request: this one runs after it.
  scheduleMicrotask(() => FocusClearOfFade._restoring = null);
}

class _FocusClearOfFadeState extends State<FocusClearOfFade> {
  final _scope = FocusNode(
    debugLabel: 'focus clear of fade',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChange);
    // Keeps `FocusRing.keyboardDriven` current wherever this is used, also
    // where no ring is mounted: without it a click that puts focus on a
    // control reads as keyboard focus and scrolls the page.
    FocusRing.listen(_onPointerOrKey);
  }

  @override
  void dispose() {
    FocusRing.unlisten(_onPointerOrKey);
    FocusManager.instance.removeListener(_onFocusChange);
    _scope.dispose();
    super.dispose();
  }

  // Only there to keep the signal registered; nothing to redraw.
  void _onPointerOrKey() {}

  void _onFocusChange() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node.context == null) return;
    if (identical(node, FocusClearOfFade._restoring)) return;
    if (!FocusRing.keyboardDriven || !node.ancestors.contains(_scope)) return;
    // After the traversal's own scroll and this frame's layout.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final context = node.context;
      if (!mounted || context == null || !node.hasPrimaryFocus) return;
      scrollClearOfFade(
        context,
        margin: widget.margin,
        below: FocusClearBelow.of(context),
        above: FocusClearAbove.of(context),
        snapToTop: widget.snapToTop,
      );
    });
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _scope,
    canRequestFocus: false,
    skipTraversal: true,
    child: widget.child,
  );
}

/// Marks [extent] px under the controls inside [child] that must be clear of
/// the bottom fade together with a focused control (the scale row under a
/// slider). Only [FocusClearOfFade]'s bottom edge reads it.
class FocusClearBelow extends InheritedWidget {
  const FocusClearBelow({
    super.key,
    required this.extent,
    required super.child,
  });

  final double extent;

  /// The extent that applies to [context]; 0 outside a [FocusClearBelow].
  static double of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FocusClearBelow>()?.extent ?? 0;

  @override
  bool updateShouldNotify(FocusClearBelow oldWidget) =>
      extent != oldWidget.extent;
}

/// Marks [extent] px over the controls inside [child] that must be clear of
/// the top fade together with a focused control (the column titles over the
/// first row of a table). Only [FocusClearOfFade]'s top edge reads it.
class FocusClearAbove extends InheritedWidget {
  const FocusClearAbove({
    super.key,
    required this.extent,
    required super.child,
  });

  final double extent;

  /// The extent that applies to [context]; 0 outside a [FocusClearAbove].
  static double of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FocusClearAbove>()?.extent ?? 0;

  @override
  bool updateShouldNotify(FocusClearAbove oldWidget) =>
      extent != oldWidget.extent;
}

/// The box [scrollClearOfFade] keeps clear for the focused [context]: the
/// field's outer box (its border included) for a text field, whose focus
/// sits on the editable text a few px inside it, otherwise [context]'s own.
RenderObject? _measuredBox(BuildContext context, BuildContext? scrollContext) {
  BuildContext? decorator;
  context.visitAncestorElements((e) {
    if (e == scrollContext) return false;
    if (e.widget is InputDecorator) {
      decorator = e;
      return false;
    }
    return true;
  });
  return (decorator ?? context).findRenderObject();
}

/// Scrolls the vertical scroll view around [context] so the widget keeps
/// [margin] px free at both viewport edges, [above] more px of related
/// content at the top one and [below] at the bottom one. When that would
/// leave no more than [snapToTop] px above the viewport, it goes to the very
/// top. Does nothing when
/// it already does, or when the target is out of the scroll range's reach.
/// [within] is another scroll view further out, for a widget in a list that
/// stands in one itself.
void scrollClearOfFade(
  BuildContext context, {
  required double margin,
  double below = 0,
  double above = 0,
  double snapToTop = 0,
  ScrollableState? within,
}) {
  final scrollable = within ?? Scrollable.maybeOf(context);
  final object = _measuredBox(context, scrollable?.context);
  if (scrollable == null ||
      object == null ||
      scrollable.axisDirection != AxisDirection.down) {
    return;
  }
  final viewport = scrollable.context.findRenderObject();
  if (object is! RenderBox || viewport is! RenderBox) return;
  final position = scrollable.position;
  final top = object.localToGlobal(Offset.zero, ancestor: viewport).dy;
  final bottom = top + object.size.height + below;
  var target = position.pixels;
  if (top - above < margin) {
    target += top - above - margin;
    // Going up and only a heading is left above: show it whole.
    if (target <= snapToTop) target = position.minScrollExtent;
  } else if (bottom > viewport.size.height - margin) {
    target += bottom - (viewport.size.height - margin);
  }
  target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
  if ((target - position.pixels).abs() < 0.5) return;
  position.jumpTo(target);
}
