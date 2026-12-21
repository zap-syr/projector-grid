import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel_edit.dart';
import '../../providers/command_panel_provider.dart';
import '../common/ring_focus.dart';
import '../common/segmented_tabs.dart';
import '../custom_tooltip.dart';

/// The tabs of the control bar.
enum ControlBarTab { general, panel }

/// The top row of the control bar, the same on both tabs: the `General | Panel`
/// strip, then two round 32 px buttons, Edit panel and the panel menu. Nothing
/// in it moves on a tab switch.
class ControlBarTabRow extends ConsumerWidget {
  const ControlBarTabRow({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final ControlBarTab selected;
  final ValueChanged<ControlBarTab> onChanged;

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
          // Edit mode comes with its own change; the button keeps its place
          // and its look until then.
          const PanelRoundButton(
            key: ValueKey('panel-edit'),
            icon: Icons.edit_outlined,
            tooltip: 'Edit panel',
            onPressed: null,
          ),
          const SizedBox(width: buttonGap),
          _PanelMenu(onCommand: () => onChanged(ControlBarTab.panel)),
        ],
      ),
    );
  }
}

/// A round 32 px outlined icon button with a tooltip.
class PanelRoundButton extends StatelessWidget {
  const PanelRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.showTooltip = true,
  });

  final IconData icon;
  final String tooltip;

  /// Null disables the button.
  final VoidCallback? onPressed;

  /// False while the button's own menu is open: the tooltip would lie over
  /// it.
  final bool showTooltip;

  static const double size = 32;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final idle = cs.outline.withValues(alpha: 0.6);
    return CustomTooltip(
      message: tooltip,
      enabled: showTooltip,
      child: SizedBox.square(
        dimension: size,
        child: RingFocus(
          radius: size / 2,
          child: IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(
              width: size,
              height: size,
            ),
            visualDensity: VisualDensity.standard,
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: t.secondary,
                disabledForegroundColor: t.disabled,
                side: BorderSide(
                  color: onPressed == null ? idle.withValues(alpha: 0.3) : idle,
                ),
              ),
            ),
            icon: Icon(icon),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}

/// The panel menu: find and fold, then the page commands, then deleting a
/// page. It works on both tabs; a command run from General shows the Panel.
class _PanelMenu extends ConsumerWidget {
  const _PanelMenu({required this.onCommand});

  final VoidCallback onCommand;

  /// The menu's width: the item rows' content plus the menu's 6 px inset and
  /// the item's 10 px padding on each side.
  static const double _contentWidth = 220;
  static const double _menuWidth = _contentWidth + 2 * 6 + 2 * 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final panel = ref.watch(commandPanelProvider);
    final page = panel.currentPage;
    final hasCards = page.cards.isNotEmpty;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;

    void fold(bool collapsed) {
      ref
          .read(commandPanelProvider.notifier)
          .edit((p) => setAllCollapsed(p, p.currentPage.id, collapsed));
      onCommand();
    }

    return MenuAnchor(
      // Right-aligned under the button, as the mockup draws it.
      alignmentOffset: const Offset(PanelRoundButton.size - _menuWidth, 4),
      menuChildren: [
        // Search, the page commands and Delete Page wait for their own
        // changes; they are shown, in their final place, disabled.
        _MenuRow(
          key: const ValueKey('panel-menu-search'),
          icon: Icons.search,
          label: 'Search Panel',
          shortcut: mac ? 'Cmd+F' : 'Ctrl+F',
          onPressed: null,
        ),
        _MenuRow(
          key: const ValueKey('panel-menu-collapse'),
          icon: Icons.unfold_less,
          label: 'Collapse All',
          onPressed: hasCards ? () => fold(true) : null,
        ),
        _MenuRow(
          key: const ValueKey('panel-menu-expand'),
          icon: Icons.unfold_more,
          label: 'Expand All',
          onPressed: hasCards ? () => fold(false) : null,
        ),
        const Divider(height: 13),
        const _MenuRow(
          key: ValueKey('panel-menu-new-page'),
          icon: Icons.add_box_outlined,
          label: 'New Page...',
          onPressed: null,
        ),
        const _MenuRow(
          key: ValueKey('panel-menu-rename-page'),
          icon: Icons.edit_outlined,
          label: 'Rename Page...',
          onPressed: null,
        ),
        const _MenuRow(
          key: ValueKey('panel-menu-manage-pages'),
          icon: Icons.layers_outlined,
          label: 'Manage Pages...',
          onPressed: null,
        ),
        const Divider(height: 13),
        const _MenuRow(
          key: ValueKey('panel-menu-delete-page'),
          icon: Icons.delete_outline,
          label: 'Delete Page',
          destructive: true,
          onPressed: null,
        ),
      ],
      builder: (context, controller, _) => PanelRoundButton(
        key: const ValueKey('panel-menu'),
        icon: Icons.more_vert,
        tooltip: 'Panel menu',
        showTooltip: !controller.isOpen,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// One command of the panel menu: icon, label, and the shortcut at the end
/// where it has one.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.shortcut,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final String? shortcut;

  /// Red when it can be used: it deletes something.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final enabled = onPressed != null;
    final color = !enabled
        ? t.disabled
        : destructive
        ? Theme.of(context).colorScheme.error
        : t.primary;
    return MenuItemButton(
      onPressed: onPressed,
      style: MenuItemButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: const Size(0, 0),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints.tightFor(
          width: _PanelMenu._contentWidth,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: !enabled
                  ? t.disabled
                  : destructive
                  ? color
                  : t.secondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(color: color),
              ),
            ),
            if (shortcut != null)
              Text(
                shortcut!,
                style: t.caption.copyWith(color: enabled ? null : t.disabled),
              ),
          ],
        ),
      ),
    );
  }
}
