import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../providers/command_panel_provider.dart';
import '../custom_command_dialog.dart';
import '../panel/panel_delete_confirm.dart';
import '../panel/panel_icon_data.dart';
import 'control_bar_parts.dart';
import 'control_bar_scroll.dart';
import 'panel_drag.dart';
import 'panel_edit_card.dart';
import 'panel_inline_field.dart';
import 'panel_item_view.dart';
import 'panel_menu.dart';
import 'panel_options_form.dart';
import 'panel_popover.dart';

/// An item of a card in Edit mode: a handle, the item as it looks outside Edit
/// mode but inert at 72 % opacity (nothing sends: no tap, no key, no
/// dropdown), and its menu.
class PanelEditItem extends ConsumerStatefulWidget {
  const PanelEditItem({super.key, required this.item, required this.cardId});

  final PanelItem item;
  final String cardId;

  /// What the item's control is shown at: dimmed, to read as not working.
  static const double inertOpacity = 0.72;

  @override
  ConsumerState<PanelEditItem> createState() => _PanelEditItemState();
}

class _PanelEditItemState extends ConsumerState<PanelEditItem> {
  final _options = MenuController();
  final _more = FocusNode(debugLabel: 'item menu button');

  /// The item's menu button: the Options popover opens beside it.
  final _moreKey = GlobalKey();
  var _renaming = false;

  /// While the item's handle carries it: drawn dimmed where it stands.
  var _dragging = false;

  /// The bar's body while the Options popover keeps it from shrinking.
  ControlBarScrollState? _heldBody;

  @override
  void dispose() {
    // The popover can go without closing first, with the item under it.
    _heldBody?.release();
    _more.dispose();
    super.dispose();
  }

  PanelItem get item => widget.item;

  /// The label of a Choice or a Value stands above its control: the handle and
  /// the menu button then start lower, level with the control.
  bool get _labelAbove => switch (item.libraryEntry?.kind) {
    ChoiceKind() || ValueKind() => true,
    ActionKind() || ToggleKind() || StepKind() || null => false,
  };

  String get _name =>
      item.raw?.name ?? item.label ?? item.libraryEntry?.name ?? '';

  Future<void> _remove() async {
    final raw = item.raw;
    if (raw != null &&
        !await confirmPanelDelete(
          context,
          removeRawQuestion(item),
          confirmLabel: 'Remove',
        )) {
      return;
    }
    if (!mounted) return;
    ref.read(commandPanelProvider.notifier).edit((p) => removeItem(p, item.id));
  }

