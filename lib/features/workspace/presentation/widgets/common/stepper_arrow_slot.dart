import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';

/// The step control at the end of a number field: a 1 px vertical divider,
/// then an 18 px column of an up arrow, a 1 px horizontal divider and a down
/// arrow. It takes the height its parent gives it, so the dividers run from
/// the field's top border to its bottom one.
///
/// A press on an arrow calls [onStart] with `1` (up) or `-1` (down), and
/// [onStop] when it ends or is cancelled; the caller steps and repeats while
/// it is held.
class StepperArrowSlot extends StatelessWidget {
  const StepperArrowSlot({
    super.key,
    required this.onStart,
    required this.onStop,
    this.behavior = HitTestBehavior.deferToChild,
    this.bleed = 0,
    this.verticalInset = 0,
    this.dividerColor,
  });

  /// The column's width, the vertical divider not counted.
  static const double width = 18;

  /// The vertical divider and the column.
  static const double totalWidth = width + 1;

  final ValueChanged<int> onStart;
  final VoidCallback onStop;

  /// [HitTestBehavior.opaque] makes the whole half of the column the arrow's
  /// hit area, not only the glyph.
  final HitTestBehavior behavior;

  /// How far the right end of the column runs under a border thicker than 1
  /// px (a focused field's), kept off the horizontal divider so that never
  /// paints over the border.
  final double bleed;

  /// How much shorter the vertical divider is at each end, so it stays off a
  /// border thicker than 1 px while the arrow cells keep their place.
  final double verticalInset;

  /// The dividers' colour; `outlineVariant` by default.
  final Color? dividerColor;

  @override
  Widget build(BuildContext context) {
    final dividerColor =
        this.dividerColor ?? Theme.of(context).colorScheme.outlineVariant;
    final arrowColor = AppText.of(context).secondary;

    Widget arrow(IconData icon, int delta) => Expanded(
      child: GestureDetector(
        behavior: behavior,
        onTapDown: (_) => onStart(delta),
        onTapUp: (_) => onStop(),
        onTapCancel: onStop,
        child: Center(child: Icon(icon, size: 16, color: arrowColor)),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: verticalInset),
          child: Container(width: 1, color: dividerColor),
        ),
        SizedBox(
          width: width,
          child: Column(
            children: [
              arrow(Icons.arrow_drop_up, 1),
              Padding(
                padding: EdgeInsets.only(right: bleed),
                child: Container(height: 1, color: dividerColor),
              ),
              arrow(Icons.arrow_drop_down, -1),
            ],
          ),
        ),
      ],
    );
  }
}
