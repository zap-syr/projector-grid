import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';

import 'dialog_parts.dart';

class AppDropdownItem<T> {
  const AppDropdownItem({
    required this.value,
    required this.label,
    this.menuTitle,
    this.detail,
    this.leading,
  });

  final T value;

  /// A small picture before the text, in the list row and, for the picked
  /// item, in the field (a test pattern's thumbnail).
  final Widget? leading;

  /// Shown in the field once picked, and in the list unless [menuTitle]
  /// is set.
  final String label;

  /// The list row's own text when [detail] already carries part of [label]
  /// (the interface name, with its IP as the detail).
  final String? menuTitle;

  /// Muted monospace text at the right of the list row (an interface's IP).
  final String? detail;
}

/// The app's dropdown: a field whose list opens right under it at the
/// field's own width (an M3 [DropdownMenu]), not Flutter's classic popup
/// over the field. The control bar uses the same widget in its pill shape.
class AppDropdown<T> extends StatefulWidget {
  const AppDropdown({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.height = dialogFieldHeight,
    this.radius = 10,
    this.menuHeight = 260,
  });

  final List<AppDropdownItem<T>> items;
  final T? value;

  /// Null disables the field.
  final ValueChanged<T>? onChanged;
  final double height;
  final double radius;
  final double menuHeight;

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  final _menuController = MenuController();

  /// Only watches whether focus is somewhere inside the dropdown.
  final _focusWatch = FocusNode(
    debugLabel: 'AppDropdown',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _wasOpen = false;

  @override
  void dispose() {
    _focusWatch.dispose();
    super.dispose();
  }

  /// Runs on every rebuild of the field, which includes each open and close
  /// of the list.
  void _watchClose() {
    final open = _menuController.isOpen;
    final closed = _wasOpen && !open;
    _wasOpen = open;
    if (!closed) return;
    // Why: DropdownMenu focuses a hidden node when it opens, and that node
    // (like the arrow button) sits under a Shortcuts/Actions pair that eats
    // Escape even while the list is closed, so a dialog or the workspace
    // would never see it. So focus goes back to what had it before the list
    // opened (the workspace's shortcut focus), which a plain unfocus would
    // drop in favour of the bare scope. After the frame: focus can't change
    // mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focusWatch.hasFocus) return;
      FocusManager.instance.primaryFocus?.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
      // Opened from the keyboard, the node before was the arrow button, which
      // is just as deaf to Escape: leave the dropdown for the scope then.
      scheduleMicrotask(() {
        if (mounted && _focusWatch.hasFocus) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final value = widget.value;
    final onChanged = widget.onChanged;
    final height = widget.height;
    final radius = widget.radius;
    final menuHeight = widget.menuHeight;
    final cs = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: color, width: width),
        );
    final idle = cs.outline.withValues(alpha: 0.6);
    // Only a list that has pictures gets the leading slot, so every other
    // dropdown keeps its exact layout.
    final hasLeading = items.any((i) => i.leading != null);
    final picked = items.where((i) => i.value == value).firstOrNull;
    final pickedLeading = hasLeading ? picked?.leading : null;
    final Widget? leading = hasLeading
        ? UnconstrainedBox(
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: pickedLeading ?? const SizedBox.shrink(),
            ),
          )
        : null;
    // An item with a detail shows it in the closed field too: the field's
    // own text goes transparent (one font per text field) and the name and
    // the detail are drawn over it in their own roles.
    final pickedDetail = picked?.detail;
    final field = Focus(
      focusNode: _focusWatch,
      child: Theme(
        data: Theme.of(context).copyWith(
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(
              minimumSize: Size.zero,
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        child: DropdownMenu<T>(
          // A new list of items (e.g. interfaces read later) must rebuild the
          // field's text, which DropdownMenu only reads from initialSelection
          // on first build.
          key: ValueKey(Object.hashAll([value, ...items.map((i) => i.value)])),
          menuController: _menuController,
          // Stands in for the default decoration (same prefix icon, and the
          // default arrow button stays because suffixIcon is left null).
          decorationBuilder: (context, controller) {
            _watchClose();
            return InputDecoration(prefixIcon: leading);
          },
          enabled: onChanged != null,
          requestFocusOnTap: false,
          enableFilter: false,
          expandedInsets: EdgeInsets.zero,
          menuHeight: menuHeight,
          initialSelection: value,
          textStyle: pickedDetail == null
              ? plainFieldStyle
              : plainFieldStyle.copyWith(color: Colors.transparent),
          trailingIcon: const UnconstrainedBox(
            child: Icon(Icons.expand_more, size: 20),
          ),
          selectedTrailingIcon: const UnconstrainedBox(
            child: Icon(Icons.expand_less, size: 20),
          ),
          inputDecorationTheme: InputDecorationTheme(
            constraints: BoxConstraints.tightFor(height: height),
            isDense: true,
            filled: true,
            fillColor: DialogSurfaces.of(context).field,
            contentPadding: hasLeading
                ? const EdgeInsets.only(right: 12)
                : const EdgeInsets.symmetric(horizontal: 12),
            prefixIconConstraints: hasLeading
                ? BoxConstraints(minHeight: height)
                : null,
            suffixIconConstraints: BoxConstraints(
              minHeight: height,
              minWidth: 36,
            ),
            border: border(idle),
            enabledBorder: border(idle),
            disabledBorder: border(idle.withValues(alpha: 0.3)),
            focusedBorder: border(cs.primary, 2),
          ),
          menuStyle: MenuStyle(
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(vertical: 4),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
                side: BorderSide(color: cs.outlineVariant),
              ),
            ),
          ),
          dropdownMenuEntries: [
            for (final item in items)
              DropdownMenuEntry<T>(
                value: item.value,
                label: item.label,
                leadingIcon: item.leading,
                labelWidget: Text(
                  item.menuTitle ?? item.label,
                  overflow: TextOverflow.ellipsis,
                ),
                trailingIcon: item.detail == null
                    ? null
                    : Text(item.detail!, style: AppText.of(context).monoSmall),
              ),
          ],
          onSelected: (v) {
            if (v != null) onChanged?.call(v);
          },
        ),
      ),
    );
    if (pickedDetail == null) return field;
    final t = AppText.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        field,
        // Over the field's text, clear of its arrow; the click goes through.
        Positioned.fill(
          child: IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 40),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        picked!.menuTitle ?? picked.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(
                          color: onChanged == null ? t.disabled : t.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(pickedDetail, style: t.monoSmall),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
