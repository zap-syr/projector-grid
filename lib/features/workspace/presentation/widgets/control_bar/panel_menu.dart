import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/file_window_guard.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/focus_ring.dart';
import '../network_setup/activation_key_guard.dart';
import 'answer_guard.dart';
import 'panel_popover.dart';

/// One line of a [PanelMenu].
sealed class PanelMenuEntry {
  const PanelMenuEntry();
}

/// A command of the menu: icon, label, and the shortcut at the end where it
/// has one. A [submenu] makes it a row that opens beside the menu (a chevron
/// at its end); an empty one is a row that cannot be opened.
class PanelMenuRow extends PanelMenuEntry {
  const PanelMenuRow({
    required this.id,
    required this.icon,
    required this.label,
    this.onPressed,
    this.shortcut,
    this.destructive = false,
    this.submenu,
  });

  /// The key of the row is `<menu key>-<id>`.
  final String id;
  final IconData icon;
  final String label;

  /// Null disables the row.
  final VoidCallback? onPressed;
  final String? shortcut;

  /// Red when it can be used: it deletes something.
  final bool destructive;
  final List<PanelMenuEntry>? submenu;
}

class PanelMenuDivider extends PanelMenuEntry {
  const PanelMenuDivider();
}

/// A quiet line that names the rows under it (a page in a list of cards).
class PanelMenuHeading extends PanelMenuEntry {
  const PanelMenuHeading(this.text);

  final String text;
}

/// What a menu's button is built from.
class PanelMenuButtonState {
  const PanelMenuButtonState({
    required this.key,
    required this.focusNode,
    required this.open,
    required this.onPressed,
  });

  /// The menu's key: the button wears it.
  final Key key;
  final FocusNode focusNode;

  /// While the menu is open.
  final bool open;
  final VoidCallback onPressed;
}

/// A button with a menu of commands under it: the panel menu, a card's menu,
/// an item's menu.
///
/// Opened with Enter or Space, the focus goes to [firstFocusId] when it names
/// a row, the arrows move between the rows, Tab stays in the menu and Escape
/// closes it and gives the focus back to the button. Opened with the mouse,
/// nothing takes the focus. A held Enter or Space opens the menu once and its
/// repeats do not press the row the focus lands on.
class PanelMenu extends StatefulWidget {
  const PanelMenu({
    super.key,
    required this.keyPrefix,
    required this.entries,
    required this.buttonBuilder,
    this.firstFocusId,
    this.contentWidth = 220,
    this.buttonSize = 32,
    this.buttonFocusNode,
  });

  /// The key of the button; each row is `<keyPrefix>-<row id>`.
  final String keyPrefix;
  final List<PanelMenuEntry> entries;
  final Widget Function(BuildContext context, PanelMenuButtonState state)
  buttonBuilder;

  /// The row the focus goes to when a key opened the menu; null when no row
  /// can take it.
  final String? firstFocusId;

  /// The width of a row's content; the menu adds its 6 px inset and the row's
  /// 10 px padding on each side.
  final double contentWidth;
  final double buttonSize;

  /// The button's focus node when the caller needs to put the focus back on
  /// it (after a rename or a popover); the menu makes its own otherwise.
  final FocusNode? buttonFocusNode;

  /// The height of a row.
  static const double rowHeight = 36;

  @override
  State<PanelMenu> createState() => _PanelMenuState();
}

/// The menu that is open now, if any.
_PanelMenuState? _openMenu;

/// Closes the menu that is open behind a dialog nobody opened from it: a key
/// held in the system's file window goes on in the app and presses the menu's
/// button before the dialog for the file is there. Call it once the dialog is
/// up; the focus stays in it.
void closePanelMenuUnderDialog() => _openMenu?._closeUnderDialog();

class _PanelMenuState extends State<PanelMenu> {
  final _menu = MenuController();
  final _ownButton = FocusNode(debugLabel: 'panel menu button');
  FocusNode get _button => widget.buttonFocusNode ?? _ownButton;
  final _guard = ActivationKeyGuard();
  final Map<String, FocusNode> _rows = {};
  var _open = false;

  /// Where the menu's top left goes from the button's bottom left, decided as
  /// it opens.
  var _offset = Offset.zero;

  /// The key that opened the menu: the focus goes into it then, and comes
  /// back to the button when it closes.
  var _openedByKey = false;
  var _activationDown = false;

  @override
  void initState() {
    super.initState();
    _guard.attach();
  }

  /// Whether a dialog is over the page the menu is on.
  bool get _covered => ModalRoute.isCurrentOf(context) == false;

  void _closeUnderDialog() {
    _openedByKey = false; // the focus stays in the dialog
    _menu.close();
  }

