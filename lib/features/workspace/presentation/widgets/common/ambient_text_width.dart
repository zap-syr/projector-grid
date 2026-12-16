import 'package:material_ui/material_ui.dart';

/// The width [text] takes in [style] as a `Text` draws it: merged into the
/// ambient default style, which carries the app's font family. Measured
/// without that merge, the estimate is of the fallback font and comes out
/// too narrow.
double ambientTextWidth(BuildContext context, String text, TextStyle style) {
  if (text.isEmpty) return 0;
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}
