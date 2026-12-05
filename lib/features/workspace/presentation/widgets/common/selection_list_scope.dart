import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Makes Ctrl+A (Cmd+A on macOS) select every row that can be ticked while
/// the list has the focus. A click anywhere in the list gives it the focus,
/// so the shortcut works after clicking a row, which has no focus of its own.
///
/// The app's own Ctrl+A (select all projectors) lives on the workspace
/// behind the dialog and never reaches a list in a dialog, so this is the
/// list's own.
class SelectionListScope extends StatefulWidget {
  const SelectionListScope({
    super.key,
    required this.onSelectAll,
    required this.child,
  });

  final VoidCallback onSelectAll;
  final Widget child;

  @override
  State<SelectionListScope> createState() => _SelectionListScopeState();
}

class _SelectionListScopeState extends State<SelectionListScope> {
  final _focus = FocusNode(
    debugLabel: 'selection list',
    skipTraversal: true,
    descendantsAreTraversable: true,
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.keyA || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final hw = HardwareKeyboard.instance;
    if (mac ? !hw.isMetaPressed : !hw.isControlPressed) {
      return KeyEventResult.ignored;
    }
    widget.onSelectAll();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      // A pointer-down that lands on a control with its own focus (a
      // checkbox, the pencil) lets that win; anything else puts the focus
      // here, after the control's own request.
      onPointerDown: (_) {
        if (!_focus.hasFocus) _focus.requestFocus();
      },
      child: Focus(focusNode: _focus, onKeyEvent: _onKey, child: widget.child),
    );
  }
}
