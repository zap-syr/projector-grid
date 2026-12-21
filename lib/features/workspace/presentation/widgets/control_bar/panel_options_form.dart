import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_button_layout.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../../domain/panel_send.dart';
import '../../providers/command_panel_provider.dart';
import '../common/app_checkbox.dart';
import '../common/segmented_tabs.dart';
import 'control_bar_parts.dart';
import 'panel_choice_buttons.dart';

/// The Options of a Choice item, in a popover: how it shows (a dropdown or
/// buttons) and which options get a button. Every change is saved at once.
///
/// Buttons are offered only while the ticked options make a short block at
/// the card's width; otherwise that segment is off and a line under the form
/// says why. The line's two rows are always reserved, so ticking an option
/// never moves the form.
class PanelOptionsForm extends ConsumerWidget {
  const PanelOptionsForm({super.key, required this.itemId});

  final String itemId;

  /// The popover's form width.
  static const double width = 260;

  /// The reserved height of the hint line (two lines of the caption role).
  static const double hintHeight = 34;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = ref.watch(commandPanelProvider);
    final item = findPanelItem(panel, itemId);
    final kind = item?.libraryEntry?.kind;
    if (item == null || kind is! ChoiceKind) return const SizedBox.shrink();
    final t = AppText.of(context);
    final ticked = buttonOptionsOf(item, kind);
    final tickedIds = {for (final o in ticked) o.id};
    final perRow = measuredPanelButtonsPerRow(context, [
      for (final o in ticked) panelButtonLabel(o.label),
    ], ControlBarMetrics.cardContentWidth);
    final hint = panelButtonsHint(ticked.length, perRow);
    final offered = hint == PanelButtonsHint.none;
    final shown = effectivePanelShow(item, kind);
    final notifier = ref.read(commandPanelProvider.notifier);

    void tick(String optionId, bool on) {
      final subset = tickButtonOption(item, kind, optionId, on);
      final chosen = [
        for (final o in kind.options)
          if (subset == null || subset.contains(o.id)) o,
      ];
      final fits = panelButtonsOffered(
        chosen.length,
        measuredPanelButtonsPerRow(context, [
          for (final o in chosen) panelButtonLabel(o.label),
        ], ControlBarMetrics.cardContentWidth),
      );
      notifier.edit((p) {
        var next = setItemOptions(p, itemId, subset);
        // Buttons that no longer fit go back to the dropdown by themselves.
        if (item.show == PanelShow.buttons && !fits) {
          next = setItemShow(next, itemId, PanelShow.dropdown);
        }
        return next;
      });
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Show as', style: t.label),
        const SizedBox(height: 6),
        SegmentedTabs<PanelShow>(
          key: ValueKey('panel-options-show-$itemId'),
          dense: true,
          selected: shown,
          onChanged: (show) =>
              notifier.edit((p) => setItemShow(p, itemId, show)),
          tabs: [
            const SegmentedTab(value: PanelShow.dropdown, label: 'Dropdown'),
            SegmentedTab(
              value: PanelShow.buttons,
              label: 'Buttons',
              enabled: offered,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Options with a button', style: t.label),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 216),
          child: SingleChildScrollView(
            // The popover's own scroll view owns the primary controller.
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final o in kind.options)
                  _TickRow(
                    key: ValueKey('panel-options-tick-$itemId-${o.id}'),
                    label: o.label,
                    ticked: tickedIds.contains(o.id),
                    // The last ticked option stays: a card with no button
                    // for a command would hold nothing to press.
                    onChanged: tickedIds.contains(o.id) && tickedIds.length == 1
                        ? null
                        : (on) => tick(o.id, on),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: hintHeight,
          child: Text(
            key: ValueKey('panel-options-hint-$itemId'),
            panelButtonsHintText(hint) ?? '',
            style: t.caption,
          ),
        ),
      ],
    );
  }
}

class _TickRow extends StatelessWidget {
  const _TickRow({
    super.key,
    required this.label,
    required this.ticked,
    required this.onChanged,
  });

  final String label;
  final bool ticked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return InkWell(
      // No ink: the row's hover is the checkbox's own.
      splashFactory: NoSplash.splashFactory,
      onTap: onChanged == null ? null : () => onChanged!(!ticked),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            AppCheckbox(value: ticked, onChanged: onChanged),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
