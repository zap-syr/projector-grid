import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../providers/command_panel_provider.dart';
import '../command_library/command_library_dialog.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import 'control_bar_parts.dart';
import '../panel/new_card_dialog.dart';
import 'control_bar_scroll.dart';
import 'panel_card_view.dart';
import 'panel_dashed_button.dart';
import 'panel_drag.dart';
import 'panel_edit_scope.dart';
import 'panel_scroll_anchor.dart';

/// The Panel tab: the page switcher when there are two pages or more, then
/// the cards of the shown page, or the empty state.
class PanelTab extends ConsumerStatefulWidget {
  const PanelTab({super.key});

  @override
  ConsumerState<PanelTab> createState() => _PanelTabState();
}

class _PanelTabState extends ConsumerState<PanelTab> {
  final _scroll = ScrollController();
  final _body = GlobalKey();
  late final _anchor = PanelScrollAnchor(controller: _scroll, body: _body);
  bool? _wasEditing;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called with the old layout still in the render tree: the card in view is
    // noted now and put back at its y once the cards have their new heights.
    final editing = PanelEditScope.of(context);
    if (_wasEditing != null && _wasEditing != editing) {
      _anchor.hold();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _anchor.restore();
      });
    }
    _wasEditing = editing;
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    final page = panel.currentPage;
    final editing = PanelEditScope.of(context);
    final notifier = ref.read(commandPanelProvider.notifier);

    Future<void> newCard() async {
      final made = await showNewCardDialog(context, pageName: page.name);
      if (made == null) return;
      notifier.edit((p) => addCard(p, page.id, made.title, icon: made.icon));
    }

    // The bar walks its focus in build order, and a dropdown or a button group
    // (built under a LayoutBuilder) attaches its stops after everything else:
    // the page switcher would come last. So the tab states the order: the page
    // row, then the cards. A group of its own for the row and for each card
    // keeps the order the eye reads: the row, then card by card, the controls
    // of a card in reading order.
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(secondary: WidgetOrderTraversalPolicy()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (panel.pages.length > 1)
            FocusTraversalOrder(
              order: const NumericFocusOrder(0),
              child: FocusTraversalGroup(child: _PageSwitcher(panel: panel)),
            ),
          Expanded(
            child: FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: page.cards.isEmpty
                  ? _EmptyPanel(
                      title: panel.pages.every((p) => p.cards.isEmpty)
                          ? 'Your panel is empty'
                          : 'This page is empty',
                      onNewCard: newCard,
                    )
                  : ControlBarScroll(
                      key: _body,
                      controller: _scroll,
                      children: editing
                          ? [
                              PanelDropZone<PanelCardDrag>(
                                gap: ControlBarMetrics.cardGap,
                                ids: [for (final c in page.cards) c.id],
                                idOf: (d) => d.cardId,
                                onDrop: (d, index) => notifier.edit(
                                  (p) => moveCard(p, d.cardId, page.id, index),
                                ),
                                builder: (context, keyFor, _) => Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: ControlBarMetrics.cardGap,
                                  children: [
                                    for (final card in page.cards)
                                      KeyedSubtree(
                                        key: keyFor(card.id),
                                        child: FocusTraversalGroup(
                                          child: PanelCardView(card: card),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              PanelDashedButton(
                                key: const ValueKey('panel-new-card'),
                                label: 'New card',
                                icon: Icons.add_box_outlined,
                                height: 40,
                                onPressed: newCard,
                              ),
                            ]
                          : [
                              for (final card in page.cards)
                                FocusTraversalGroup(
                                  child: PanelCardView(card: card),
                                ),
                            ],
                    ),
            ),
          ),
        ],
      ),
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

/// A new panel, or a page with no card: what to do next. The command library
/// waits for its own change; New card makes a card at once.
class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title, required this.onNewCard});

  final String title;
  final VoidCallback onNewCard;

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
            SizedBox(
              width: buttonWidth,
              child: CommandButton(
                key: const ValueKey('panel-empty-open-library'),
                label: 'Open command library',
                icon: Icons.dashboard_customize_outlined,
                tonal: true,
                height: buttonHeight,
                onPressed: () => showCommandLibrary(context),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: buttonWidth,
              child: CommandButton(
                key: const ValueKey('panel-new-card'),
                label: 'New card',
                icon: Icons.add_box_outlined,
                height: buttonHeight,
                onPressed: onNewCard,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
