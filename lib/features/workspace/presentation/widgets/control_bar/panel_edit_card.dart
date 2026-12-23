import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../../domain/panel_icons.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dialog_parts.dart';
import '../command_library/command_library_dialog.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../panel/panel_delete_confirm.dart';
import '../panel/panel_icon_data.dart';
import '../panel/panel_icon_grid.dart';
import 'control_bar_parts.dart';
import 'panel_card_view.dart';
import 'panel_dashed_button.dart';
import 'panel_drag.dart';
import 'panel_edit_item.dart';
import 'panel_inline_field.dart';
import 'panel_menu.dart';
import 'panel_popover.dart';

/// A card of the panel in Edit mode: a handle, the icon as a button, the
/// title as a field, the fold chevron and the card's menu, then the items
/// (inert, with their own handle and menu) and an `Add command` pill.
class PanelEditCard extends ConsumerStatefulWidget {
  const PanelEditCard({super.key, required this.card});

  final PanelCard card;

  /// The header row: the tile's 30 px, as outside Edit mode.
  static const double headerHeight = 30;

  @override
  ConsumerState<PanelEditCard> createState() => _PanelEditCardState();
}

class _PanelEditCardState extends ConsumerState<PanelEditCard> {
  final _title = FocusNode(debugLabel: 'card title');
  final _more = FocusNode(debugLabel: 'card menu button');

  /// While the card's handle carries it: drawn dimmed where it stands.
  var _dragging = false;

  @override
  void dispose() {
    _title.dispose();
    _more.dispose();
    super.dispose();
  }

  PanelCard get card => widget.card;