  @override
  void dispose() {
    if (identical(_openMenu, this)) _openMenu = null;
    HardwareKeyboard.instance.removeHandler(_onMenuKey);
    _guard.detach();
    _ownButton.dispose();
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
    final offset = _place();
    if (offset != _offset) setState(() => _offset = offset);
    _menu.open();
  }

  /// The air between the button and the menu.
  static const double _gap = 4;

  double get _width =>
      widget.contentWidth + 2 * AppTheme.menuInset + 2 * _rowPadding;

  /// Right-aligned under the button, as the mockup draws it. Above it when the
  /// menu does not fit below within the window margin the popovers keep: the
  /// framework only moves a menu that would run past the window's last pixel,
  /// so one on a low item would touch the edge. When it fits neither below nor
  /// above (the panel menu in the smallest window) it opens left of the
  /// button: the framework would move it over the button, and the second click
  /// of a double click there would press a row.
  Offset _place() {
    final x = widget.buttonSize - _width;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return Offset(x, _gap);
    const margin = PanelPopover.edgeMargin;
    final window = MediaQuery.sizeOf(context).height;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    if (bottom + _gap + _height + margin <= window) return Offset(x, _gap);
    if (top - _gap - _height >= margin) {
      return Offset(x, -(widget.buttonSize + _gap + _height));
    }
    final besideTop = math.max(margin, window - margin - _height);
    return Offset(-_gap - _width, besideTop - bottom);
  }

  /// The height of the menu: its rows and dividers inside the theme's inset.
  /// Measured against the open menu in the tests.
  double get _height {
    var height = 2 * AppTheme.menuInset;
    for (final e in widget.entries) {
      height += switch (e) {
        PanelMenuRow() => PanelMenu.rowHeight,
        PanelMenuDivider() => 13,
        PanelMenuHeading() => 26,
      };
    }
    return height;
  }

  /// Whether the focus is on a row of the menu (or a submenu's), as opposed
  /// to nowhere or on the button behind it, as a mouse click leaves it.
  bool get _focusInRows => _rows.values.any((n) => n.hasFocus);

  /// While the menu is open and no row has the focus (it was opened with the
  /// mouse), the arrows go into the menu, on the first row or the last, and
  /// Escape closes only the menu. Taken before the focus tree sees them, or
  /// the arrow would move the focus to a control behind the menu and the
  /// Escape would reach the bar and end Edit mode as well. With a row focused
  /// the menu's own handling stays. Under a dialog the keys are the dialog's.
  bool _onMenuKey(KeyEvent event) {
    if (event is! KeyDownEvent || !_menu.isOpen || _focusInRows) return false;
    if (_covered || FileWindowGuard.holds(event)) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _openedByKey = true; // the focus goes back to the button on close
      _menu.close();
      return true;
    }
    final down = key == LogicalKeyboardKey.arrowDown;
    if (!down && key != LogicalKeyboardKey.arrowUp) return false;
    final rows = [
      for (final e in widget.entries)
        if (e is PanelMenuRow && (e.onPressed != null || e.submenu != null)) e,
    ];
    if (rows.isEmpty) return false;
    // The focus goes back to the button when a key closes the menu now.
    _openedByKey = true;
    final row = _row(down ? rows.first.id : rows.last.id);
    // After the key is through: a focus moved while the button holds it
    // would close the menu (the anchor closes when its button loses the focus
    // to a place outside the menu's scope for a moment).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _menu.isOpen) row.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }

