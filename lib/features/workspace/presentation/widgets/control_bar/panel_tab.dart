import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_search.dart';
import '../../../domain/panel_support.dart';
import '../../providers/command_panel_provider.dart';
import '../command_library/command_library_dialog.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import 'control_bar_parts.dart';
import '../panel/new_card_dialog.dart';
import 'control_bar_scroll.dart';
import 'panel_card_view.dart';
import 'panel_dashed_button.dart';
import 'panel_drag.dart';
import 'panel_cut_text.dart';
import 'panel_edit_scope.dart';
import 'panel_find_bar.dart';
import 'panel_mark.dart';
import 'panel_reader_part.dart';
import 'panel_scroll_anchor.dart';

/// The Panel tab: the page switcher when there are two pages or more, then
/// the cards of the shown page, or the empty state.
///
/// While [searching] the find bar sits above everything, pinned, and a query
/// replaces the page with the matches of every page. The page itself stays
/// built underneath, so closing the bar puts back the page, its folded cards
/// and its scroll offset as they were; the search changes no stored state.
class PanelTab extends ConsumerStatefulWidget {
  const PanelTab({
    super.key,
    this.searching = false,
    this.searchRequest = 0,
    this.onCloseSearch,
  });

  /// Whether the find bar is open.
  final bool searching;

  /// Counts the asks to open the bar; a new one while it is open puts the
  /// focus back in the field and selects the query.
  final int searchRequest;

  /// Asks the control bar to close the bar.
  final VoidCallback? onCloseSearch;

  /// The height of the page row, which stands over the cards in Edit mode.
  static const double pageRowHeight = _PageSwitcher.height;

  @override
  ConsumerState<PanelTab> createState() => _PanelTabState();
}

class _PanelTabState extends ConsumerState<PanelTab> {
  final _scroll = ScrollController();
  final _resultsScroll = ScrollController();
  final _body = GlobalKey();
  late final _anchor = PanelScrollAnchor(controller: _scroll, body: _body);
  bool? _wasEditing;
  final _query = TextEditingController();
  final _field = FocusNode(debugLabel: 'panel find field');

  @override
  void dispose() {
    _scroll.dispose();
    _resultsScroll.dispose();
    _query.dispose();
    _field.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PanelTab old) {
    super.didUpdateWidget(old);
    if (widget.searching && !old.searching) {
      _query.clear();
      _focusField();
    } else if (widget.searching && widget.searchRequest != old.searchRequest) {
      _focusField(selectAll: true);
    }
  }

  /// The slide-out is over: only now does the field lose its text, so it never
  /// shows its placeholder while it leaves.
  void _onSlotClosed() {
    if (!widget.searching) _query.clear();
  }

  /// Puts the focus in the field once the frame that built it, and the menu
  /// that asked for it giving the focus back to its button, are through.
  void _focusField({bool selectAll = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.searching) return;
        _field.requestFocus();
        if (selectAll) {
          _query.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _query.text.length,
          );
        }
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onQueryChanged(String _) {
    // A new query starts at the top of its results.
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    setState(() {});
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

    // A query shows the matches of every page instead of the page; the bar
    // just opened, or holding only spaces, filters nothing.
    final words = widget.searching
        ? panelSearchWords(_query.text)
        : const <String>[];
    final showResults = words.isNotEmpty && !editing;
    final results = showResults
        ? searchPanel(panel, _query.text)
        : const <PanelSearchResult>[];

    final pageBody = page.cards.isEmpty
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
                        crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      FocusTraversalGroup(child: PanelCardView(card: card)),
                  ],
          );

    // The bar walks its focus in build order, and a dropdown or a button group
    // (built under a LayoutBuilder) attaches its stops after everything else:
    // the page switcher would come last. So the tab states the order: the find
    // bar, the page row, then the cards. A group of its own for each of them
    // keeps the order the eye reads: card by card, the controls of a card in
    // reading order.
    final body = FocusTraversalGroup(
      policy: OrderedTraversalPolicy(secondary: WidgetOrderTraversalPolicy()),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FocusTraversalOrder(
            order: const NumericFocusOrder(0),
            child: PanelFindSlot(
              open: widget.searching,
              onClosed: _onSlotClosed,
              child: PanelFindBar(
                controller: _query,
                focusNode: _field,
                count: showResults
                    ? panelSearchCountLabel(panelSearchCount(results))
                    : null,
                onChanged: _onQueryChanged,
                onClose: () => widget.onCloseSearch?.call(),
              ),
            ),
          ),
          if (panel.pages.length > 1 && !showResults)
            FocusTraversalOrder(
              order: const NumericFocusOrder(1),
              child: FocusTraversalGroup(child: _PageSwitcher(panel: panel)),
            ),
          Expanded(
            child: FocusTraversalOrder(
              order: const NumericFocusOrder(2),
              // The page stays built under its results (hidden, out of the
              // focus order), so its scroll offset and its folds are there
              // when the bar closes.
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Visibility(
                    visible: !showResults,
                    maintainState: true,
                    child: pageBody,
                  ),
                  if (showResults)
                    PanelMarkScope(
                      words: words,
                      child: results.isEmpty
                          ? _NoResults(
                              query: _query.text.trim(),
                              onOpenLibrary: () => showCommandLibrary(
                                context,
                                initialQuery: _query.text.trim(),
                              ),
                            )
                          : ControlBarScroll(
                              controller: _resultsScroll,
                              children: [
                                for (final r in results)
                                  FocusTraversalGroup(
                                    child: PanelCardView.found(
                                      key: ValueKey(
                                        'panel-result-${r.card.id}',
                                      ),
                                      result: r,
                                    ),
                                  ),
                              ],
                            ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return PanelReaderPart(
      itemsOf: editing
          ? null
          : showResults
          ? (panel) => [
              for (final r in searchPanel(panel, _query.text)) ...r.items,
            ]
          : (panel) => openItemsOf(panel.currentPage),
      child: body,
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

/// A query that finds nothing: the app's empty state, with what was searched
/// and where, and the way on to the command library with the same query.
class _NoResults extends StatelessWidget {
  const _NoResults({required this.query, required this.onOpenLibrary});

  final String query;
  final VoidCallback onOpenLibrary;

  static const double buttonWidth = 272;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Padding(
      key: const ValueKey('panel-no-results'),
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 0),
      child: Align(
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DialogIconTile(Icons.search_off, size: 48),
            const SizedBox(height: 14),
            // A long query is cut, the whole of it in the tooltip.
            PanelCutText(
              'No commands match "$query"',
              marked: false,
              style: t.cardTitle,
            ),
            const SizedBox(height: 6),
            Text(
              'The search looks at command, card and page names on every page '
              'of the panel.',
              textAlign: TextAlign.center,
              style: t.description.copyWith(height: 18 / 12.5),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: buttonWidth,
              child: CommandButton(
                key: const ValueKey('panel-find-library'),
                label: 'Search the command library',
                icon: Icons.dashboard_customize_outlined,
                tonal: true,
                height: 40,
                onPressed: onOpenLibrary,
              ),
            ),
          ],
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
    // Scrolls when the window is too short for it, as the cards do.
    return DialogScrollBody(
      key: const ValueKey('panel-empty'),
      padding: const EdgeInsets.fromLTRB(24, 64, 24, ControlBarMetrics.gutter),
      child: FocusClearOfFade(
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
