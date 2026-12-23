import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/panel_file_provider.dart';
import '../common/ring_focus.dart';
import '../common/segmented_tabs.dart';
import '../custom_tooltip.dart';
import '../panel/page_dialogs.dart';
import '../panel/panel_delete_confirm.dart';
import '../panel/panel_file_commands.dart';
import '../panel/panel_icon_data.dart';
import '../panel/panel_import_dialog.dart'
    show kPanelExportIcon, kPanelImportIcon;
import 'control_bar_parts.dart';
import 'panel_menu.dart';

/// The tabs of the control bar.
enum ControlBarTab { general, panel }

/// The top row of the control bar, the same on both tabs and in Edit mode: the
/// `General | Panel` strip, then two round 32 px buttons, Edit panel (a filled
/// check, Done, while editing) and the panel menu. Nothing in it moves on a
/// tab switch or when Edit mode starts.
class ControlBarTabRow extends ConsumerWidget {
  const ControlBarTabRow({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.editing,
    required this.onEditingChanged,
    this.editFocusNode,
    this.menuFocusNode,
    this.onSearch,
    this.onImported,
  });

  /// Pages of a file came into the panel, and one of them is shown.
  final VoidCallback? onImported;

  final ControlBarTab selected;
  final ValueChanged<ControlBarTab> onChanged;

  /// Edit mode of the panel.
  final bool editing;
  final ValueChanged<bool> onEditingChanged;

  /// The Edit panel / Done button's focus node.
  final FocusNode? editFocusNode;

  /// The panel menu button's focus node: the find bar gives the focus back to
  /// it when it closes.
  final FocusNode? menuFocusNode;

  /// `Search Panel`: opens the find bar. The menu row works when the panel
  /// has a card and Edit mode is off.
  final VoidCallback? onSearch;

  /// Between the strip and the pencil.
  static const double tabsGap = 8;

  /// Between the two buttons.
  static const double buttonGap = 4;

  /// The row's height: the strip's.
  static const double height = 40;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: height,
      child: Row(
        children: [
          // The strip takes what the two buttons leave: 243 px in the 319 px
          // the bar's border and gutters leave, the same on every tab.
          Expanded(
            child: SegmentedTabs<ControlBarTab>(
              key: const ValueKey('control-bar-tabs'),
              selected: selected,
              onChanged: onChanged,
              tabs: const [
                SegmentedTab(value: ControlBarTab.general, label: 'General'),
                SegmentedTab(value: ControlBarTab.panel, label: 'Panel'),
              ],
            ),
          ),
          const SizedBox(width: tabsGap),
          // The same button in the same place: a pencil, then a filled check.
          PanelRoundButton(
            key: const ValueKey('panel-edit'),
            icon: editing ? Icons.check : Icons.edit_outlined,
            tooltip: editing ? 'Done' : 'Edit panel',
            filled: editing,
            focusNode: editFocusNode,
            onPressed: () => onEditingChanged(!editing),
          ),
          const SizedBox(width: buttonGap),
          _PanelMenu(
            editing: editing,
            buttonFocusNode: menuFocusNode,
            onSearch: onSearch,
            onCommand: () => onChanged(ControlBarTab.panel),
            onImported: onImported,
          ),
        ],
      ),
    );
  }
}

