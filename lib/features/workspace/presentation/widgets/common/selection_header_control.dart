import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/list_selection.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import '../network_setup/press_lock.dart';
import 'menu_check_gutter.dart';
import 'selection_checkbox.dart';
import 'selection_list_scope.dart';

/// Where the rows of a list start in the traversal order of its group, after
/// the header's checkbox and arrow.
const double kSelectionRowOrderStart = 10;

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
    this.menuController,
    this.onReveal,
    this.menuLeftLimit,
  });

  final Key checkboxKey;
  final SelectionLevel level;

  /// The Select all line; its count is what the checkbox tooltip names.
  final SelectionMenuEntry<T> all;
  final List<SelectionMenuEntry<T>> filters;
  final VoidCallback onToggle;
  final ValueChanged<T> onPick;
  final VoidCallback onClear;

  /// The owner's handle on the menu, for a list that scrolls sideways under
  /// it: the owner closes the menu when its body scrolls, as the control
  /// leaves the view with it.
  final MenuController? menuController;

  /// Brings the focused control into view (a table scrolled sideways). Called
  /// before the keyboard opens the menu, which opens on the next frame so it
  /// is anchored where the control now is.
  final VoidCallback? onReveal;

  /// The window x the menu panel may not start left of: the visible left
  /// edge of a list that scrolls sideways under the control.
  final double? Function()? menuLeftLimit;

  /// Traversal order of the checkbox and the arrow inside a list's ordered
  /// group; the rows start at [kSelectionRowOrderStart].
  static const double checkboxOrder = 0;
  static const double arrowOrder = 1;

  @override
  State<SelectionHeaderControl<T>> createState() =>
      _SelectionHeaderControlState<T>();
}

class _SelectionHeaderControlState<T> extends State<SelectionHeaderControl<T>> {
  static const double _width = 48;
  static const double _height = 28;
  static const double _arrowWidth = 20;
  static const double _menuWidth = 240;

  final _ownMenu = MenuController();
  MenuController get _menu => widget.menuController ?? _ownMenu;
  final _arrow = FocusNode(debugLabel: 'selection menu arrow');
  final _guard = ActivationKeyGuard();

  /// The second click of a double click on the arrow must not close the menu
  /// the first one opened.
  final _arrowLock = PressLock();
  final Map<T, FocusNode> _items = {};
  var _hovered = false;
  var _open = false;
  var _arrowFocused = false;
  var _checkFocused = false;

  /// The key that opened the menu: the focus goes to the current line then,
  /// and back to the arrow when it closes.
  var _openedByKey = false;

  @override
  void initState() {
    super.initState();
    _guard.attach();
  }

