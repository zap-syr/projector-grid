import 'package:material_ui/material_ui.dart';

import '../custom_tooltip.dart';

/// Whether [text] set in [style] on one line is wider than [maxWidth]: the
/// ambient style first, as a Text gets it (a style of the type scale carries no
/// font family).
bool panelTextIsCut(
  BuildContext context,
  String text,
  TextStyle style,
  double maxWidth,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final cut = painter.width > maxWidth;
  painter.dispose();
  return cut;
}

/// One line that ends in an ellipsis when its column is too narrow and then
/// says the whole of it in a tooltip: a card title or a command name the user
/// typed can be any length.
class PanelCutText extends StatelessWidget {
  const PanelCutText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return CustomTooltip(
          message: text,
          enabled: panelTextIsCut(context, text, style, constraints.maxWidth),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
      },
    );
  }
}