  Future<void> _delete() async {
    final question = deleteCardQuestion(card);
    if (question != null &&
        !await confirmPanelDelete(context, question, confirmLabel: 'Delete')) {
      return;
    }
    if (!mounted) return;
    ref.read(commandPanelProvider.notifier).edit((p) => deleteCard(p, card.id));
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    final notifier = ref.read(commandPanelProvider.notifier);
    final t = AppText.of(context);
    final pageId = panel.pages
        .firstWhere(
          (p) => p.cards.any((c) => c.id == card.id),
          orElse: () => panel.currentPage,
        )
        .id;
    final otherPages = pageMoveTargets(panel, pageId);

    return Opacity(
      opacity: _dragging ? kDragSourceOpacity : 1,
      child: DialogCard(
        key: ValueKey('panel-card-${card.id}'),
        padding: const EdgeInsets.all(ControlBarMetrics.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: PanelEditCard.headerHeight,
              child: Row(
                children: [
                  PanelDragHandle<PanelCardDrag>(
                    key: ValueKey('panel-card-handle-${card.id}'),
                    data: PanelCardDrag(card.id, card.title),
                    label: card.title,
                    height: PanelEditCard.headerHeight,
                    onDraggingChanged: (on) {
                      if (mounted) setState(() => _dragging = on);
                    },
                  ),
                  const SizedBox(width: 4),
                  _IconTileButton(card: card),
                  const SizedBox(width: 10),
                  // The 32 px field and buttons overflow the 30 px row by a
                  // pixel on each side, so the card is no taller than outside
                  // Edit mode.
                  Expanded(
                    child: OverflowBox(
                      maxHeight: PanelInlineField.height,
                      child: PanelInlineField(
                        key: ValueKey('panel-card-title-${card.id}'),
                        text: card.title,
                        style: t.cardTitle,
                        focusNode: _title,
                        onKeyClosed: _more.requestFocus,
                        onCommit: (name) =>
                            notifier.edit((p) => renameCard(p, card.id, name)),
                      ),
                    ),
                  ),
                  if (card.collapsed) ...[
                    const SizedBox(width: 10),
                    Text(
                      card.items.length == 1
                          ? '1 item'
                          : '${card.items.length} items',
                      key: ValueKey('panel-card-count-${card.id}'),
                      style: t.caption,
                    ),
                  ],
                  const SizedBox(width: 4),
                  SizedBox(
                    width: PanelCardView.chevronSize,
                    child: OverflowBox(
                      maxHeight: PanelCardView.chevronSize,
                      child: PanelFoldButton(
                        key: ValueKey('panel-chevron-${card.id}'),
                        folded: card.collapsed,
                        onPressed: () => notifier.edit(
                          (p) => setCardCollapsed(p, card.id, !card.collapsed),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: PanelMoreButton.size,
                    child: OverflowBox(
                      maxHeight: PanelMoreButton.size,
                      child: PanelMenu(
                        buttonFocusNode: _more,
                        keyPrefix: 'panel-card-menu-${card.id}',
                        firstFocusId: 'rename',
                        contentWidth: 164,
                        entries: [
                          PanelMenuRow(
                            id: 'rename',
                            icon: Icons.edit_outlined,
                            label: 'Rename',
                            onPressed: () => _title.requestFocus(),
                          ),
                          PanelMenuRow(
                            id: 'move',
                            icon: Icons.drive_file_move_outlined,
                            label: 'Move to Page',
                            submenu: [
                              for (final p in otherPages)
                                PanelMenuRow(
                                  id: 'move-${p.id}',
                                  icon: kPanelPageIcon,
                                  label: p.name,
                                  onPressed: () => notifier.edit(
                                    (x) => moveCard(
                                      x,
                                      card.id,
                                      p.id,
                                      p.cards.length,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const PanelMenuDivider(),
                          PanelMenuRow(
                            id: 'delete',
                            icon: Icons.delete_outline,
                            label: 'Delete Card',
                            destructive: true,
                            onPressed: _delete,
                          ),
                        ],
                        buttonBuilder: (context, state) => PanelMoreButton(
                          key: state.key,
                          tooltip: 'Card menu',
                          state: state,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!card.collapsed) ...[
              const SizedBox(height: ControlBarMetrics.headerGap),
              PanelDropZone<PanelItemDrag>(
                gap: ControlBarMetrics.settingGap,
                ids: [for (final i in card.items) i.id],
                idOf: (d) => d.itemId,
                onDrop: (d, index) =>
                    notifier.edit((p) => moveItem(p, d.itemId, card.id, index)),
                builder: (context, keyFor, highlight) => DecoratedBox(
                  key: ValueKey('panel-card-drop-${card.id}'),
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: highlight
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          )
                        : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (card.items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: ControlBarMetrics.settingGap,
                          ),
                          child: Text(
                            'No commands',
                            key: ValueKey('panel-card-empty-${card.id}'),
                            style: t.description,
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: ControlBarMetrics.settingGap,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: ControlBarMetrics.settingGap,
                            children: [
                              for (final item in card.items)
                                KeyedSubtree(
                                  key: keyFor(item.id),
                                  child: PanelEditItem(
                                    key: ValueKey('panel-item-${item.id}'),
                                    item: item,
                                    cardId: card.id,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      PanelDashedButton(
                        key: ValueKey('panel-add-command-${card.id}'),
                        label: 'Add command',
                        icon: Icons.add,
                        onPressed: () =>
                            showCommandLibrary(context, cardId: card.id),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The 30 px icon tile of a card in Edit mode, as a button with a 1 px ring:
/// it opens the icon picker to the left of the tile. Picking an icon sets it,
/// saves and closes the popover.
class _IconTileButton extends ConsumerStatefulWidget {
  const _IconTileButton({required this.card});

  final PanelCard card;

  @override
  ConsumerState<_IconTileButton> createState() => _IconTileButtonState();
}

class _IconTileButtonState extends ConsumerState<_IconTileButton> {
  final _menu = MenuController();
  final _tile = FocusNode(debugLabel: 'card icon button');

  /// While the picker is open the tile's tooltip would lie over it.
  var _open = false;

  static const double size = 30;

  /// The popover's gap to the tile.
  static const double gap = 8;

  /// The picker's form: the title line, the gap and the grid.
  static final double formHeight =
      20 + 8 + PanelIconGrid.heightFor(kPanelIcons.length);

  @override
  void dispose() {
    _tile.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final card = widget.card;
    return PanelPopover(
      controller: _menu,
      restoreFocus: _tile,
      onOpen: () => setState(() => _open = true),
      onClose: () {
        if (mounted) setState(() => _open = false);
      },
      width: PanelIconGrid.width,
      height: formHeight,
      // Left of the tile, over the canvas, its top a little above the tile's.
      placement: (tile) => Offset(
        tile.left - gap - PanelIconGrid.width - 2 * PanelPopover.padding,
        tile.top - 8,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Card icon', style: t.label)),
              Text('${kPanelIcons.length} icons', style: t.caption),
            ],
          ),
          const SizedBox(height: 8),
          PanelIconGrid(
            selected: card.icon,
            autofocus: true,
            onPick: (key) {
              ref
                  .read(commandPanelProvider.notifier)
                  .edit((p) => setCardIcon(p, card.id, key));
              _menu.close();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) restoreFocusInPlace(_tile);
              });
            },
          ),
        ],
      ),
      builder: (context, controller) => CustomTooltip(
        message: 'Card icon',
        enabled: !_open,
        child: RingFocus(
          radius: 9,
          child: InkWell(
            key: ValueKey('panel-card-icon-${card.id}'),
            focusNode: _tile,
            borderRadius: BorderRadius.circular(9),
            splashFactory: NoSplash.splashFactory,
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                // The outline of the panel's outlined buttons; a 2 px primary
                // ring while the picker is open.
                border: Border.all(
                  color: _open ? cs.primary : dialogFieldNeutralBorder(cs),
                  width: _open ? 2 : 1,
                ),
              ),
              child: DialogIconTile(panelIconData(card.icon), size: size),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 32 px more button of a card or an item in Edit mode: three dots, a
/// hover fill that stays while its menu is open. The tooltip is its name for a
/// screen reader too.
class PanelMoreButton extends StatelessWidget {
  const PanelMoreButton({
    super.key,
    required this.tooltip,
    required this.state,
    this.copied = false,
  });

  final String tooltip;
  final PanelMenuButtonState state;

  /// Right after its menu copied something: a check in place of the dots, and
  /// `Copied`, which a screen reader says by itself, in place of the name.
  final bool copied;

  static const double size = 32;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final name = copied ? 'Copied' : tooltip;
    return CustomTooltip(
      message: name,
      enabled: !state.open,
      child: SizedBox.square(
        dimension: size,
        child: RingFocus(
          radius: size / 2,
          child: IconButton(
            focusNode: state.focusNode,
            iconSize: 18,
            padding: EdgeInsets.zero,
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: state.open ? t.primary : t.secondary,
                backgroundColor: state.open
                    ? cs.onSurface.withValues(alpha: 0.08)
                    : null,
              ),
            ),
            icon: Semantics(
              liveRegion: copied,
              child: Icon(
                copied ? Icons.check : Icons.more_vert,
                semanticLabel: name,
              ),
            ),
            onPressed: state.onPressed,
          ),
        ),
      ),
    );
  }
}
