import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/library_support.dart';
import '../common/dialog_parts.dart';
import '../common/focus_ring.dart';
import '../network_setup/activation_key_guard.dart';

/// The footer's `Add to` field: one field that shows `Page / Card`, and a
/// list of every card grouped under its page's name with the number of items
/// in it, the current target checked, and `New card...` under each page.
///
/// The menu is the field's width. From the keyboard Enter or Space opens it
/// with the focus on the current row (the first one when the target has no
/// card), the arrows move inside it, Escape closes only the menu and the
/// focus comes back to the field.
class LibraryTargetField extends StatefulWidget {
  const LibraryTargetField({
    super.key,
    required this.panel,
    required this.target,
    required this.menu,
    required this.onTarget,
    required this.onNewCard,
  });

  /// The field's width on the board, and the menu's.
  static const double width = 260;

  /// A menu row, as high as a dropdown's.
  static const double rowHeight = 36;

  /// What the menu keeps clear round its rows: the inset (the border is drawn
  /// inside the menu's width).
  static const double _menuInset = 6;
  static const double _rowPadding = 10;

  /// The room a row's content has in the menu.
  static const double contentWidth = width - 2 * (_menuInset + _rowPadding);

  final CommandPanel panel;
  final LibraryTarget target;

  /// Held by the dialog, which asks it whether the menu is open: while it is,
  /// the dialog's own keys (the arrows, Enter, Escape) stay out of its way.
  final MenuController menu;
  final ValueChanged<LibraryTarget> onTarget;

  /// Asked for the page to make a card on.
  final ValueChanged<String> onNewCard;

  @override
  State<LibraryTargetField> createState() => _LibraryTargetFieldState();
}

class _LibraryTargetFieldState extends State<LibraryTargetField> {
  final _button = FocusNode(debugLabel: 'library target');
  final _guard = ActivationKeyGuard();
  final _rows = <String, FocusNode>{};
  var _open = false;

  /// The key that opened the menu: the focus goes into it then, and comes
  /// back to the field when it closes.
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
      _rows.putIfAbsent(id, () => FocusNode(debugLabel: 'library target $id'));

  /// The row the focus lands on: the current card, else the first row.
  String? get _firstRow {
    final target = widget.target;
    if (target.cardId != null) return 'card:${target.cardId}';
    final pages = widget.panel.pages;
    if (pages.isEmpty) return null;
    final first = pages.first;
    return first.cards.isEmpty
        ? 'new:${first.id}'
        : 'card:${first.cards.first.id}';
  }

  KeyEventResult _onButtonKey(FocusNode node, KeyEvent event) {
    if (!_button.hasPrimaryFocus) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      // A held Escape that closed the menu must not go on to close the
      // Library.
      if (_guard.escapeHeld) return KeyEventResult.handled;
      if (widget.menu.isOpen && event is KeyDownEvent) {
        widget.menu.close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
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
    if (widget.menu.isOpen) {
      widget.menu.close();
      return;
    }
    _openedByKey = _activationDown;
    _activationDown = false;
    if (_openedByKey) _guard.record();
    widget.menu.open();
  }

  void _onOpen() {
    setState(() => _open = true);
    if (!_openedByKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.menu.isOpen) return;
      final id = _firstRow;
      if (id != null) _row(id).requestFocus();
    });
  }

  void _onClose() {
    final byKey = _openedByKey;
    _openedByKey = false;
    if (mounted) setState(() => _open = false);
    if (!byKey) return;
    _guard.recordEscape();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _button.requestFocus();
    });
  }

  Widget _menuRow({
    required String id,
    required Key key,
    required String label,
    required VoidCallback onPressed,
    IconData? icon,
    bool current = false,
    String? count,
  }) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    // The current card reads in the primary colour; `New card...` is the
    // quiet one.
    final color = current
        ? cs.primary
        : icon != null
        ? t.secondary
        : t.primary;
    return ActivationKeyGuarded(
      guard: _guard,
      child: MenuItemButton(
        key: key,
        focusNode: _row(id),
        onPressed: onPressed,
        style: MenuItemButton.styleFrom(
          // The theme's compact density and the padded tap target would each
          // change the 36 px row.
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(
            horizontal: LibraryTargetField._rowPadding,
          ),
          minimumSize: const Size(0, LibraryTargetField.rowHeight),
          maximumSize: const Size(
            double.infinity,
            LibraryTargetField.rowHeight,
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints.tightFor(
            width: LibraryTargetField.contentWidth,
          ),
          child: Row(
            spacing: 10,
            children: [
              // Every row keeps the slot a check or a plus takes, so the
              // labels share one edge.
              SizedBox(
                width: 18,
                child: current
                    ? Icon(Icons.check, size: 18, color: cs.primary)
                    : icon == null
                    ? null
                    : Icon(icon, size: 18, color: t.secondary),
              ),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(
                    color: color,
                    fontWeight: current ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (count != null) Text(count, style: t.caption),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final panel = widget.panel;
    final target = widget.target;
    final label = libraryTargetLabel(panel, target);
    final children = <Widget>[];
    for (final page in panel.pages) {
      children.add(
        Container(
          height: 28,
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
          child: Text(
            page.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.label,
          ),
        ),
      );
      for (final card in page.cards) {
        children.add(
          _menuRow(
            id: 'card:${card.id}',
            key: ValueKey('library-target-${card.id}'),
            label: card.title,
            current: target.cardId == card.id,
            count: '${card.items.length}',
            onPressed: () => widget.onTarget(LibraryTarget(page.id, card.id)),
          ),
        );
      }
      children.add(
        _menuRow(
          id: 'new:${page.id}',
          key: ValueKey('library-new-card-${page.id}'),
          label: 'New card...',
          icon: Icons.add,
          onPressed: () => widget.onNewCard(page.id),
        ),
      );
    }
    final idle = cs.outline.withValues(alpha: 0.6);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onButtonKey,
      child: MenuAnchor(
        controller: widget.menu,
        childFocusNode: _button,
        onOpen: _onOpen,
        onClose: _onClose,
        style: const MenuStyle(
          minimumSize: WidgetStatePropertyAll(
            Size(LibraryTargetField.width, 0),
          ),
          maximumSize: WidgetStatePropertyAll(
            Size(LibraryTargetField.width, double.infinity),
          ),
        ),
        menuChildren: children,
        builder: (context, controller, _) => FocusRing(
          focused: _button.hasFocus && !_open,
          radius: dialogFieldRadius,
          outside: true,
          distance: 2,
          child: SizedBox(
            width: LibraryTargetField.width,
            height: dialogFieldHeight,
            child: Material(
              color: DialogSurfaces.of(context).field,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(dialogFieldRadius),
                side: _open
                    ? BorderSide(color: cs.primary, width: 2)
                    : BorderSide(color: idle),
              ),
              child: InkWell(
                key: const ValueKey('library-target-field'),
                focusNode: _button,
                focusColor: Colors.transparent,
                customBorder: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(dialogFieldRadius),
                ),
                onFocusChange: (_) => setState(() {}),
                onTap: _press,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          key: const ValueKey('library-target-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: plainFieldStyle.copyWith(color: t.primary),
                        ),
                      ),
                      Icon(
                        _open ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: t.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
