import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/list_selection.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import 'menu_check_gutter.dart';
import 'selection_checkbox.dart';

/// One line of the header menu: Select all or a quick filter.
class SelectionMenuEntry<T> {
  const SelectionMenuEntry({
    required this.value,
    required this.label,
    required this.count,
    this.current = false,
    this.tooltip,
  });

  final T value;
  final String label;

  /// How many rows picking it ticks. 0 dims the line and disables it.
  final int count;

  /// Its set is exactly the selection: it carries the check.
  final bool current;
  final String? tooltip;
}

/// The header cell of a selectable list: the select-all checkbox and, next to
/// it, an arrow that opens the quick-filter menu, in one 48 x 28 hover shape.
///
/// The checkbox: nothing ticked ticks every row that can be, the dash or all
/// clears. The arrow is its own Tab stop; Enter, Space or Down open the menu
/// with the focus on its current line, Escape closes it and the focus comes
/// back to the arrow. The menu is Select all, the quick filters (each
/// replaces the selection), then Clear selection.
class SelectionHeaderControl<T> extends StatefulWidget {
  const SelectionHeaderControl({
    super.key,
    required this.checkboxKey,
    required this.level,
    required this.all,
    required this.filters,
    required this.onToggle,
    required this.onPick,
    required this.onClear,
  });

  final Key checkboxKey;
  final SelectionLevel level;

  /// The Select all line; its count is what the checkbox tooltip names.
  final SelectionMenuEntry<T> all;
  final List<SelectionMenuEntry<T>> filters;
  final VoidCallback onToggle;
  final ValueChanged<T> onPick;
  final VoidCallback onClear;

  @override
  State<SelectionHeaderControl<T>> createState() =>
      _SelectionHeaderControlState<T>();
}

class _SelectionHeaderControlState<T> extends State<SelectionHeaderControl<T>> {
  static const double _width = 48;
  static const double _height = 28;
  static const double _arrowWidth = 20;
  static const double _menuWidth = 240;

  final _menu = MenuController();
  final _arrow = FocusNode(debugLabel: 'selection menu arrow');
  final _guard = ActivationKeyGuard();
  final Map<T, FocusNode> _items = {};
  var _hovered = false;
  var _open = false;
  var _focused = false;

  /// The key that opened the menu: the focus goes to the current line then.
  var _openedByKey = false;

  @override
  void initState() {
    super.initState();
    _guard.attach();
  }

  @override
  void dispose() {
    _guard.detach();
    _arrow.dispose();
    for (final n in _items.values) {
      n.dispose();
    }
    super.dispose();
  }

  bool get _enabled => widget.all.count > 0;

  FocusNode _itemNode(T value) =>
      _items.putIfAbsent(value, () => FocusNode(debugLabel: 'menu item'));

  void _toggleMenu({required bool byKey}) {
    if (!_enabled) return;
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    _openedByKey = byKey;
    // The key that opens the menu may still be down when the focus moves
    // into it: its repeats must not press the line it lands on.
    _guard.record();
    _menu.open();
  }

