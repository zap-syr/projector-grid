import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/panel_item_face.dart';
import '../common/ambient_text_width.dart';
import '../custom_tooltip.dart';
import 'panel_cut_text.dart';

/// The label row of a panel item: its name, and at the right end how what the
/// control shows stands with the selected projector ([face]; null, or one
/// without words, leaves the name alone). The row is as high as the name in
/// every case.
///
/// With too little room the words are cut first, down to [minWordsWidth]; what
/// is cut says the whole of it in a tooltip. The words are drawn only: a
/// screen reader hears them at the control ([panelControlLabel]).
class PanelLabelRow extends StatelessWidget {
  const PanelLabelRow(
    this.name, {
    super.key,
    required this.style,
    required this.face,
  });

  final String name;
  final TextStyle style;
  final PanelItemFace? face;

  static const double filledDotSize = 7;

  /// The same hole as the filled dot, with the ring around it.
  static const double openDotSize = filledDotSize + 2 * _ring;
  static const double _ring = 1.5;
  static const double dotGap = 6;

  /// Between the name and the words.
  static const double gap = 8;

  /// What the words keep beside a name that needs the whole row.
  static const double minWordsWidth = 72;

  @override
  Widget build(BuildContext context) {
    final face = this.face;
    final words = face?.words ?? '';
    final Widget label = PanelCutText(name, style: style);
    if (face == null || words.isEmpty) return label;

    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final dot = face.state.dot;
    final wordsStyle = dot == PanelFaceDot.open
        ? t.caption.copyWith(color: cs.primary, fontWeight: FontWeight.w600)
        : t.caption.copyWith(color: t.secondary);
    final dotSize = dot == PanelFaceDot.open ? openDotSize : filledDotSize;
    final dotSpace = dot == PanelFaceDot.none ? 0.0 : dotSize + dotGap;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final whole =
            ambientTextWidth(context, words, wordsStyle).ceilToDouble() +
            dotSpace;
        final room = width - gap - ambientTextWidth(context, name, style);
        final wordsWidth = math.min(
          whole,
          math.max(room.floorToDouble(), minWordsWidth),
        );
        return Row(
          children: [
            Expanded(child: label),
            const SizedBox(width: gap),
            ExcludeSemantics(
              child: SizedBox(
                width: wordsWidth,
                child: CustomTooltip(
                  message: words,
                  enabled: wordsWidth < whole,
                  child: Row(
                    children: [
                      if (dot != PanelFaceDot.none) ...[
                        Container(
                          width: dotSize,
                          height: dotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dot == PanelFaceDot.filled
                                ? cs.primary
                                : null,
                            border: dot == PanelFaceDot.open
                                ? Border.all(color: cs.primary, width: _ring)
                                : null,
                          ),
                        ),
                        const SizedBox(width: dotGap),
                      ],
                      Expanded(
                        child: Text(
                          words,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: wordsStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What a screen reader says at the control of the item [name], before its
/// value; null when there are no words, and it says what it always did.
String? panelControlLabel(String name, PanelItemFace? face) {
  final words = face?.words ?? '';
  return words.isEmpty ? null : '$name, ${panelSpokenWords(words)}';
}

/// [words] as they follow a comma: `On, current value`.
String panelSpokenWords(String words) =>
    words[0].toLowerCase() + words.substring(1);