  @override
  void dispose() {
    _guard.detach();
    _arrowLock.dispose();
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
    final reveal = widget.onReveal;
    if (byKey && reveal != null) {
      // The control may be scrolled out of view: bring it back first, and
      // open once it has been laid out where it now is.
      reveal();
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted && !_menu.isOpen) _openMenu();
        })
        // A callback alone waits for a frame that nothing may ask for.
        ..ensureVisualUpdate();
      return;
    }
    _openMenu();
  }

  /// Opens the menu under the control, or, when the control is scrolled
  /// partly out of view, at the visible edge: the panel never starts left of
  /// the list (or past the dialog).
  void _openMenu() {
    final limit = widget.menuLeftLimit?.call();
    final box = context.findRenderObject();
    if (limit != null && box is RenderBox && box.attached) {
      final dx = limit - box.localToGlobal(Offset.zero).dx;
      if (dx > 0) {
        _menu.open(position: Offset(dx, _height));
        return;
      }
    }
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
    // Focus back on the arrow when the keyboard was at work: the menu was
    // opened with a key, or Escape closed it. A pure mouse pick leaves the
    // focus where the list had it, so no ring shows after it; a click that
    // closed the menu on something else keeps its own focus.
    final inside = _items.values.any((n) => n.hasFocus);
    _guard.recordEscape();
    final keyboard = _openedByKey || _guard.escapeHeld;
    if (mounted) setState(() => _open = false);
    if (inside && !keyboard) {
      // A mouse pick: the focus was on a menu line that is going away, so it
      // goes to the list, not to the arrow (no ring), and Ctrl+A and Escape
      // keep working.
      final list = mounted ? SelectionListScope.focusNodeOf(context) : null;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted && list != null && list.canRequestFocus) {
            list.requestFocus();
          }
        })
        ..ensureVisualUpdate();
      return;
    }
    if (!inside || !keyboard) return;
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
    final node = _itemNode(e.value);
    return ActivationKeyGuarded(
      guard: _guard,
      child: tip == null
          ? button
          // Beside the line, so it covers no other line of the menu; shown
          // while the line has the focus when the keyboard opened the menu.
          : ListenableBuilder(
              listenable: node,
              builder: (context, child) => CustomTooltip(
                message: tip,
                placement: TooltipPlacement.right,
                pinned: _openedByKey && node.hasFocus,
                child: child!,
              ),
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
    // One focus look for both stops, a 2 px ring around that stop's own part
    // of the shape, only while the keyboard is in use.
    final keyboard =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    BoxDecoration ring(bool focused) => focused && keyboard
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.primary, width: 2),
          )
        : const BoxDecoration();

    final checkbox = CustomTooltip(
      message: level == SelectionLevel.none
          ? 'Select all (${widget.all.count})'
          : 'Clear selection',
      // Below the control, as board 8: above it the bubble would cover the
      // card's headline.
      placement: TooltipPlacement.bottom,
      enabled: enabled,
      child: SelectionCheckbox(
        key: widget.checkboxKey,
        tristate: true,
        // The ring is the part's, drawn here: the Material disc would run
        // over the header's top line.
        focusRing: false,
        onFocusChange: (f) => setState(() => _checkFocused = f),
        value: switch (level) {
          SelectionLevel.all => true,
          SelectionLevel.partial => null,
          SelectionLevel.none => false,
        },
        onTap: enabled ? (range, {byKey = false}) => widget.onToggle() : null,
      ),
    );

    final arrow = CustomTooltip(
      message: 'Select by',
      placement: TooltipPlacement.bottom,
      enabled: enabled && !_open,
      child: Focus(
        key: const ValueKey('selection-menu-arrow'),
        focusNode: _arrow,
        canRequestFocus: enabled,
        onFocusChange: (f) => setState(() => _arrowFocused = f),
        onKeyEvent: _onArrowKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled
              ? () {
                  if (_arrowLock.locked) return;
                  if (!_menu.isOpen) _arrowLock.lock();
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
          decoration: BoxDecoration(
            color: hover,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              // 2 px of the shape, the 24 px checkbox: 26 in all.
              // The ring is always a DecoratedBox, empty when there is none:
              // a Container that gains a foreground decoration gains a
              // widget, which would rebuild the checkbox and throw its focus
              // back to the arrow the moment it arrives.
              DecoratedBox(
                key: const ValueKey('selection-part-check'),
                position: DecorationPosition.foreground,
                decoration: ring(_checkFocused),
                child: SizedBox(
                  width: 2 + kSelectionCheckboxSize,
                  height: _height,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FocusTraversalOrder(
                        order: const NumericFocusOrder(
                          SelectionHeaderControl.checkboxOrder,
                        ),
                        child: SizedBox.square(
                          dimension: kSelectionCheckboxSize,
                          child: checkbox,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              DecoratedBox(
                key: const ValueKey('selection-part-arrow'),
                position: DecorationPosition.foreground,
                decoration: ring(_arrowFocused),
                child: SizedBox(
                  width: _width - 2 - kSelectionCheckboxSize,
                  height: _height,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FocusTraversalOrder(
                      order: const NumericFocusOrder(
                        SelectionHeaderControl.arrowOrder,
                      ),
                      child: arrow,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
