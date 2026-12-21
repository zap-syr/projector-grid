import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../providers/command_panel_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import 'control_bar_parts.dart';
import 'control_bar_scroll.dart';
import 'panel_card_view.dart';

/// The Panel tab: the page switcher when there are two pages or more, then
/// the cards of the shown page, or the empty state.
class PanelTab extends ConsumerWidget {
  const PanelTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = ref.watch(commandPanelProvider);
    final page = panel.currentPage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The bar walks its focus in build order, and a dropdown or a
        // button group (built under a LayoutBuilder) attaches its stops after
        // everything else. A group of its own for the page row and for each
        // card keeps the order the eye reads: the row, then card by card, the
        // controls of a card in reading order.
        if (panel.pages.length > 1)
          FocusTraversalGroup(child: _PageSwitcher(panel: panel)),
        Expanded(
          child: page.cards.isEmpty
              ? _EmptyPanel(
                  title: panel.pages.every((p) => p.cards.isEmpty)
                      ? 'Your panel is empty'
                      : 'This page is empty',
                )
              : ControlBarScroll(
                  children: [
                    for (final card in page.cards)
                      FocusTraversalGroup(child: PanelCardView(card: card)),
                  ],
                ),
        ),
      ],
    );
  }
}

/// `Page: Show`: a dropdown of the pages under the tab row, one fixed-height
/// row whatever the number or the names of the pages. Picking one shows it
/// and sends nothing.
class _PageSwitcher extends ConsumerWidget {
  const _PageSwitcher({required this.panel});

  final CommandPanel panel;

  /// 8 px of air above the 36 px dropdown.
  static const double height = 44;

  static const String _prefix = 'Page: ';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ControlBarMetrics.gutter,
          8,
          ControlBarMetrics.gutter,
          0,
        ),
        child: AppDropdown<String>(
          key: const ValueKey('panel-page-switcher'),
          items: [
            for (final p in panel.pages)
              AppDropdownItem(
                value: p.id,
                label: '$_prefix${p.name}',
                menuTitle: p.name,
                fieldPrefix: _prefix,
              ),
          ],
          value: panel.currentPage.id,
          height: ControlBarMetrics.commandButtonHeight,
          radius: commandButtonRadius,
          valueInset: pillDropdownValueInset,
          onChanged: (id) => ref
              .read(commandPanelProvider.notifier)
              .edit((p) => showPage(p, id)),
        ),
      ),
    );
  }
}

/// A new panel, or a page with no card: what to do next. Both buttons wait
/// for the command library and for cards (their own changes).
class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title});

  final String title;

  static const double buttonWidth = 236;
  static const double buttonHeight = 40;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Padding(
      key: const ValueKey('panel-empty'),
      padding: const EdgeInsets.fromLTRB(24, 64, 24, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DialogIconTile(Icons.view_agenda_outlined, size: 48),
            const SizedBox(height: 14),
            Text(title, style: t.cardTitle),
            const SizedBox(height: 6),
            Text(
              'Add the commands you use most from the command library, or make '
              'a card and fill it.',
              textAlign: TextAlign.center,
              style: t.description.copyWith(height: 18 / 12.5),
            ),
            const SizedBox(height: 20),
            const SizedBox(
              width: buttonWidth,
              child: CommandButton(
                key: ValueKey('panel-open-library'),
                label: 'Open command library',
                icon: Icons.dashboard_customize_outlined,
                tonal: true,
                height: buttonHeight,
                onPressed: null,
              ),
            ),
            const SizedBox(height: 10),
            const SizedBox(
              width: buttonWidth,
              child: CommandButton(
                key: ValueKey('panel-new-card'),
                label: 'New card',
                icon: Icons.add_box_outlined,
                height: buttonHeight,
                onPressed: null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
