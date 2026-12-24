import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';

import 'dialog_parts.dart';
import 'file_window_guard.dart';
import 'focus_ring.dart';

/// The height of a row in the app's dropdown lists.
const double dropdownItemHeight = 36;

/// The value's inset from the left edge of a field-shaped dropdown.
const double fieldDropdownValueInset = 12;

/// The same for a pill dropdown (the control bar's): the value keeps clear of
/// the round end.
const double pillDropdownValueInset = 14;

class AppDropdownItem<T> {
  const AppDropdownItem({
    required this.value,
    required this.label,
    this.menuTitle,
    this.detail,
    this.leading,
    this.leadingWidth,
    this.fieldPrefix,
  });

  final T value;

  /// The start of [label] that the closed field draws as a lead-in in the
  /// secondary role and regular weight, the rest in the primary role at w600
  /// (`Page: ` before the page's name). [label] still holds all of it.
  final String? fieldPrefix;

  /// A small picture before the text, in the list row and, for the picked
  /// item, in the field (a test pattern's thumbnail).
  final Widget? leading;

  /// The width of [leading]. The closed field needs it to know how much room
  /// its text has, so a value that does not fit can end in an ellipsis; with
  /// none given such a field keeps the text field's own clipped text.
  final double? leadingWidth;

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
    this.valueInset = fieldDropdownValueInset,
    this.menuHeight = 260,
    this.hintText,
    this.error = false,
    this.semanticLabel,
    this.onOpenChanged,
  });

  final List<AppDropdownItem<T>> items;
  final T? value;

  /// The placeholder while [value] is none of [items].
  final String? hintText;

  /// The error border of a field that still needs a value. The focused and
  /// open looks stay on top of it.
  final bool error;

  /// What a screen reader says at the field beside its value.
  final String? semanticLabel;

  /// Called after the frame in which the list opened or closed: a caller whose
  /// [value] can change by itself keeps it still meanwhile, as another value
  /// or other [items] build the field anew and close its list.
  final ValueChanged<bool>? onOpenChanged;

  /// Null disables the field.
  final ValueChanged<T>? onChanged;
  final double height;
  final double radius;

  /// Where the picked value (and a leading picture) starts, from the left edge.
  final double valueInset;
  final double menuHeight;

  /// Whether [node] is the focus of a dropdown whose list is open: the list
  /// lies over what is around it and gives the focus back when it closes.
  static bool holdsOpenList(FocusNode node) =>
      node.parent != null &&
      (node.context
              ?.findAncestorStateOfType<_AppDropdownState<dynamic>>()
              ?._menuController
              .isOpen ??
          false);

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  final _menuController = MenuController();
  var _text = TextEditingController();
  Object? _textKey;

  /// One controller per DropdownMenu key. The re-keyed menu's initState writes
  /// its label into the controller it is given while the old menu's field,
  /// already inactive, still listens to it: that throws. So a new key gets a
  /// new controller, and the old one goes once the old field is gone.
  void _textFor(Object key) {
    if (_textKey == key) return;
    if (_textKey != null) {
      final old = _text;
      _text = TextEditingController();
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _textKey = key;
  }

  /// Only watches whether focus is somewhere inside the dropdown.
  final _focusWatch = FocusNode(
    debugLabel: 'AppDropdown',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _wasOpen = false;

  @override
  void initState() {
    super.initState();
    // The focused border follows the keyboard: a key press after a click, or
    // a pointer press, flips it without anything else rebuilding.
    _focusWatch.addListener(_onInputChanged);
    // A pick re-keys the inner DropdownMenu and disposes the focused arrow
    // with it, which never notifies _focusWatch: the manager does.
    FocusManager.instance.addListener(_onInputChanged);
    FocusManager.instance.addEarlyKeyEventHandler(_onEarlyKey);
    FocusRing.listen(_onInputChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onEarlyKey);
    FocusRing.unlisten(_onInputChanged);
    FocusManager.instance.removeListener(_onInputChanged);
    _focusWatch.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _ringNow =>
      _focusWatch.hasFocus &&
      FocusRing.keyboardDriven &&
      widget.onChanged != null;

  /// What the last build drew, so only a real change rebuilds the field.
  bool _ringShown = false;

  void _onInputChanged() {
    if (mounted && _ringNow != _ringShown) setState(() {});
  }

  /// Equal by what the list shows. A [AppDropdownItem.leading] widget is
  /// compared by identity: callers build it inline, so it always refreshes
  /// rather than ever showing a stale picture.
  static bool _sameItems<T>(
    List<AppDropdownItem<T>> a,
    List<AppDropdownItem<T>> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.value != y.value ||
          x.label != y.label ||
          x.menuTitle != y.menuTitle ||
          x.detail != y.detail ||
          !identical(x.leading, y.leading)) {
        return false;
      }
    }
    return true;
  }

  List<DropdownMenuEntry<T>>? _entries;
  List<AppDropdownItem<T>>? _entriesItems;
  ThemeData? _entriesTheme;

  /// The same list object while [items] and the theme are unchanged: a new
  /// list makes the open DropdownMenu forget its highlighted row, and the
  /// field rebuilds whenever the focus border flips (a key press while the
  /// list is open).
  List<DropdownMenuEntry<T>> _entriesFor(
    BuildContext context,
    List<AppDropdownItem<T>> items,
  ) {
    final theme = Theme.of(context);
    final cached = _entries;
    if (cached != null &&
        _sameItems(_entriesItems!, items) &&
        _entriesTheme == theme) {
      return cached;
    }
    // A copy: a caller may change its own list in place.
    _entriesItems = List.of(items);
    _entriesTheme = theme;
    return _entries = [
      for (final item in items)
        DropdownMenuEntry<T>(
          value: item.value,
          label: item.label,
          style: _entryStyle,
          leadingIcon: item.leading,
          labelWidget: Text(
            item.menuTitle ?? item.label,
            overflow: TextOverflow.ellipsis,
          ),
          trailingIcon: item.detail == null
              ? null
              : Text(item.detail!, style: AppText.of(context).monoSmall),
        ),
    ];
  }

  /// Rows are [dropdownItemHeight] high: compact density and the padded tap
  /// target would stretch them to 40.
  static final _entryStyle = ButtonStyle(
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const WidgetStatePropertyAll(Size(0, dropdownItemHeight)),
  );

  /// Runs on every rebuild of the field, which includes each open and close
  /// of the list.
  /// The label of the current value, as the last build saw it.
  String? _valueLabel;

  void _watchClose(String? valueLabel) {
    _valueLabel = valueLabel;
    final open = _menuController.isOpen;
    final closed = _wasOpen && !open;
    if (open != _wasOpen && widget.onOpenChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onOpenChanged?.call(open);
      });
    }
    _wasOpen = open;
    if (!closed) return;
    // The arrow keys write the highlighted row into the field. A list that
    // closes without a pick (Escape, a click outside) shows the real value
    // again in this very build: only the field's own text is touched, which
    // is built after this, so there is no frame with the wrong text.
    final shown = valueLabel ?? '';
    if (_text.text != shown) _text.text = shown;
    // A close by a key (a pick or Escape) keeps the place: the focus goes to
    // the arrow, which shows the focused border and where Tab goes on from.
    // The pick re-keys the field, so the arrow is looked up after the frame.
    final byKeyboard = FocusRing.keyboardDriven;
    // Why: DropdownMenu focuses a hidden node when it opens, and that node
    // sits under a Shortcuts/Actions pair that eats Escape even while the
    // list is closed, so a dialog or the workspace would never see it. After
    // a mouse close focus goes back to what had it before the list opened
    // (the workspace's shortcut focus), which a plain unfocus would drop in
    // favour of the bare scope. After the frame: focus can't change
    // mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (byKeyboard) {
        _focusArrow();
        return;
      }
      if (!_focusWatch.hasFocus) return;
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

  void _focusArrow() {
    for (final node in _focusWatch.traversalDescendants) {
      if (node.canRequestFocus) {
        node.requestFocus();
        return;
      }
    }
  }

  /// Escape on the closed field goes on to the dialog or the workspace. The
  /// field's menu anchor has its own Dismiss shortcut and action, always on,
  /// which would swallow it before any handler above the field, so this runs
  /// ahead of the focus tree: the dismiss is looked up above the field and run
  /// from here. With none to run, focus leaves the field for its scope first,
  /// so the key reaches the workspace's own handlers. A repeat of the Escape that closed
  /// the list does nothing.
  KeyEventResult _onEarlyKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        FileWindowGuard.holds(event)) {
      return KeyEventResult.ignored;
    }
    if (_menuController.isOpen) {
      // This Escape closes the list without a pick: the arrow keys wrote the
      // highlighted row into the field, so the real value goes back now, a
      // frame before the field notices the close.
      final label = _valueLabel ?? '';
      if (event is KeyDownEvent && _text.text != label) {
        _text.text = label;
      }
      return KeyEventResult.ignored;
    }
    if (!_focusWatch.hasFocus) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    const intent = DismissIntent();
    final action = Actions.maybeFind<DismissIntent>(context, intent: intent);
    if (action != null && action.isEnabled(intent)) {
      Actions.invoke(context, intent);
      return KeyEventResult.handled;
    }
    final manager = FocusManager.instance;
    // To the enclosing scope, never back along the focus history: in the
    // workspace that is the Tab path, whose previous stop is a sibling
    // control.
    manager.primaryFocus?.unfocus();
    manager.applyFocusChangesIfNeeded();
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final value = widget.value;
    final onChanged = widget.onChanged;
    final height = widget.height;
    final radius = widget.radius;
    final valueInset = widget.valueInset;
    final menuHeight = widget.menuHeight;
    final cs = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: color, width: width),
        );
    final idle = cs.outline.withValues(alpha: 0.6);
    final focusedByKeyboard = _ringShown = _ringNow;
    final menuKey = ValueKey(
      Object.hashAll([value, ...items.map((i) => i.value)]),
    );
    _textFor(menuKey);
    // Only a list that has pictures gets the leading slot, so every other
    // dropdown keeps its exact layout.
    final hasLeading = items.any((i) => i.leading != null);
    final picked = items.where((i) => i.value == value).firstOrNull;
    final pickedLeading = hasLeading ? picked?.leading : null;
    final Widget? leading = hasLeading
        ? UnconstrainedBox(
            child: Padding(
              padding: EdgeInsets.only(left: valueInset, right: 8),
              child: pickedLeading ?? const SizedBox.shrink(),
            ),
          )
        : null;
    // An item with a detail shows it in the closed field too: the field's
    // own text goes transparent (one font per text field) and the name and
    // the detail are drawn over it in their own roles.
    final pickedDetail = picked?.detail;
    final pickedPrefix = picked?.fieldPrefix;
    final tt = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    // The same style the field's text gets (the input text role, then the
    // field style), so the measure and the overlay match what it replaces.
    final valueStyle = (tt.bodyLarge ?? const TextStyle()).merge(
      plainFieldStyle,
    );
    final pickedLeadingWidth = hasLeading ? picked?.leadingWidth : null;
    // Whether the closed value is drawn over the field's own text.
    bool drawnOver(bool overflows) =>
        overflows || pickedDetail != null || pickedPrefix != null;
    Widget buildField(bool overflows) => Focus(
      focusNode: _focusWatch,
      child: Theme(
        data: Theme.of(context).copyWith(
          // A field that is off paints its text in the menu theme's disabled
          // colour whatever its style says: a text that is drawn over has to
          // be hidden there too.
          dropdownMenuTheme: drawnOver(overflows)
              ? Theme.of(context).dropdownMenuTheme
                    .copyWith(disabledColor: Colors.transparent)
              : null,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          iconButtonTheme: IconButtonThemeData(
            style:
                IconButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ).copyWith(
                  // The field's border is the focus look, not Material's disc.
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? Colors.transparent
                        : null,
                  ),
                ),
          ),
        ),
        child: DropdownMenu<T>(
          // A new list of items (e.g. interfaces read later) must rebuild the
          // field's text, which DropdownMenu only reads from initialSelection
          // on first build.
          key: menuKey,
          menuController: _menuController,
          controller: _text,
          // Stands in for the default decoration (same prefix icon, and the
          // default arrow button stays because suffixIcon is left null).
          decorationBuilder: (context, controller) {
            _watchClose(picked?.label);
            // An open list frames its field, however it was opened. Read here
            // rather than from the parent's build: this runs in the same
            // build as the open itself.
            return InputDecoration(
              prefixIcon: leading,
              hintText: widget.hintText,
              hintStyle: TextStyle(color: cs.outline),
              // Has no size and takes no room. The field is a node of its own
              // that a label around it never reaches, and the open list hangs
              // on that node, so it cannot be merged from outside either.
              counter: widget.semanticLabel == null
                  ? null
                  : Semantics(
                      label: widget.semanticLabel,
                      child: const SizedBox.shrink(),
                    ),
              enabledBorder: _menuController.isOpen
                  ? border(cs.primary, 2)
                  : null,
            );
          },
          enabled: onChanged != null,
          requestFocusOnTap: false,
          enableFilter: false,
          expandedInsets: EdgeInsets.zero,
          menuHeight: menuHeight,
          initialSelection: value,
          textStyle: drawnOver(overflows)
              ? plainFieldStyle.copyWith(color: Colors.transparent)
              : plainFieldStyle,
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
                : EdgeInsets.symmetric(horizontal: valueInset),
            prefixIconConstraints: hasLeading
                ? BoxConstraints(minHeight: height)
                : null,
            suffixIconConstraints: BoxConstraints(
              minHeight: height,
              minWidth: 36,
            ),
            // The field itself never takes focus (the arrow button does), so
            // the focused look is drawn as the resting border.
            border: border(idle),
            enabledBorder: focusedByKeyboard
                ? border(cs.primary, 2)
                : widget.error
                ? border(cs.error, 2)
                : border(idle),
            disabledBorder: border(idle.withValues(alpha: 0.3)),
            focusedBorder: border(cs.primary, 2),
          ),
          dropdownMenuEntries: _entriesFor(context, items),
          onSelected: (v) {
            if (v != null) onChanged?.call(v);
          },
        ),
      ),
    );
    final t = AppText.of(context);
    final textColor = onChanged == null ? t.disabled : t.primary;
    // The text field lays its value out between these insets: on the left the
    // text field's own 4 px, then the field's padding and the picture; on the
    // right the arrow's button with the air around it, whatever the field's
    // padding says. The closed value is its own text, which clips there; when
    // the label is wider than this room, that text goes transparent and a
    // [Text] with an ellipsis is drawn over the same room. Decided here, in
    // build, so no frame ever shows the clipped value.
    final leftInset =
        _fieldTextInset +
        (hasLeading ? valueInset + (pickedLeadingWidth ?? 0) + 8 : valueInset);
    const rightInset = _arrowSlotWidth + _arrowMargins;
    final label = picked?.label;
    final measurable = !hasLeading || pickedLeadingWidth != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (pickedDetail != null) {
          return Stack(
            fit: StackFit.passthrough,
            children: [
              buildField(false),
              // Over the field's text, clear of its arrow; the click goes
              // through.
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: EdgeInsets.only(left: valueInset, right: 40),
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
                              style: t.body.copyWith(color: textColor),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            pickedDetail,
                            style: onChanged == null
                                ? t.monoSmall.copyWith(color: t.disabled)
                                : t.monoSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        final room = constraints.maxWidth - leftInset - rightInset;
        // A prefixed label is two spans in two roles, which one text field
        // cannot hold: it is always drawn over the (transparent) field text.
        InlineSpan labelSpan(Color prefixColor, Color nameColor) =>
            pickedPrefix == null
            ? TextSpan(
                text: label,
                style: valueStyle.copyWith(color: nameColor),
              )
            : TextSpan(
                text: pickedPrefix,
                style: valueStyle.copyWith(color: prefixColor),
                children: [
                  TextSpan(
                    text: label!.substring(pickedPrefix.length),
                    style: TextStyle(
                      color: nameColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              );
        var overflows = false;
        if (label != null && measurable && constraints.hasBoundedWidth) {
          final painter = TextPainter(
            text: labelSpan(textColor, textColor),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          overflows = painter.width > room;
          painter.dispose();
        }
        // Always a Stack, so the field keeps its state when a resize flips
        // this on or off.
        return Stack(
          fit: StackFit.passthrough,
          children: [
            buildField(overflows),
            if (overflows || pickedPrefix != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: leftInset,
                      right: rightInset,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: pickedPrefix == null
                          ? Text(
                              label!,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: valueStyle.copyWith(color: textColor),
                            )
                          : Text.rich(
                              labelSpan(
                                onChanged == null ? t.disabled : t.secondary,
                                textColor,
                              ),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The text field's own inset before its value.
  static const _fieldTextInset = 4.0;

  /// The arrow's slot at the right end ([InputDecoration.suffixIconConstraints]).
  static const _arrowSlotWidth = 36.0;

  /// The arrow button's 4 px at each side and the decorator's 4 px before it.
  static const _arrowMargins = 12.0;
}
