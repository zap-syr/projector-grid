import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import 'control_bar_parts.dart';

/// The scrolling body of one tab: its cards [ControlBarMetrics.cardGap]
/// apart, scrollbar and fade when the window is too short for them.
///
/// A control that takes keyboard focus is scrolled clear of the fades with
/// its ring unclipped. The body states no Tab order: each tab makes its cards
/// traversal groups, inside the bar's own group, which keeps the bar a unit
/// among the screen's groups.
class ControlBarScroll extends StatefulWidget {
  const ControlBarScroll({super.key, required this.children, this.controller});

  /// The body around [context], null outside one.
  static ControlBarScrollState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ControlBarScrollState>();

  final List<Widget> children;

  /// The caller's own controller, for a tab that moves the scroll offset itself.
  final ScrollController? controller;

  static const padding = EdgeInsets.fromLTRB(
    ControlBarMetrics.gutter,
    10,
    ControlBarMetrics.gutter,
    ControlBarMetrics.gutter,
  );

  @override
  State<ControlBarScroll> createState() => ControlBarScrollState();
}

class ControlBarScrollState extends State<ControlBarScroll> {
  final _cards = GlobalKey();
  double? _held;

  /// Keeps the body from getting shorter until [release]. A body scrolled to
  /// its end pulls back when it shrinks, and a popover hanging from something
  /// in it would move along, away from the pointer.
  void hold() => setState(() => _held = _cards.currentContext?.size?.height);

  /// Safe to call from a dispose too, where nothing can be rebuilt yet.
  void release() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _held != null) setState(() => _held = null);
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return DialogScrollBody(
      padding: ControlBarScroll.padding,
      controller: widget.controller,
      child: FocusClearOfFade(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: _held ?? 0),
          child: Column(
            key: _cards,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: ControlBarMetrics.cardGap,
            children: widget.children,
          ),
        ),
      ),
    );
  }
}
