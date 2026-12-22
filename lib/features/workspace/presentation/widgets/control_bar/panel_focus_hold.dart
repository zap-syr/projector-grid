import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../common/ring_focus.dart';
import 'answer_guard.dart';

/// Keeps the keyboard at a panel item when the control of it that has the focus
/// turns off or is built anew: the item itself takes it, sends nothing and does
/// nothing on Enter or Space, and Tab goes on from there. The focus would else
/// go back to what had it before, such as another item's button or the card's
/// fold chevron, where the next press of the same key would act.
class PanelFocusHold extends StatefulWidget {
  const PanelFocusHold({super.key, required this.change, required this.child});

  /// What can, from outside the item, turn one of its controls off or build it
  /// anew, compared by value. A pick made in the item's own list is not such a
  /// change: the list then keeps the focus itself.
  final Object change;
  final Widget child;

  @override
  State<PanelFocusHold> createState() => _PanelFocusHoldState();
}

class _PanelFocusHoldState extends State<PanelFocusHold> {
  final _node = FocusNode(debugLabel: 'panel item', skipTraversal: true);

  @override
  void didUpdateWidget(PanelFocusHold old) {
    super.didUpdateWidget(old);
    if (old.change == widget.change || !_node.hasFocus) return;
    // Read before the controls are rebuilt.
    final had = FocusManager.instance.primaryFocus;
    if (had == null) return;
    // After every callback of this frame: a dropdown built anew with its list
    // open focuses its new field in one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted || (had.parent != null && had.canRequestFocus)) return;
        // A key still down must not press what takes the focus later.
        swallowHeldAnswerKeys();
        _node.requestFocus();
      });
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RingFocus(
    radius: 8,
    ownFocusOnly: true,
    child: Focus(focusNode: _node, child: widget.child),
  );
}
