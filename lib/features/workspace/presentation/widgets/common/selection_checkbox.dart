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
/// a keyboard focus ring: the Material disc, or none when [focusDisc] is
/// false and the owner draws the ring itself. A click calls [onTap] with
/// whether Shift is down, so a row can extend a range; Space and Enter do the
/// same with `byKey`, and Shift+Space too, which a plain checkbox would not
/// take as its own key. A held key acts once. A null [onTap] is a disabled
/// box.
class SelectionCheckbox extends StatelessWidget {
  const SelectionCheckbox({
    super.key,
    required this.value,
    required this.onTap,
    this.tristate = false,
    this.focusDisc = true,
    this.onFocusChange,
  });

  /// True ticked, false empty, null the dash (needs [tristate]).
  final bool? value;
  final bool tristate;
  final RowTapCallback? onTap;
  final bool focusDisc;

  /// The focus entered or left the box.
  final ValueChanged<bool>? onFocusChange;

  static final _activation = {
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final onTap = this.onTap;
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
    final onTap = this.onTap;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      onFocusChange: onFocusChange,
      child: Checkbox(
        value: value,
        tristate: tristate,
        onChanged: onTap == null
            ? null
            : (_) => onTap(HardwareKeyboard.instance.isShiftPressed),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused) && focusDisc
              ? null
              : Colors.transparent,
        ),
      ),
    );
  }
}
