import 'dart:math' as math;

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
import '../common/app_scrollbar.dart';
import '../common/scroll_fade.dart';
import '../common/segmented_tabs.dart';
import 'control_bar_parts.dart';
import 'panel_choice_buttons.dart';

/// The Options of a Choice item, in a popover: how it shows (a dropdown or
/// buttons) and which options get a button. Every change is saved at once.
///
/// Buttons are offered only while the ticked options make a short block at
/// the card's width; otherwise that segment is off and a line under the form
/// says why. While the item is shown as Buttons, a tick that would break that
/// is off instead, with the same line. The line is always reserved (one caption
/// line), so ticking an option never moves the form.
class PanelOptionsForm extends ConsumerWidget {
  const PanelOptionsForm({super.key, required this.itemId});

  final String itemId;

  /// The popover's form width.
  static const double width = 260;

  /// The reserved height of the hint line (one line of the caption role).
  static const double hintHeight = 16;

  /// A tick row's height, and how tall the list of them gets before it
  /// scrolls.
  static const double rowHeight = 32;
  static const double listMaxHeight = 216;

  /// The form's height for [optionCount] options: the strip, the list and the
  /// reserved hint, for the popover's window margin.
  static double heightFor(int optionCount) =>
      20 +
      6 +
      32 +
      12 +
      20 +
      4 +
      math.min(listMaxHeight, optionCount * rowHeight) +
      8 +
      hintHeight;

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
    final tickedHint = panelButtonsHint(ticked.length, perRow);
    final offered = tickedHint == PanelButtonsHint.none;
    final shown = effectivePanelShow(item, kind);
    final notifier = ref.read(commandPanelProvider.notifier);

    // What ticking [o] would do to Buttons: a tick that breaks the rule is off
    // while the item is shown as Buttons (the item is never switched to a
    // Dropdown by a tick; that stays the user's own choice).
    final wouldBreak = <String, PanelButtonsHint>{
      if (shown == PanelShow.buttons)
        for (final o in kind.options)
          if (!tickedIds.contains(o.id))
            o.id: panelButtonsHint(
              tickedIds.length + 1,
              measuredPanelButtonsPerRow(context, [
                for (final x in kind.options)
                  if (tickedIds.contains(x.id) || x.id == o.id)
                    panelButtonLabel(x.label),
              ], ControlBarMetrics.cardContentWidth),
            ),
    };
    final hint = panelOptionsHint(
      buttonsShown: shown == PanelShow.buttons,
      ticked: tickedHint,
      wouldBreak: wouldBreak.values,
    );

    void tick(String optionId, bool on) {
      final subset = tickButtonOption(item, kind, optionId, on);
      notifier.edit((p) => setItemOptions(p, itemId, subset));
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
        _TickList(
          children: [
            for (final o in kind.options)
              _TickRow(
                key: ValueKey('panel-options-tick-$itemId-${o.id}'),
                label: o.label,
                ticked: tickedIds.contains(o.id),
                // The last ticked option stays: a card with no button
                // for a command would hold nothing to press.
                onChanged:
                    (tickedIds.contains(o.id) && tickedIds.length == 1) ||
                        (wouldBreak[o.id] ?? PanelButtonsHint.none) !=
                            PanelButtonsHint.none
                    ? null
                    : (on) => tick(o.id, on),
              ),
          ],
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

/// The ticks in a list of at most [PanelOptionsForm.listMaxHeight]; past it
/// the list scrolls under a visible thumb, so a cut-off row says there is more.
class _TickList extends StatefulWidget {
  const _TickList({required this.children});

  final List<Widget> children;

  @override
  State<_TickList> createState() => _TickListState();
}

class _TickListState extends State<_TickList> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overflows =
        widget.children.length * PanelOptionsForm.rowHeight >
        PanelOptionsForm.listMaxHeight;
    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxHeight: PanelOptionsForm.listMaxHeight,
      ),
      child: AppScrollbar(
        controller: _controller,
        thumbVisibility: overflows,
        child: ScrollFade(
          child: SingleChildScrollView(
            controller: _controller,
            // The thumb has its own lane, clear of the labels.
            padding: EdgeInsets.only(right: overflows ? 12 : 0),
            // A Material of its own inside the scrolled content: the rows'
            // hover is painted on the nearest one, and the popover's would
            // draw the highlight of a row scrolled out of view over the
            // labels above the list.
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
        ),
      ),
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
    final enabled = onChanged != null;
    return InkWell(
      // No ink: the row's hover is the checkbox's own.
      splashFactory: NoSplash.splashFactory,
      // The checkbox is the row's keyboard stop.
      canRequestFocus: false,
      onTap: enabled ? () => onChanged!(!ticked) : null,
      child: SizedBox(
        height: PanelOptionsForm.rowHeight,
        child: Row(
          children: [
            // A tick that cannot be used wears the disabled colours, box and
            // label alike, and takes no focus or click.
            Theme(
              data: Theme.of(context).copyWith(
                checkboxTheme: CheckboxThemeData(
                  side: WidgetStateBorderSide.resolveWith(
                    (states) => states.contains(WidgetState.disabled)
                        ? BorderSide(color: t.disabled, width: 2)
                        : null,
                  ),
                  fillColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.disabled)
                        ? (states.contains(WidgetState.selected)
                              ? t.disabled
                              : Colors.transparent)
                        : null,
                  ),
                ),
              ),
              child: AppCheckbox(value: ticked, onChanged: onChanged),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: enabled ? t.body : t.body.copyWith(color: t.disabled),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
