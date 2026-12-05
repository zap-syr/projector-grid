import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';

/// The side of the box a list's checkbox takes: the 18 px mark and 3 px
/// around it, so a row checkbox at 6 px from the column edge draws its mark
/// 9 px in, as the mockup does.
const double kSelectionCheckboxSize = 24;

/// A click, Space or Enter on a row's checkbox. [range] is Shift held;
/// [byKey] is true for the keyboard, so a list can tell the second click of a
/// double click (pointer only) from two presses of Space.
typedef RowTapCallback = void Function(bool range, {bool byKey});

/// The checkbox of a list row and of its header, for Network Setup's table
/// and Discover's results.
///
/// No ink and no highlight of its own (the row's hover covers the row), only
/// a keyboard focus ring: 2 px primary, radius 8, around the 24 px box and
/// only while the keyboard is in use, the one look of the whole column. The
/// header draws the ring itself around its own part, so it passes
/// [focusRing] false. A click calls [onTap] with whether Shift is down, so a
/// row can extend a range; Space and Enter do the same with `byKey`, and
/// Shift+Space too, which a plain checkbox would not take as its own key. A
/// held key acts once. A null [onTap] is a disabled box.
class SelectionCheckbox extends StatefulWidget {
  const SelectionCheckbox({
    super.key,
    required this.value,
    required this.onTap,
    this.tristate = false,
    this.focusRing = true,
    this.onFocusChange,
  });

  /// True ticked, false empty, null the dash (needs [tristate]).
  final bool? value;
  final bool tristate;
  final RowTapCallback? onTap;
  final bool focusRing;

  /// The focus entered or left the box.
  final ValueChanged<bool>? onFocusChange;

  @override
  State<SelectionCheckbox> createState() => _SelectionCheckboxState();
}

class _SelectionCheckboxState extends State<SelectionCheckbox> {
  static final _activation = {
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  var _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final onTap = widget.onTap;
    if (onTap != null &&
        event is KeyDownEvent &&
        _activation.contains(event.logicalKey)) {
      onTap(HardwareKeyboard.instance.isShiftPressed, byKey: true);
      return KeyEventResult.handled;
    }
    return ActivationKeyGuard.dropRepeats(node, event);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    final cs = Theme.of(context).colorScheme;
    final keyboard =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    // Always a DecoratedBox, empty without a ring: a wrapper that comes and
    // goes would rebuild the checkbox and throw its focus away.
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: widget.focusRing && _focused && keyboard
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.primary, width: 2),
            )
          : const BoxDecoration(),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        onFocusChange: (f) {
          if (widget.focusRing) setState(() => _focused = f);
          widget.onFocusChange?.call(f);
        },
        child: Checkbox(
          value: widget.value,
          tristate: widget.tristate,
          onChanged: onTap == null
              ? null
              : (_) => onTap(HardwareKeyboard.instance.isShiftPressed),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
          // No Material disc: the ring above is the focus look.
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
    );
  }
}
