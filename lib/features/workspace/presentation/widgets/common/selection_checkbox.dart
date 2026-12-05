import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';

/// The side of the box a list's checkbox takes: the 18 px mark and 3 px
/// around it, so a row checkbox at 6 px from the column edge draws its mark
/// 9 px in, as the mockup does.
const double kSelectionCheckboxSize = 24;

/// The checkbox of a list row and of its header, for Network Setup's table
/// and Discover's results.
///
/// No ink and no highlight of its own (the row's hover covers the row), only
/// a keyboard focus ring. A click or Space calls [onTap] with whether Shift
/// is down, so a row can extend a range; Shift+Space does the same, which a
/// plain checkbox would not take as its own key. A held Space acts once.
/// A null [onTap] is a disabled box.
class SelectionCheckbox extends StatelessWidget {
  const SelectionCheckbox({
    super.key,
    required this.value,
    required this.onTap,
    this.tristate = false,
  });

  /// True ticked, false empty, null the dash (needs [tristate]).
  final bool? value;
  final bool tristate;
  final void Function(bool range)? onTap;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.space &&
        event is KeyDownEvent &&
        HardwareKeyboard.instance.isShiftPressed) {
      onTap?.call(true);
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
      child: Checkbox(
        value: value,
        tristate: tristate,
        onChanged: onTap == null
            ? null
            : (_) => onTap(HardwareKeyboard.instance.isShiftPressed),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
        overlayColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) ? null : Colors.transparent,
        ),
      ),
    );
  }
}