  void _onOpen() {
    setState(() => _open = true);
    if (!_openedByKey) return;
    // After the menu is built: the current line, else the first that works.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_menu.isOpen) return;
      final entries = [widget.all, ...widget.filters];
      final target =
          entries.where((e) => e.current && e.count > 0).firstOrNull ??
          entries.where((e) => e.count > 0).firstOrNull;
      if (target != null) _itemNode(target.value).requestFocus();
    });
  }

  void _onClose() {
    // Focus back on the arrow when it was in the menu, whichever way the
    // menu closed; a click that closed it on something else keeps its focus.
    final inside = _items.values.any((n) => n.hasFocus);
    _guard.recordEscape();
    if (mounted) setState(() => _open = false);
    if (!inside) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _enabled) _arrow.requestFocus();
    });
  }

  KeyEventResult _onArrowKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    // The Escape that closed the menu is still down: its repeats must not
    // reach the dialog and close it.
    if (key == LogicalKeyboardKey.escape && _guard.escapeHeld) {
      return KeyEventResult.handled;
    }
    final opens =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.arrowDown;
    if (!opens) return KeyEventResult.ignored;
    // A key that was already down when the focus came here, and every repeat,
    // do nothing: a held Enter opens the menu once.
    if (_guard.onKeyEvent(node, event) == KeyEventResult.handled) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent) _toggleMenu(byKey: true);
    return KeyEventResult.handled;
  }

  /// The menu is 240 px wide, so a line fills what its inset leaves: the
  /// lines set the width, the menu takes the theme's own padding around them.
  static final _itemStyle = ButtonStyle(
    // The theme's compact density would take 8 px off the 36.
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const WidgetStatePropertyAll(
      Size(_menuWidth - 2 * AppTheme.menuInset, 36),
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
  );

  Widget _item(BuildContext context, SelectionMenuEntry<T> e) {
    final t = AppText.of(context);
    final enabled = e.count > 0;
    final button = MenuItemButton(
      focusNode: _itemNode(e.value),
      leadingIcon: MenuCheckGutter(checked: e.current),
      style: _itemStyle,
      onPressed: enabled ? () => widget.onPick(e.value) : null,
      child: Row(
        children: [
          Expanded(child: Text(e.label)),
          const SizedBox(width: 10),
          Text(
            '${e.count}',
            style: t.caption.copyWith(
              color: enabled ? t.tertiary : t.disabled,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    final tip = e.tooltip;
    return ActivationKeyGuarded(
      guard: _guard,
      child: tip == null
          ? button
          : CustomTooltip(
              message: tip,
              placement: TooltipPlacement.bottom,
              child: button,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final level = widget.level;
    final enabled = _enabled;
    final hover = _open
        ? cs.onSurface.withValues(alpha: 0.12)
        : _hovered && enabled
        ? cs.onSurface.withValues(alpha: 0.08)
        : Colors.transparent;
    final ring =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

    final checkbox = CustomTooltip(
      message: level == SelectionLevel.none
          ? 'Select all (${widget.all.count})'
          : 'Clear selection',
      enabled: enabled,
      child: SelectionCheckbox(
        key: widget.checkboxKey,
        tristate: true,
        value: switch (level) {
          SelectionLevel.all => true,
          SelectionLevel.partial => null,
          SelectionLevel.none => false,
        },
        onTap: enabled ? (_) => widget.onToggle() : null,
      ),
    );

    final arrow = CustomTooltip(
      message: 'Select by',
      enabled: enabled && !_open,
      child: Focus(
        key: const ValueKey('selection-menu-arrow'),
        focusNode: _arrow,
        canRequestFocus: enabled,
        onFocusChange: (f) => setState(() => _focused = f),
        onKeyEvent: _onArrowKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () {
                  _arrow.requestFocus();
                  _toggleMenu(byKey: false);
                }
              : null,
          child: SizedBox(
            width: _arrowWidth,
            height: _height,
            child: Icon(
              Icons.expand_more,
              size: 16,
              color: enabled ? t.secondary : t.disabled,
            ),
          ),
        ),
      ),
    );

    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 4),
      onOpen: _onOpen,
      onClose: _onClose,
      menuChildren: [
        _item(context, widget.all),
        const Divider(height: 9, thickness: 1),
        for (final f in widget.filters) _item(context, f),
        const Divider(height: 9, thickness: 1),
        ActivationKeyGuarded(
          guard: _guard,
          child: MenuItemButton(
            leadingIcon: const MenuCheckGutter(),
            style: _itemStyle,
            onPressed: level == SelectionLevel.none ? null : widget.onClear,
            child: const Text('Clear selection'),
          ),
        ),
      ],
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Container(
          width: _width,
          height: _height,
          padding: const EdgeInsets.only(left: 2),
          decoration: BoxDecoration(
            color: hover,
            borderRadius: BorderRadius.circular(8),
          ),
          foregroundDecoration: ring
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.primary, width: 2),
                )
              : null,
          child: Row(
            children: [
              SizedBox.square(
                dimension: kSelectionCheckboxSize,
                child: checkbox,
              ),
              arrow,
            ],
          ),
        ),
      ),
    );
  }
}
