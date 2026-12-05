import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The Tab order of a selectable list: the widgets' own order (header
/// checkbox, arrow, then each row's controls, see `FocusTraversalOrder`), not
/// the order of their positions on screen, where a scrolled row sorts above
/// the header and a row below the fold among the dialog's own controls.
///
/// A click in the list leaves the focus on [SelectionListScope]'s own node,
/// which is no stop of the order: from there the first Tab or Shift+Tab goes
/// by position, as it always did, and lands on a real stop.
class SelectionTraversalPolicy extends OrderedTraversalPolicy {
  final _byPosition = ReadingOrderTraversalPolicy();

  @override
  bool next(FocusNode currentNode) => currentNode.skipTraversal
      ? _byPosition.next(currentNode)
      : super.next(currentNode);

  @override
  bool previous(FocusNode currentNode) => currentNode.skipTraversal
      ? _byPosition.previous(currentNode)
      : super.previous(currentNode);
}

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

  /// The list's own focus node, for a control inside it that lets go of the
  /// focus (the header menu after a mouse pick): the focus goes back to the
  /// list, where Ctrl+A works and Escape reaches the dialog, with no ring.
  static FocusNode? focusNodeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ListFocusNode>()?.node;

  @override
  State<SelectionListScope> createState() => _SelectionListScopeState();
}

class _ListFocusNode extends InheritedWidget {
  const _ListFocusNode({required this.node, required super.child});

  final FocusNode node;

  @override
  bool updateShouldNotify(_ListFocusNode old) => old.node != node;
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
      // A press in the list takes the focus off whatever control had it (a
      // row checkbox reached by Tab: Space would toggle that row, not the one
      // just clicked, and its ring would stay), unless the press lands on a
      // control that takes the focus itself, which then keeps it.
      onPointerDown: (_) {
        final before = FocusManager.instance.primaryFocus;
        scheduleMicrotask(() {
          if (mounted && FocusManager.instance.primaryFocus == before) {
            _focus.requestFocus();
          }
        });
      },
      child: _ListFocusNode(
        node: _focus,
        child: Focus(
          focusNode: _focus,
          onKeyEvent: _onKey,
          child: widget.child,
        ),
      ),
    );
  }
}
