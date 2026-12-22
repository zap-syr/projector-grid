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
class ControlBarScroll extends StatelessWidget {
  const ControlBarScroll({super.key, required this.children, this.controller});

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
  Widget build(BuildContext context) {
    return DialogScrollBody(
      padding: padding,
      controller: controller,
      child: FocusClearOfFade(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ControlBarMetrics.cardGap,
          children: children,
        ),
      ),
    );
  }
}