  void _openOptions() {
    // The menu is still closing: the popover opens once it has.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _options.open();
    });
  }

  List<PanelMenuEntry> _moveTargets(CommandPanel panel) {
    final targets = cardMoveTargets(panel, exceptCardId: widget.cardId);
    final notifier = ref.read(commandPanelProvider.notifier);
    final entries = <PanelMenuEntry>[];
    PanelPage? last;
    for (final target in targets) {
      if (panel.pages.length > 1 && last?.id != target.page.id) {
        entries.add(PanelMenuHeading(target.page.name));
      }
      last = target.page;
      entries.add(
        PanelMenuRow(
          id: 'move-${target.card.id}',
          icon: panelIconData(target.card.icon),
          label: target.card.title,
          onPressed: () => notifier.edit(
            (p) =>
                moveItem(p, item.id, target.card.id, target.card.items.length),
          ),
        ),
      );
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    final t = AppText.of(context);
    final isChoice = item.libraryEntry?.kind is ChoiceKind;
    final raw = item.raw;
    final lowered = _labelAbove ? 24.0 : 0.0;

    final Widget control = _renaming
        ? SizedBox(
            height: ControlBarMetrics.commandButtonHeight,
            child: Center(
              child: PanelInlineField(
                key: ValueKey('panel-rename-${item.id}'),
                text: _name,
                style: t.body.copyWith(fontWeight: FontWeight.w600),
                autofocus: true,
                allowEmpty: true,
                onKeyClosed: _more.requestFocus,
                onCommit: (name) => ref
                    .read(commandPanelProvider.notifier)
                    .edit((p) => renameItem(p, item.id, name)),
                onClosed: () {
                  if (mounted) setState(() => _renaming = false);
                },
              ),
            ),
          )
        : Opacity(
            opacity: PanelEditItem.inertOpacity,
            // The controls do not answer the pointer (PanelItemView leaves
            // them inert in Edit mode), the names do: a cut one has a tooltip.
            child: ExcludeFocus(child: PanelItemView(item: item)),
          );

    final entries = <PanelMenuEntry>[
      if (raw != null)
        PanelMenuRow(
          id: 'edit',
          icon: Icons.edit_outlined,
          label: 'Edit...',
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => CustomCommandDialog(existing: raw),
          ),
        )
      else if (!item.isUnknownEntry) ...[
        PanelMenuRow(
          id: 'rename',
          icon: Icons.edit_outlined,
          label: 'Rename',
          onPressed: () => setState(() => _renaming = true),
        ),
        PanelMenuRow(
          id: 'options',
          icon: Icons.tune,
          label: 'Options',
          onPressed: isChoice ? _openOptions : null,
        ),
      ],
      PanelMenuRow(
        id: 'move',
        icon: Icons.drive_file_move_outlined,
        label: 'Move to Card',
        submenu: _moveTargets(panel),
      ),
      const PanelMenuDivider(),
      PanelMenuRow(
        id: 'remove',
        icon: Icons.delete_outline,
        label: 'Remove',
        destructive: true,
        onPressed: _remove,
      ),
    ];

    return Opacity(
      opacity: _dragging ? kDragSourceOpacity : 1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: lowered),
            child: PanelDragHandle<PanelItemDrag>(
              key: ValueKey('panel-item-handle-${item.id}'),
              data: PanelItemDrag(item.id, _name),
              label: _name,
              height: ControlBarMetrics.commandButtonHeight,
              onDraggingChanged: (on) {
                if (mounted) setState(() => _dragging = on);
              },
            ),
          ),
          const SizedBox(width: 4),
          Expanded(child: control),
          const SizedBox(width: 4),
          Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(top: lowered + 2),
                child: KeyedSubtree(
                  key: _moreKey,
                  child: PanelMenu(
                    buttonFocusNode: _more,
                    keyPrefix: 'panel-item-menu-${item.id}',
                    firstFocusId: raw != null ? 'edit' : 'rename',
                    contentWidth: 164,
                    entries: entries,
                    buttonBuilder: (context, state) => PanelMoreButton(
                      key: state.key,
                      tooltip: 'Command menu',
                      state: state,
                    ),
                  ),
                ),
              ),
              // The Options popover hangs from an anchor laid over the item's
              // menu button, not from the item's control: the button stays
              // where it is when a tick adds a row of buttons to the item, so
              // the popover does too. It is right aligned like the menus and
              // kept inside the window's margin.
              Positioned(
                top: lowered + 2,
                left: 0,
                width: 32,
                height: 32,
                child: PanelPopover(
                  controller: _options,
                  restoreFocus: _more,
                  focusFirst: true,
                  // A tick can take rows of buttons off the item.
                  onOpen: () =>
                      (_heldBody = ControlBarScroll.maybeOf(context))?.hold(),
                  onClose: () => _heldBody?.release(),
                  width: PanelOptionsForm.width,
                  height: PanelOptionsForm.heightFor(
                    switch (item.libraryEntry?.kind) {
                      ChoiceKind(:final options) => options.length,
                      _ => 0,
                    },
                  ),
                  placement: (more) => Offset(
                    more.right -
                        PanelOptionsForm.width -
                        2 * PanelPopover.padding,
                    more.bottom + 4,
                  ),
                  content: PanelOptionsForm(itemId: item.id),
                  builder: (context, _) =>
                      const IgnorePointer(child: SizedBox.expand()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
