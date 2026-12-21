import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel_edit.dart';
import '../../providers/command_panel_provider.dart';
import '../common/ring_focus.dart';
import '../common/segmented_tabs.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import 'control_bar_parts.dart';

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
    if (active) {
      style = style.copyWith(
        backgroundColor: WidgetStatePropertyAll(
          cs.onSurface.withValues(alpha: 0.08),
        ),
      );
    }
    return CustomTooltip(
      message: tooltip,
      enabled: showTooltip,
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

/// The panel menu: find and fold, then the page commands, then deleting a
/// page. It works on both tabs; a command run from General shows the Panel.
///
/// Opened with Enter or Space, the focus goes to the first row that works,
/// the arrows move between the rows, Tab stays in the menu and Escape closes
/// it and gives the focus back to the button. Opened with the mouse, nothing
/// takes the focus.
class _PanelMenu extends ConsumerStatefulWidget {
  const _PanelMenu({required this.onCommand});

  final VoidCallback onCommand;

  /// The menu's width: the item rows' content plus the menu's 6 px inset and
  /// the item's 10 px padding on each side.
  static const double _contentWidth = 220;
  static const double _menuWidth = _contentWidth + 2 * 6 + 2 * 10;

  /// The height of a row.
  static const double _rowHeight = 36;

  @override
  ConsumerState<_PanelMenu> createState() => _PanelMenuState();
}

class _PanelMenuState extends ConsumerState<_PanelMenu> {
  final _menu = MenuController();
  final _button = FocusNode(debugLabel: 'panel menu button');
  final _guard = ActivationKeyGuard();
  final Map<String, FocusNode> _rows = {};
  var _open = false;

  /// The key that opened the menu: the focus goes into it then, and comes
  /// back to the button when it closes.
  var _openedByKey = false;
  var _activationDown = false;

  @override
  void initState() {
    super.initState();
    _guard.attach();
  }

  @override
  void dispose() {
    _guard.detach();
    _button.dispose();
    for (final n in _rows.values) {
      n.dispose();
    }
    super.dispose();
  }

  FocusNode _row(String id) =>
      _rows.putIfAbsent(id, () => FocusNode(debugLabel: 'panel menu $id'));

  KeyEventResult _onButtonKey(FocusNode node, KeyEvent event) {
    if (!_button.hasPrimaryFocus) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape &&
        _menu.isOpen &&
        event is KeyDownEvent) {
      // The menu has no row to take the focus (nothing on the page works):
      // Escape still closes it.
      _menu.close();
      return KeyEventResult.handled;
    }
    final activation =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space;
    if (!activation) return KeyEventResult.ignored;
    // A held key opens the menu once, and the repeats do not press the row
    // the focus then lands on.
    if (_guard.onKeyEvent(node, event) == KeyEventResult.handled) {
      return KeyEventResult.handled;
    }
    _activationDown = event is KeyDownEvent;
    return KeyEventResult.ignored;
  }

  void _press() {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    _openedByKey = _activationDown;
    _activationDown = false;
    if (_openedByKey) _guard.record();
    _menu.open();
  }

  void _onOpen() {
    setState(() => _open = true);
    if (!_openedByKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_menu.isOpen) return;
      final hasCards = ref
          .read(commandPanelProvider)
          .currentPage
          .cards
          .isNotEmpty;
      if (hasCards) _row('collapse').requestFocus();
    });
  }

  void _onClose() {
    final byKey = _openedByKey;
    _openedByKey = false;
    if (mounted) setState(() => _open = false);
    if (!byKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    final hasCards = panel.currentPage.cards.isNotEmpty;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;

    void fold(bool collapsed) {
      ref
          .read(commandPanelProvider.notifier)
          .edit((p) => setAllCollapsed(p, p.currentPage.id, collapsed));
      widget.onCommand();
    }

    Widget row(
      String id,
      IconData icon,
      String label, {
      VoidCallback? onPressed,
      String? shortcut,
      bool destructive = false,
    }) => ActivationKeyGuarded(
      guard: _guard,
      child: _MenuRow(
        key: ValueKey('panel-menu-$id'),
        focusNode: _row(id),
        icon: icon,
        label: label,
        onPressed: onPressed,
        shortcut: shortcut,
        destructive: destructive,
      ),
    );

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onButtonKey,
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _button,
        onOpen: _onOpen,
        onClose: _onClose,
        // Right-aligned under the button, as the mockup draws it.
        alignmentOffset: const Offset(
          PanelRoundButton.size - _PanelMenu._menuWidth,
          4,
        ),
        menuChildren: [
          // Search, the page commands and Delete Page wait for their own
          // changes; they are shown, in their final place, disabled.
          row(
            'search',
            Icons.search,
            'Search Panel',
            shortcut: mac ? 'Cmd+F' : 'Ctrl+F',
          ),
          row(
            'collapse',
            Icons.unfold_less,
            'Collapse All',
            onPressed: hasCards ? () => fold(true) : null,
          ),
          row(
            'expand',
            Icons.unfold_more,
            'Expand All',
            onPressed: hasCards ? () => fold(false) : null,
          ),
          const Divider(height: 13),
          row('new-page', Icons.add_box_outlined, 'New Page...'),
          row('rename-page', Icons.edit_outlined, 'Rename Page...'),
          row('manage-pages', Icons.layers_outlined, 'Manage Pages...'),
          const Divider(height: 13),
          row(
            'delete-page',
            Icons.delete_outline,
            'Delete Page',
            destructive: true,
          ),
        ],
        builder: (context, controller, _) => PanelRoundButton(
          key: const ValueKey('panel-menu'),
          icon: Icons.more_vert,
          tooltip: 'Panel menu',
          showTooltip: !_open,
          active: _open,
          focusNode: _button,
          onPressed: _press,
        ),
      ),
    );
  }
}

/// One command of the panel menu: icon, label, and the shortcut at the end
/// where it has one.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.focusNode,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.shortcut,
    this.destructive = false,
  });

  final FocusNode focusNode;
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
      focusNode: focusNode,
      onPressed: onPressed,
      style: MenuItemButton.styleFrom(
        // The theme's compact density and the padded tap target would each
        // change the 36 px row.
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, _PanelMenu._rowHeight),
        maximumSize: const Size(double.infinity, _PanelMenu._rowHeight),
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
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // No role is 14 px at w500: the weight the control bar's
                // row labels take, on the body role.
                style: t.body.copyWith(
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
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
