import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/library_support.dart';
import '../common/dialog_parts.dart';
import '../common/focus_ring.dart';
import '../common/menu_check_gutter.dart';

/// The footer's `Add to` field: one field that shows `Page / Card`, and a
/// list of every card grouped under its page's name with the number of items
/// in it, the current target checked, and `New card...` under each page.
class LibraryTargetField extends StatefulWidget {
  const LibraryTargetField({
    super.key,
    required this.panel,
    required this.target,
    required this.onTarget,
    required this.onNewCard,
  });

  /// The field's width on the board.
  static const double width = 260;

  final CommandPanel panel;
  final LibraryTarget target;
  final ValueChanged<LibraryTarget> onTarget;

  /// Asked for the page to make a card on.
  final ValueChanged<String> onNewCard;

  @override
  State<LibraryTargetField> createState() => _LibraryTargetFieldState();
}

class _LibraryTargetFieldState extends State<LibraryTargetField> {
  final _menu = MenuController();
  final _button = FocusNode(debugLabel: 'library target');
  var _open = false;

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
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
        final current = target.cardId == card.id;
        children.add(
          MenuItemButton(
            key: ValueKey('library-target-${card.id}'),
            leadingIcon: MenuCheckGutter(checked: current),
            trailingIcon: Text('${card.items.length}', style: t.caption),
            onPressed: () => widget.onTarget(LibraryTarget(page.id, card.id)),
            child: Text(card.title),
          ),
        );
      }
      children.add(
        MenuItemButton(
          key: ValueKey('library-new-card-${page.id}'),
          leadingIcon: const Icon(Icons.add, size: 18),
          onPressed: () => widget.onNewCard(page.id),
          child: const Text('New card...'),
        ),
      );
    }
    final idle = cs.outline.withValues(alpha: 0.6);
    return MenuAnchor(
      controller: _menu,
      childFocusNode: _button,
      onOpen: () => setState(() => _open = true),
      onClose: () => setState(() => _open = false),
      style: const MenuStyle(
        minimumSize: WidgetStatePropertyAll(Size(LibraryTargetField.width, 0)),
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
              onTap: () => _open ? controller.close() : controller.open(),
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
    );
  }
}
