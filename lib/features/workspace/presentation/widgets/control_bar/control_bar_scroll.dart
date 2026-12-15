import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import 'control_bar_parts.dart';

/// The scrolling body of one tab: its cards [ControlBarMetrics.cardGap]
/// apart, scrollbar and fade when the window is too short for them.
///
/// Each card is its own traversal group, so Tab walks one card's controls
/// and then the next card's, whatever the scroll offset has done to their
/// positions. A control that takes keyboard focus is scrolled clear of the
/// fades with its ring unclipped.
class ControlBarScroll extends StatelessWidget {
  const ControlBarScroll({super.key, required this.children});

  final List<Widget> children;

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
      child: FocusClearOfFade(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ControlBarMetrics.cardGap,
          children: [
            for (final card in children) FocusTraversalGroup(child: card),
          ],
        ),
      ),
    );
  }
}
