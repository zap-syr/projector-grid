import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';
import 'focus_clear_of_fade.dart';
import 'focus_ring.dart';

/// Keeps a key from pressing a control in [child] that nobody sees, on a page
/// that scrolls inside a [FocusClearOfFade]: the first Enter or Space on a
/// control out of sight only brings it back. When the row with the keyboard
/// focus moves to another place among [rows], the page follows it.
///
/// Repeats of a held key are left to the controls (see [OncePerPress]).
class FocusInSight extends StatefulWidget {
  const FocusInSight({super.key, required this.rows, required this.child});

  /// The keys of the rows in [child] that come, go and move, in order.
  final List<Key> rows;
  final Widget child;

  @override
  State<FocusInSight> createState() => _FocusInSightState();
}

class _FocusInSightState extends State<FocusInSight> {
  final _node = FocusNode(
    debugLabel: 'focus in sight',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void didUpdateWidget(FocusInSight old) {
    super.didUpdateWidget(old);
    // Where the row is now is known only after the layout.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_node.hasFocus || !FocusRing.keyboardDriven) return;
      final focused = FocusManager.instance.primaryFocus!.context!;
      final row = _rowOf(focused);
      if (row != null && old.rows.indexOf(row) != widget.rows.indexOf(row)) {
        _bringBack(focused);
      }
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  Key? _rowOf(BuildContext focused) {
    Key? row;
    focused.visitAncestorElements((e) {
      if (widget.rows.contains(e.widget.key)) row = e.widget.key;
      return row == null && e != context;
    });
    return row;
  }

  static bool _inSight(BuildContext focused) {
    final control = focused.findRenderObject()! as RenderBox;
    final view =
        Scrollable.of(focused).context.findRenderObject()! as RenderBox;
    final top = control.localToGlobal(Offset.zero, ancestor: view).dy;
    return top >= 0 && top + control.size.height <= view.size.height;
  }

  static void _bringBack(BuildContext focused) {
    final page = focused.findAncestorWidgetOfExactType<FocusClearOfFade>()!;
    scrollClearOfFade(focused, margin: page.margin, snapToTop: page.snapToTop);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        !ActivationKeyGuard.activationKeys.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus!.context!;
    if (_inSight(focused)) return KeyEventResult.ignored;
    _bringBack(focused);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    includeSemantics: false,
    onKeyEvent: _onKey,
    child: widget.child,
  );
}
