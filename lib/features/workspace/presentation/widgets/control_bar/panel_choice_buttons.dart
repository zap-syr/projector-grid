import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_button_layout.dart';
import '../../../domain/panel_item_face.dart';
import 'control_bar_parts.dart';

/// What a button's face takes besides its label: 12 px of air on each side, as
/// the board measures the longest label.
const double _faceExtra = 24;

/// How many buttons stand in a row for [labels] (as `panelButtonLabel` reads
/// them) in a row [rowWidth] wide, measured with the real font and text scale
/// of [context]. The panel and the Library's preview both ask this, so they
/// agree on the layout.
///
/// A row narrower than the card's (Edit mode, the Library's narrow preview)
/// does not restack an item that has two in a row on the card: a name may be
/// cut there, and says itself in a tooltip.
int measuredPanelButtonsPerRow(
  BuildContext context,
  List<String> labels,
  double rowWidth,
) {
  final style = DefaultTextStyle.of(context).style
      .merge(AppText.of(context).body.copyWith(fontWeight: FontWeight.w500));
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double widthOf(String label) {
    final p = TextPainter(
      text: TextSpan(text: label, style: style),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  int perRowIn(double width) => panelButtonsPerRow(
    labels,
    (label, perRow) =>
        widthOf(label) + _faceExtra <=
        (width - PanelChoiceButtons.gap * (perRow - 1)) / perRow,
  );

  final perRow = perRowIn(rowWidth);
  if (perRow >= 2 || rowWidth >= ControlBarMetrics.cardContentWidth) {
    return perRow;
  }
  return math.min(2, perRowIn(ControlBarMetrics.cardContentWidth));
}

/// The options of a Choice item shown as buttons: equal-width outlined
/// buttons in rows (`panelButtonsPerRow` picks how many), the last row left
/// aligned at the same width. Each button sends its own option.
class PanelChoiceButtons extends StatelessWidget {
  const PanelChoiceButtons({
    super.key,
    required this.itemId,
    required this.options,
    required this.onSend,
    this.inert = false,
    this.disabled = const {},
    this.markOf = _unmarked,
  });

  /// The mark of an option's button.
  final PanelButtonMark Function(LibraryOption option) markOf;

  static PanelButtonMark _unmarked(LibraryOption _) => PanelButtonMark.none;

  final String itemId;
  final List<LibraryOption> options;
  final ValueChanged<LibraryOption> onSend;

  /// The ids of the options no selected projector takes: their buttons keep
  /// their places and are off.
  final Set<String> disabled;

  /// The pointer passes through the buttons (Edit mode); a cut label still
  /// says itself in a tooltip.
  final bool inert;

  /// Between two buttons, across and down: the On / Off pair's gap.
  static const double gap = 8;

  @override
  Widget build(BuildContext context) {
    final labels = [for (final o in options) panelButtonLabel(o.label)];
    Widget button(int i) {
      final option = options[i];
      final mark = disabled.contains(option.id)
          ? PanelButtonMark.none
          : markOf(option);
      return CommandButton(
        key: ValueKey('panel-option-$itemId-${option.id}'),
        label: labels[i],
        tooltipWhenCut: true,
        // The words of the other marks are in the label row above.
        tooltip: mark == PanelButtonMark.current ? mark.words : null,
        mark: mark,
        inert: inert,
        onPressed: disabled.contains(option.id) ? null : () => onSend(option),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = measuredPanelButtonsPerRow(
          context,
          labels,
          constraints.maxWidth,
        );
        final rows = <List<int>>[
          for (var i = 0; i < options.length; i += perRow)
            [for (var j = i; j < i + perRow && j < options.length; j++) j],
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            for (final row in rows)
              Row(
                spacing: gap,
                children: [
                  for (var c = 0; c < perRow; c++)
                    Expanded(
                      child: c < row.length
                          ? button(row[c])
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
