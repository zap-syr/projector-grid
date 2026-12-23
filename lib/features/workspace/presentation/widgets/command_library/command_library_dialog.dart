import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/library_search.dart';
import '../../../domain/library_support.dart';
import '../../../domain/panel_icons.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../custom_command_dialog.dart';
import '../dialog_title_bar.dart';
import '../panel/new_card_dialog.dart';
import '../panel/panel_icon_data.dart';
import 'library_detail.dart';
import 'library_list.dart';
import 'library_rail.dart';
import 'library_show_as.dart';
import 'library_target_field.dart';

/// Opens the Command Library. [cardId] is the card `Add to panel` adds to
/// until the user picks another; without one it is the first card of the page
/// the panel shows. [initialQuery] is put in the search field when it opens
/// (the find bar's query, when it found nothing on the panel).
Future<void> showCommandLibrary(
  BuildContext context, {
  String? cardId,
  String? initialQuery,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      CommandLibraryDialog(cardId: cardId, initialQuery: initialQuery),
);

/// The model names of the open project's projectors as one string, so a
/// watcher rebuilds when a model changes and not on every telemetry tick.
String _modelsKey(List<String> names) => '${names.length}:${names.join('\n')}';

List<String> _modelsOf(String key) {
  final at = key.indexOf(':');
  return int.parse(key.substring(0, at)) == 0
      ? const []
      : key.substring(at + 1).split('\n');
}

/// The Command Library: search, the category rail, the entry list with its
/// support switch, the detail pane with the preview, and the footer that adds
/// the picked entry to a card of the panel. It stays open after an add.
class CommandLibraryDialog extends ConsumerStatefulWidget {
  const CommandLibraryDialog({super.key, this.cardId, this.initialQuery});

  final String? cardId;

  /// The text the search field starts with.
  final String? initialQuery;

  /// The dialog's size; a smaller window shrinks it.
  static const double width = 980;
  static const double height = 660;

  @override
  ConsumerState<CommandLibraryDialog> createState() =>
      _CommandLibraryDialogState();
}

class _CommandLibraryDialogState extends ConsumerState<CommandLibraryDialog> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late final FocusNode _searchFocus;
  late final FocusNode _listFocus;
  final _targetMenu = MenuController();

  /// The rail's category, null for `All`. Ignored while a search is on.
  LibraryCategory? _category;
  var _onlySupported = true;

  /// The entry the user picked; the best match of the search, or the first
  /// listed one without a search, stands in while it is not in the list
  /// (another category, a search, the switch).
  String? _pickedId;
  var _show = PanelShow.dropdown;
  late LibraryTarget _target;
  LibraryAdded? _added;

  String? _supportKey;
  final _supportCache = <String, LibrarySupport>{};

  /// The rows of the last build, in display order: what the arrow keys walk.
  List<LibraryEntry> _lastShown = const [];

  @override
  void initState() {
    super.initState();
    // The keys are the node's own only while it has the primary focus: a
    // button inside the list (Show all, Clear search) gets its Enter and its
    // arrows, which would otherwise bubble up to here.
    _searchFocus = FocusNode(
      debugLabel: 'library search',
      onKeyEvent: (node, event) =>
          node.hasPrimaryFocus ? _onKey(event) : KeyEventResult.ignored,
    );
    _listFocus = FocusNode(
      debugLabel: 'library list',
      onKeyEvent: (node, event) =>
          node.hasPrimaryFocus ? _onKey(event) : KeyEventResult.ignored,
    )..addListener(_onListFocus);
    _target = defaultLibraryTarget(
      ref.read(commandPanelProvider),
      cardId: widget.cardId,
    );
  }

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    _listFocus
      ..removeListener(_onListFocus)
      ..dispose();
    super.dispose();
  }

  // The picked row wears the keyboard ring while the list has the focus.
  void _onListFocus() {
    if (mounted) setState(() {});
  }

  bool get _searching => _query.text.trim().isNotEmpty;

  /// The rows the current rail, search and switch leave, in display order,
  /// and how many the switch took out.
  ({List<LibraryEntry> shown, int hidden}) _list(
    LibrarySupport Function(LibraryEntry) supportOf,
  ) {
    final matched = searchLibrary(
      kLibraryRows,
      _query.text,
      category: _searching ? null : _category,
    );
    final kept = [
      for (final e in matched)
        if (!_onlySupported || !supportOf(e).hiddenBySwitch) e,
    ];
    return (
      shown: [
        for (final (_, entries) in groupLibraryByCategory(kept)) ...entries,
      ],
      hidden: matched.length - kept.length,
    );
  }

  LibraryEntry? _pickedIn(List<LibraryEntry> shown) {
    for (final e in shown) {
      if (e.id == _pickedId) return e;
    }
    if (shown.isEmpty) return null;
    return shown[bestNameMatch([
      for (final e in shown) [e.name],
    ], _query.text)];
  }

  void _pick(LibraryEntry entry) => setState(() {
    if (entry.id == _pickedId) return;
    _pickedId = entry.id;
    _show = PanelShow.dropdown;
    _added = null;
  });

  KeyEventResult _onKey(KeyEvent event) {
    final key = event.logicalKey;
    if (_targetMenu.isOpen) {
      // The `Add to` menu (opened with the mouse, so the focus stayed here)
      // owns the keys: Escape closes it, not the Library, and the arrows
      // and Enter do not move or add behind it.
      if (key == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) _targetMenu.close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter) {
      // Only the press: a held Enter must not add again and again.
      if (event is KeyDownEvent) _addToPanel();
      return KeyEventResult.handled;
    }
    final step = switch (key) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0 || (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final shown = _lastShown;
    if (shown.isEmpty) return KeyEventResult.handled;
    final current = shown.indexWhere((e) => e.id == _pickedIn(shown)?.id);
    _pick(shown[(current + step).clamp(0, shown.length - 1)]);
    return KeyEventResult.handled;
  }

  void _clearSearch() {
    _query.clear();
    _searchFocus.requestFocus();
    setState(() {});
  }

  void _onRail(LibraryCategory? category) {
    // A rail click leaves the search: `All` is what a search selects.
    _query.clear();
    setState(() => _category = category);
  }

  /// Asks for a card on [pageId] (named after [entry]'s category) and makes
  /// it. Null when the user cancels.
  Future<LibraryTarget?> _makeCard(String pageId, LibraryEntry? entry) async {
    final page = ref
        .read(commandPanelProvider)
        .pages
        .firstWhere((p) => p.id == pageId);
    final result = await showNewCardDialog(
      context,
      pageName: page.name,
      initialTitle: entry?.category.label ?? '',
      initialIcon: entry == null
          ? kDefaultPanelIcon
          : defaultIconFor(entry.category),
      // The icon comes from the category, so the form says so.
      suggestedFor: entry?.category.label,
    );
    if (result == null || !mounted) return null;
    final id = nextPanelId(ref.read(commandPanelProvider), 'c');
    ref
        .read(commandPanelProvider.notifier)
        .edit(
          (p) => addCard(p, pageId, result.title, icon: result.icon, id: id),
        );
    return LibraryTarget(pageId, id);
  }

  Future<void> _newCardFromMenu(String pageId) async {
    final made = await _makeCard(pageId, _pickedIn(_lastShown));
    if (made != null && mounted) setState(() => _target = made);
  }

  Future<void> _addToPanel() async {
    final entry = _pickedIn(_lastShown);
    if (entry == null) return;
    var target = validLibraryTarget(ref.read(commandPanelProvider), _target);
    if (target.cardId == null) {
      final made = await _makeCard(target.pageId, entry);
      if (made == null || !mounted) return;
      target = made;
      setState(() => _target = made);
    }
    final cardId = target.cardId!;
    final label = libraryTargetLabel(ref.read(commandPanelProvider), target);
    if (isRawCommandEntry(entry)) {
      final added = await showDialog<bool>(
        context: context,
        builder: (_) => CustomCommandDialog(
          target: CustomCommandTarget(pageId: target.pageId, cardId: cardId),
        ),
      );
      if (added != true || !mounted) return;
    } else {
      // Buttons only when the preview could offer them.
      final show =
          entry.kind is ChoiceKind &&
              _show == PanelShow.buttons &&
              libraryButtonsOffered(context, entry)
          ? PanelShow.buttons
          : PanelShow.dropdown;
      ref
          .read(commandPanelProvider.notifier)
          .edit((p) => addEntryItem(p, cardId, entry, show: show));
    }
    setState(() => _added = LibraryAdded(entry.id, label));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final panel = ref.watch(commandPanelProvider);
    final modelsKey = ref.watch(
      workspaceProvider.select(
        (nodes) => _modelsKey([for (final n in nodes) n.name]),
      ),
    );
    if (modelsKey != _supportKey) {
      _supportKey = modelsKey;
      _supportCache.clear();
    }
    final models = _modelsOf(modelsKey);
    LibrarySupport supportOf(LibraryEntry e) =>
        _supportCache.putIfAbsent(e.id, () => LibrarySupport.of(e, models));

    final list = _list(supportOf);
    _lastShown = list.shown;
    final picked = _pickedIn(list.shown);
    final target = validLibraryTarget(panel, _target);
    final card = panel.pages
        .where((p) => p.id == target.pageId)
        .expand((p) => p.cards)
        .where((c) => c.id == target.cardId)
        .firstOrNull;
    final offered = picked != null && libraryButtonsOffered(context, picked);
    final show = offered && _show == PanelShow.buttons
        ? PanelShow.buttons
        : PanelShow.dropdown;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: CommandLibraryDialog.width,
        height: CommandLibraryDialog.height,
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxWidth < 900;
            return FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const DialogTitleBar(
                    icon: Icons.dashboard_customize_outlined,
                    title: 'Command Library',
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _searchRow(context, list.shown.length),
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    FocusTraversalOrder(
                                      order: const NumericFocusOrder(2),
                                      child: LibraryRail(
                                        compact: compact,
                                        width: compact
                                            ? LibraryRail.compactWidth
                                            : LibraryRail.boardWidth,
                                        counts: libraryCategoryCounts(
                                          kLibraryRows,
                                        ),
                                        selected: _searching ? null : _category,
                                        onSelect: _onRail,
                                      ),
                                    ),
                                    VerticalDivider(
                                      width: 1,
                                      color: cs.outlineVariant,
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          FocusTraversalOrder(
                                            order: const NumericFocusOrder(3),
                                            child: LibraryListHeader(
                                              compact: compact,
                                              onlySupported: _onlySupported,
                                              onChanged: (v) => setState(
                                                () => _onlySupported = v,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            child: FocusTraversalOrder(
                                              order: const NumericFocusOrder(4),
                                              child: LibraryList(
                                                rows: list.shown,
                                                grouped:
                                                    _searching ||
                                                    _category == null,
                                                searching: _searching,
                                                onClearSearch: _clearSearch,
                                                words: libraryQueryWords(
                                                  _query.text,
                                                ),
                                                supportOf: supportOf,
                                                onPanel: entryIdsOnPanel(panel),
                                                pickedId: picked?.id,
                                                added: _added,
                                                hiddenCount: list.hidden,
                                                emptyTitle: _category == null
                                                    ? 'No supported commands'
                                                    : 'No supported commands '
                                                          'in ${_category!.label}',
                                                listFocus: _listFocus,
                                                onPick: _pick,
                                                onShowAll: () => setState(
                                                  () => _onlySupported = false,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        FocusTraversalOrder(
                          order: const NumericFocusOrder(5),
                          child: LibraryDetail(
                            width: compact ? 300 : LibraryDetail.boardWidth,
                            entry: picked,
                            support: supportOf(picked ?? kRawCommandEntry),
                            placements: picked == null
                                ? const []
                                : entryPlacements(panel, picked.id),
                            show: show,
                            buttonsOffered: offered,
                            onShow: (s) => setState(() => _show = s),
                            cardTitle:
                                card?.title ?? picked?.category.label ?? '',
                            cardIcon: panelIconData(
                              card?.icon ??
                                  (picked == null
                                      ? kDefaultPanelIcon
                                      : defaultIconFor(picked.category)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FocusTraversalOrder(
                    order: const NumericFocusOrder(6),
                    child: DialogFooter(
                      minHeight: 68,
                      message: Row(
                        children: [
                          Text('Add to', style: t.label),
                          const SizedBox(width: 10),
                          LibraryTargetField(
                            panel: panel,
                            target: target,
                            menu: _targetMenu,
                            onTarget: (v) => setState(() => _target = v),
                            onNewCard: _newCardFromMenu,
                          ),
                        ],
                      ),
                      actions: [
                        RingFocus(
                          radius: RingFocus.buttonRadius,
                          child: TextButton(
                            key: const ValueKey('library-close'),
                            style: RingFocus.style(),
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Close'),
                          ),
                        ),
                        RingFocus(
                          radius: RingFocus.buttonRadius,
                          child: SizedBox(
                            width: 144,
                            child: FilledButton(
                              key: const ValueKey('library-add'),
                              style: RingFocus.style(),
                              onPressed: picked == null ? null : _addToPanel,
                              child: const Text('Add to panel'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _searchRow(BuildContext context, int count) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return FocusTraversalOrder(
      order: const NumericFocusOrder(1),
      child: Container(
        height: 64,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: TextField(
          key: const ValueKey('library-search'),
          controller: _query,
          focusNode: _searchFocus,
          autofocus: true,
          style: plainFieldStyle,
          decoration: dialogFieldDecoration(
            context,
            hintText: 'Search commands',
            prefixIcon: Icons.search,
            pill: true,
            suffixIcon: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_searching)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        libraryResultCount(count),
                        key: const ValueKey('library-result-count'),
                        style: t.caption,
                      ),
                    ),
                  // The slot is kept while the field is empty, so the text
                  // room does not change when typing starts.
                  SizedBox.square(
                    dimension: FieldSlotButton.slot,
                    child: _query.text.isEmpty
                        ? null
                        : FieldSlotButton.clearSearch(onPressed: _clearSearch),
                  ),
                ],
              ),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
  }
}
