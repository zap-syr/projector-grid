import 'package:material_ui/material_ui.dart';

import 'focus_ring.dart';

/// A plain checkbox with the shared keyboard focus look: the [FocusRing]
/// (2 px `primary`, radius 8) just inside its 24 px box, only while the
/// keyboard moves focus, the same look as a list's `SelectionCheckbox`.
///
/// Unlike that one it keeps Material's behaviour: Space toggles, Enter does
/// not, and the hover and press halos stay. Only the focus tint is off, so
/// the ring is the one focus look. One Tab stop; the wrapper takes no focus
/// of its own and lays nothing out.
class AppCheckbox extends StatefulWidget {
  const AppCheckbox({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// The focused overlay transparent; hovered and pressed fall through to the
  /// theme's own halos.
  static final WidgetStateProperty<Color?> overlayColor =
      WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.focused) &&
                !states.contains(WidgetState.hovered) &&
                !states.contains(WidgetState.pressed)
            ? Colors.transparent
            : null,
      );

  @override
  State<AppCheckbox> createState() => _AppCheckboxState();
}

class _AppCheckboxState extends State<AppCheckbox> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final onChanged = widget.onChanged;
    return FocusRing(
      focused: _focused,
      radius: 8,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (f) => setState(() => _focused = f),
        child: Checkbox(
          value: widget.value,
          onChanged: onChanged == null ? null : (v) => onChanged(v!),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(
            horizontal: VisualDensity.minimumDensity,
            vertical: VisualDensity.minimumDensity,
          ),
          overlayColor: AppCheckbox.overlayColor,
        ),
      ),
    );
  }
}
