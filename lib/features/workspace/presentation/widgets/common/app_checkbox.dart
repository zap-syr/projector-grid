import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';
import 'focus_ring.dart';
import 'ring_focus.dart';

/// A plain checkbox with the shared keyboard focus look: the [FocusRing]
/// (2 px `primary`, radius 8) just inside its 24 px box, only while the
/// keyboard moves focus, the same look as a list's `SelectionCheckbox`.
///
/// Unlike that one it keeps Material's behaviour: Space and Enter toggle (a
/// held key once per press) and the hover and press halos stay. Only the focus tint is off, so
/// the ring is the one focus look. One Tab stop; the wrapper takes no focus
/// of its own and lays nothing out.
class AppCheckbox extends StatefulWidget {
  const AppCheckbox({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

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
        // A held Space or Enter toggles once per press.
        onKeyEvent: ActivationKeyGuard.dropRepeats,
        onFocusChange: (f) => setState(() => _focused = f),
        child: Checkbox(
          value: widget.value,
          onChanged: onChanged == null ? null : (v) => onChanged(v!),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: const VisualDensity(
            horizontal: VisualDensity.minimumDensity,
            vertical: VisualDensity.minimumDensity,
          ),
          overlayColor: RingFocus.focusOverlayOff(),
        ),
      ),
    );
  }
}