  void _onOpen() {
    setState(() => _open = true);
    _openMenu = this;
    HardwareKeyboard.instance.addHandler(_onMenuKey);
    if (!_openedByKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_menu.isOpen || _covered) return;
      final first = widget.firstFocusId;
      if (first != null) _row(first).requestFocus();
    });
  }

  void _onClose() {
    if (identical(_openMenu, this)) _openMenu = null;
    HardwareKeyboard.instance.removeHandler(_onMenuKey);
    final byKey = _openedByKey;
    _openedByKey = false;
    if (mounted) setState(() => _open = false);
    if (!byKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) restoreFocusInPlace(_button);
    });
  }

  List<Widget> _children(List<PanelMenuEntry> entries) => [
    for (final e in entries)
      switch (e) {
        PanelMenuDivider() => const Divider(height: 13),
        PanelMenuHeading(:final text) => _Heading(text),
        PanelMenuRow(:final submenu) when submenu != null && submenu.isEmpty =>
          _item(e, null),
        PanelMenuRow(:final submenu) when submenu != null => _submenu(e),
        PanelMenuRow(:final onPressed) => _item(
          e,
          onPressed == null ? null : () => _pick(onPressed),
        ),
      },
  ];

  /// Where a row was last pressed with the pointer.
  var _pressedAt = Offset.zero;

  /// Runs a row's command. The menu is gone by the second click of a double
  /// click, which would press what was under the row or answer the dialog the
  /// row opened: it is taken. A key has no second click.
  void _pick(VoidCallback onPressed) {
    if (mounted && !FocusRing.keyboardDriven) {
      absorbSecondClick(context, _pressedAt);
    }
    onPressed();
  }

  Widget _item(PanelMenuRow row, VoidCallback? onPressed) =>
      ActivationKeyGuarded(
        guard: _guard,
        child: Listener(
          onPointerDown: (event) => _pressedAt = event.position,
          child: _MenuRow(
            key: ValueKey('${widget.keyPrefix}-${row.id}'),
            focusNode: _row(row.id),
            icon: row.icon,
            label: row.label,
            onPressed: onPressed,
            shortcut: row.shortcut,
            destructive: row.destructive,
            submenu: row.submenu != null,
            contentWidth: widget.contentWidth,
          ),
        ),
      );

  Widget _submenu(PanelMenuRow row) => ActivationKeyGuarded(
    guard: _guard,
    child: SubmenuButton(
      key: ValueKey('${widget.keyPrefix}-${row.id}'),
      focusNode: _row(row.id),
      alignmentOffset: AppTheme.submenuOffset,
      style: _rowStyle,
      menuChildren: _children(row.submenu!),
      // A 16 px chevron in the secondary colour ends the row in place of the
      // menu's filled triangle; the label gives it its room so the row is as
      // wide as the others.
      submenuIcon: WidgetStatePropertyAll(
        Icon(
          Icons.chevron_right,
          size: 16,
          color: AppText.of(context).secondary,
        ),
      ),
      child: _MenuRowContent(
        icon: row.icon,
        label: row.label,
        contentWidth: widget.contentWidth - _submenuArrowWidth,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onButtonKey,
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _button,
        onOpen: _onOpen,
        onClose: _onClose,
        alignmentOffset: _offset,
        menuChildren: _children(widget.entries),
        builder: (context, controller, _) => widget.buttonBuilder(
          context,
          PanelMenuButtonState(
            key: ValueKey(widget.keyPrefix),
            focusNode: _button,
            open: _open,
            onPressed: _press,
          ),
        ),
      ),
    );
  }
}

/// What a submenu button's own arrow takes at the end of its row.
const double _submenuArrowWidth = 32;

/// Each side of a row's content.
const double _rowPadding = 10;

/// The style of a row: the theme's compact density and the padded tap target
/// would each change the 36 px row.
final ButtonStyle _rowStyle = MenuItemButton.styleFrom(
  visualDensity: VisualDensity.standard,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: const EdgeInsets.symmetric(horizontal: _rowPadding),
  minimumSize: const Size(0, PanelMenu.rowHeight),
  maximumSize: const Size(double.infinity, PanelMenu.rowHeight),
);

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.of(context).caption,
    ),
  );
}

/// One command of a menu: icon, label, and the shortcut or the chevron of a
/// submenu at the end where it has one.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.focusNode,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.contentWidth,
    this.shortcut,
    this.destructive = false,
    this.submenu = false,
  });

  final FocusNode focusNode;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final String? shortcut;
  final bool destructive;
  final bool submenu;
  final double contentWidth;

  @override
  Widget build(BuildContext context) {
    return MenuItemButton(
      focusNode: focusNode,
      onPressed: onPressed,
      style: _rowStyle,
      child: _MenuRowContent(
        icon: icon,
        label: label,
        enabled: onPressed != null,
        shortcut: shortcut,
        destructive: destructive,
        submenu: submenu,
        contentWidth: contentWidth,
      ),
    );
  }
}

class _MenuRowContent extends StatelessWidget {
  const _MenuRowContent({
    required this.icon,
    required this.label,
    required this.contentWidth,
    this.enabled = true,
    this.shortcut,
    this.destructive = false,
    this.submenu = false,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final String? shortcut;
  final bool destructive;
  final bool submenu;
  final double contentWidth;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final color = !enabled
        ? t.disabled
        : destructive
        ? Theme.of(context).colorScheme.error
        : t.primary;
    return ConstrainedBox(
      constraints: BoxConstraints.tightFor(width: contentWidth),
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
              // No role is 14 px at w500: the weight the control bar's row
              // labels take, on the body role.
              style: t.body.copyWith(color: color, fontWeight: FontWeight.w500),
            ),
          ),
          if (shortcut != null)
            Text(
              shortcut!,
              style: t.caption.copyWith(color: enabled ? null : t.disabled),
            ),
          if (submenu)
            Icon(
              Icons.chevron_right,
              size: 16,
              color: enabled ? t.secondary : t.disabled,
            ),
        ],
      ),
    );
  }
}
