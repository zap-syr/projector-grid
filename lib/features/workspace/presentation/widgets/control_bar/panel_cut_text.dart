import 'package:material_ui/material_ui.dart';

import '../custom_tooltip.dart';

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
        // The ambient style first, as the Text below gets it: a style of the
        // type scale carries no font family.
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final cut = painter.width > constraints.maxWidth;
        painter.dispose();
        return CustomTooltip(
          message: text,
          enabled: cut,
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
