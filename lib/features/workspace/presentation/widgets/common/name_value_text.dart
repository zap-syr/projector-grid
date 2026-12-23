import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../custom_tooltip.dart';
import 'ambient_text_width.dart';

/// One line of a name and what follows it (`Picture mode` and `: Cinema`).
/// Too narrow for both, the name ends in an ellipsis and [tail] stays whole;
/// only a tail with no room of its own is cut too. A cut line says the whole
/// of it in a tooltip.
class NameValueText extends StatelessWidget {
  const NameValueText({
    super.key,
    required this.name,
    this.tail = '',
    required this.style,
    this.textKey,
    this.textBuilder,
    this.tooltip = true,
  });

  final String name;

  /// Shown right after [name], its separator included. Empty for a name
  /// alone, which is then cut at its end.
  final String tail;
  final TextStyle style;

  /// On the line itself, whole or cut.
  final Key? textKey;

  /// Draws a part of the line in place of a plain [Text] (a searched log
  /// marks what was found). One line that ends in an ellipsis.
  final Widget Function(String text)? textBuilder;
  final bool tooltip;

  /// What a cut name keeps next to a long tail.
  static const double _minName = 40;

  /// The narrowest line that keeps [tail] whole after [name], cut or not.
  static double widthForTail(
    BuildContext context,
    String name,
    String tail,
    TextStyle style,
  ) => math
      .min(
        ambientTextWidth(context, '$name$tail', style),
        _minName + ambientTextWidth(context, tail, style),
      )
      .ceilToDouble();

  @override
  Widget build(BuildContext context) {
    final whole = '$name$tail';
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cut = ambientTextWidth(context, whole, style) > width;
        final Widget line;
        if (!cut || tail.isEmpty) {
          line = KeyedSubtree(
            key: textBuilder == null ? null : textKey,
            child:
                textBuilder?.call(whole) ??
                Text(
                  whole,
                  key: textKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
          );
        } else {
          Widget part(String text) =>
              textBuilder?.call(text) ??
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              );
          line = Semantics(
            key: textKey,
            label: whole,
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(child: part(name)),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (width - _minName).clamp(0, double.infinity),
                  ),
                  child: part(tail),
                ),
              ],
            ),
          );
        }
        return CustomTooltip(
          message: whole,
          maxWidth: 420,
          enabled: tooltip && cut,
          child: line,
        );
      },
    );
  }
}
