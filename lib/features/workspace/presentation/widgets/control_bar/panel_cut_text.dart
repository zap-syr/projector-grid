import 'package:material_ui/material_ui.dart';

import '../custom_tooltip.dart';
import 'panel_mark.dart';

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
///
/// Under the find bar's results the found words are tinted ([PanelMarkScope]);
/// a text that is not a name (a command string) turns that off with [marked].
/// A [lead] is a first part in a style of its own (`Page / ` before a card's
/// title); the tooltip says both.
class PanelCutText extends StatelessWidget {
  const PanelCutText(
    this.text, {
    super.key,
    required this.style,
    this.marked = true,
    this.lead,
    this.leadStyle,
    this.placement = TooltipPlacement.top,
  });

  /// Where the tooltip opens (below, for a title under a search field).
  final TooltipPlacement placement;

  final String text;
  final TextStyle style;
  final bool marked;
  final String? lead;
  final TextStyle? leadStyle;

  @override
  Widget build(BuildContext context) {
    final words = marked ? PanelMarkScope.of(context) : const <String>[];
    final whole = '${lead ?? ''}$text';
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final leadText = lead;
        if (leadText != null) {
          // The lead-in is cut first, at [leadShare] of the width at most, so
          // the name that follows it keeps the rest.
          final ownLeadStyle = style.merge(leadStyle);
          final leadMax = width * leadShare;
          final leadWidth = _plainWidth(context, leadText, ownLeadStyle);
          final cut =
              leadWidth > leadMax ||
              panelTextIsCut(
                context,
                text,
                style,
                width - leadWidth.clamp(0, leadMax),
              );
          return CustomTooltip(
            message: whole,
            placement: placement,
            enabled: cut,
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: leadMax),
                  child: Text.rich(
                    TextSpan(
                      children: panelMarkedSpans(
                        context,
                        leadText,
                        words,
                        style: ownLeadStyle,
                      ),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: style,
                      children: panelMarkedSpans(
                        context,
                        text,
                        words,
                        style: style,
                      ),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
        }
        return CustomTooltip(
          message: whole,
          placement: placement,
          enabled: panelTextIsCut(context, whole, style, width),
          child: words.isEmpty
              ? Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                )
              : Text.rich(
                  TextSpan(
                    style: style,
                    children: panelMarkedSpans(
                      context,
                      text,
                      words,
                      style: style,
                    ),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
        );
      },
    );
  }

  /// The most of the width a [lead] takes.
  static const double leadShare = 0.4;

  static double _plainWidth(BuildContext context, String s, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: s,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = painter.width;
    painter.dispose();
    return w;
  }
}
