import 'package:material_ui/material_ui.dart';

import '../common/focus_ring.dart';
import '../common/ring_focus.dart';

/// The Retry button of the Brightness footers. It always keeps its place, and
/// it never lets the keyboard focus fall on a control that writes to the
/// projector: when it goes away while it has the focus, the focus moves to
/// [fallbackFocus] (the dialog itself, nothing focused in it), so a further
/// Enter or Space does nothing.
class RetrySlot extends StatefulWidget {
  const RetrySlot({
    super.key,
    required this.label,
    required this.visible,
    required this.onPressed,
    required this.fallbackFocus,
    this.sending = false,
  });

  final String label;

  /// Whether a Retry is on offer.
  final bool visible;

  final VoidCallback onPressed;

  /// Where the focus goes when the button goes away under it.
  final FocusNode fallbackFocus;

  /// A send is on the wire: the button is hidden unless it has the keyboard
  /// focus (it is not pressed again meanwhile, that is [onPressed]'s to
  /// ignore), so a keyboard user never sees it vanish under the key. It comes
  /// back through [visible] when something fails again.
  final bool sending;

  @override
  State<RetrySlot> createState() => _RetrySlotState();
}

class _RetrySlotState extends State<RetrySlot> {
  final _focus = FocusNode(debugLabel: 'Retry');
  late bool _shown;

  // Keyboard focus only: a click also focuses the button, and that user is
  // watching the footer line, not the key.
  bool get _keyboardFocused => _focus.hasFocus && FocusRing.keyboardDriven;

  bool _showing(RetrySlot w) => w.sending ? _keyboardFocused : w.visible;

  // Keeps the pointer-press state current while this slot is on screen.
  static void _noop() {}

  @override
  void initState() {
    super.initState();
    FocusRing.listen(_noop);
    _shown = _showing(widget);
  }

  @override
  void didUpdateWidget(RetrySlot old) {
    super.didUpdateWidget(old);
    final shown = _showing(widget);
    // Asked for before the rebuild takes the button out of the focus tree,
    // which would otherwise hand the focus to the control before it.
    if (_shown && !shown && _focus.hasFocus) {
      widget.fallbackFocus.requestFocus();
    }
    _shown = shown;
  }

  @override
  void dispose() {
    FocusRing.unlisten(_noop);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _showing(widget);
    return ExcludeFocus(
      excluding: !shown,
      child: Visibility(
        visible: shown,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: RingFocus(
          radius: RingFocus.buttonRadius,
          child: TextButton(
            focusNode: _focus,
            style: RingFocus.style(),
            onPressed: widget.onPressed,
            child: Text(widget.label),
          ),
        ),
      ),
    );
  }
}