/// A round 32 px outlined icon button with a tooltip: the shape of the Lens
/// card's round buttons.
class PanelRoundButton extends StatelessWidget {
  const PanelRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.showTooltip = true,
    this.active = false,
    this.filled = false,
    this.focusNode,
  });

  final IconData icon;
  final String tooltip;

  /// Null disables the button.
  final VoidCallback? onPressed;

  /// False while the button's own menu is open: the tooltip would lie over
  /// it.
  final bool showTooltip;

  /// While the button's menu is open: the hover fill stays and the icon takes
  /// the primary text colour.
  final bool active;

  /// The primary fill with the on-primary icon: Done while editing.
  final bool filled;

  final FocusNode? focusNode;

  static const double size = 32;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    var style = commandButtonStyle(
      context,
      height: size,
      padding: EdgeInsets.zero,
      shape: const CircleBorder(),
    );
    if (filled) {
      style = style.copyWith(
        backgroundColor: WidgetStatePropertyAll(cs.primary),
        side: WidgetStatePropertyAll(BorderSide(color: cs.primary)),
        overlayColor: WidgetStatePropertyAll(
          cs.onPrimary.withValues(alpha: 0.12),
        ),
      );
    } else if (active) {
      style = style.copyWith(
        backgroundColor: WidgetStatePropertyAll(
          cs.onSurface.withValues(alpha: 0.08),
        ),
      );
    }
    return CustomTooltip(
      message: tooltip,
      enabled: showTooltip,
      // A click changes what the button is (Edit panel turns into Done): the
      // old name would hang over the new button until the pointer leaves.
      hideOnPress: true,
      child: SizedBox.square(
        dimension: size,
        child: RingFocus(
          radius: size / 2,
          child: OutlinedButton(
            focusNode: focusNode,
            style: RingFocus.style(style),
            onPressed: onPressed,
            child: Icon(
              icon,
              size: 18,
              color: onPressed == null
                  ? t.disabled
                  : filled
                  ? cs.onPrimary
                  : active
                  ? t.primary
                  : t.secondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The panel menu: find and fold, then the page commands, then the import and
/// export of the whole panel, then deleting a page. It works on both tabs; a
/// command run from General shows the Panel.
class _PanelMenu extends ConsumerWidget {
  const _PanelMenu({
    required this.editing,
    required this.onCommand,
    this.buttonFocusNode,
    this.onSearch,
    this.onImported,
  });

  final bool editing;
  final VoidCallback onCommand;
  final FocusNode? buttonFocusNode;
  final VoidCallback? onSearch;
  final VoidCallback? onImported;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = ref.watch(commandPanelProvider);
    final page = panel.currentPage;
    final hasCards = page.cards.isNotEmpty;
    // The find bar looks at every page; Edit mode and search exclude each
    // other.
    final canSearch =
        !editing &&
        onSearch != null &&
        panel.pages.any((p) => p.cards.isNotEmpty);
    // The window stays usable under the system's file window: no second one.
    final fileBusy = ref.watch(panelFileProvider);
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final notifier = ref.read(commandPanelProvider.notifier);

    void fold(bool collapsed) {
      notifier.edit((p) => setAllCollapsed(p, p.currentPage.id, collapsed));
      onCommand();
    }

    Future<void> newPage() async {
      onCommand();
      final name = await showPageNameDialog(
        context,
        title: 'New Page',
        actionLabel: 'Create page',
      );
      if (name != null) notifier.edit((p) => addPage(p, name));
    }

    Future<void> renamePageCommand() async {
      onCommand();
      final name = await showPageNameDialog(
        context,
        title: 'Rename Page',
        actionLabel: 'Rename',
        initial: page.name,
      );
      if (name != null && name != page.name) {
        notifier.edit((p) => renamePage(p, page.id, name));
      }
    }

    Future<void> managePages() {
      onCommand();
      return showManagePagesDialog(context);
    }

    Future<void> importPanel() async {
      onCommand();
      if (await importPanelFromFile(context, ref)) onImported?.call();
    }

    Future<void> exportPanel() {
      onCommand();
      return exportPanelToFile(context, ref);
    }

    Future<void> deletePageCommand() async {
      onCommand();
      final question = deletePageQuestion(page);
      if (question != null &&
          !await confirmPanelDelete(
            context,
            question,
            confirmLabel: 'Delete',
          )) {
        return;
      }
      notifier.edit((p) => deletePage(p, page.id));
    }

    return PanelMenu(
      keyPrefix: 'panel-menu',
      buttonFocusNode: buttonFocusNode,
      firstFocusId: canSearch
          ? 'search'
          : hasCards
          ? 'collapse'
          : 'new-page',
      entries: [
        PanelMenuRow(
          id: 'search',
          icon: Icons.search,
          label: 'Search Panel',
          shortcut: mac ? 'Cmd+F' : 'Ctrl+F',
          onPressed: canSearch ? onSearch : null,
        ),
        PanelMenuRow(
          id: 'collapse',
          icon: Icons.unfold_less,
          label: 'Collapse All',
          onPressed: hasCards ? () => fold(true) : null,
        ),
        PanelMenuRow(
          id: 'expand',
          icon: Icons.unfold_more,
          label: 'Expand All',
          onPressed: hasCards ? () => fold(false) : null,
        ),
        const PanelMenuDivider(),
        PanelMenuRow(
          id: 'new-page',
          icon: Icons.add_box_outlined,
          label: 'New Page...',
          onPressed: newPage,
        ),
        PanelMenuRow(
          id: 'rename-page',
          icon: Icons.edit_outlined,
          label: 'Rename Page...',
          onPressed: renamePageCommand,
        ),
        PanelMenuRow(
          id: 'manage-pages',
          icon: kPanelPageIcon,
          label: 'Manage Pages...',
          onPressed: managePages,
        ),
        const PanelMenuDivider(),
        PanelMenuRow(
          id: 'import',
          icon: kPanelImportIcon,
          label: 'Import Panel...',
          onPressed: fileBusy ? null : importPanel,
        ),
        PanelMenuRow(
          id: 'export',
          icon: kPanelExportIcon,
          label: 'Export Panel...',
          onPressed: fileBusy || panel.isBlank ? null : exportPanel,
        ),
        const PanelMenuDivider(),
        PanelMenuRow(
          id: 'delete-page',
          icon: Icons.delete_outline,
          label: 'Delete Page',
          destructive: true,
          onPressed: panel.pages.length > 1 ? deletePageCommand : null,
        ),
      ],
      buttonBuilder: (context, state) => PanelRoundButton(
        key: state.key,
        icon: Icons.more_vert,
        tooltip: 'Panel menu',
        showTooltip: !state.open,
        active: state.open,
        focusNode: state.focusNode,
        onPressed: state.onPressed,
      ),
    );
  }
}
