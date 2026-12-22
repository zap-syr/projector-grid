import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../common/app_dropdown.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import 'answer_guard.dart';
import 'control_bar_parts.dart' show commandButtonRadius;

/// Keeps the keyboard at a panel item when the control of it that has the focus
/// turns off or is built anew: the item itself takes it, sends nothing and does
/// nothing on Enter or Space, and Tab goes on from there. The focus would else
/// go back to what had it before, such as another item's button or the card's
/// fold chevron, where the next press of the same key would act.
///
/// The control may turn off while a question or a menu lies over the panel and
/// has the focus; the item then takes over when the focus comes back to the
/// view. A list or a field the pointer went to, with no key used since, is
/// only a visit: the focus goes back to what had it before, such as the canvas.
class PanelFocusHold extends StatefulWidget {
  const PanelFocusHold({
    super.key,
    required this.change,
    required this.pill,
    required this.child,
  });

  /// What can, from outside the item, turn one of its controls off or build it
  /// anew, compared by value. A pick made in the item's own list is not such a
  /// change: the list then keeps the focus itself.
  final Object change;

  /// The control is one button, so the ring around the item is the button's
  /// own; else it frames the rows, with room at both ends.
  final bool pill;
  final Widget child;

  /// Where a focus that [opener] gave away goes back to: [opener] while it
  /// takes it, else the panel item it is in, else nothing.
  static FocusNode? returnTarget(FocusNode opener) {
    if (opener.parent == null) return null;
    if (opener.canRequestFocus) return opener;
    return opener.context
        ?.findAncestorStateOfType<_PanelFocusHoldState>()
        ?._node;
  }

  @override
  State<PanelFocusHold> createState() => _PanelFocusHoldState();
}

class _PanelFocusHoldState extends State<PanelFocusHold>
    with WidgetsBindingObserver {
  final _node = FocusNode(debugLabel: 'panel item', skipTraversal: true);

  /// The control of this item the keyboard is on, or comes back to once what
  /// lies over the view is closed.
  FocusNode? _mine;

  /// The pointer put the focus there.
  bool _byPointer = false;

  /// A control that turned off or went, still to be taken over.
  FocusNode? _owed;

  /// What lay over the view meanwhile was a dropdown's list.
  bool _behindList = false;

  /// Where the pointer last went down since the control was owed.
  Offset? _pressed;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusMoved);
    WidgetsBinding.instance.addObserver(this);
  }

  /// The framework parks the focus on the root while the app is inactive and
  /// gives it back only to a node that still takes it: after a control went
  /// off meanwhile, nothing would have the keyboard.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // After the framework's own restore, which takes a microtask too.
    scheduleMicrotask(() {
      final manager = FocusManager.instance;
      if (!mounted ||
          _owed == null ||
          manager.primaryFocus != manager.rootScope) {
        return;
      }
      _owe(null);
      _claim();
    });
  }

  @override
  void didUpdateWidget(PanelFocusHold old) {
    super.didUpdateWidget(old);
    if (old.change == widget.change) return;
    // Read before the controls are rebuilt.
    final had = _mine;
    // Where the pointer put the focus and no key has been used since, the
    // focus is left to go back where it was.
    if (had == null || _byPointer && !FocusRing.keyboardDriven) return;
    // After every callback of this frame: a dropdown built anew with its list
    // open focuses its new field in one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted || _usable(had)) return;
        _owe(had);
        _takeOver();
      });
    });
  }

  @override
  void dispose() {
    _owe(null);
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_onFocusMoved);
    _node.dispose();
    super.dispose();
  }

  void _owe(FocusNode? node) {
    final router = GestureBinding.instance.pointerRouter;
    if (_owed != null) router.removeGlobalRoute(_onPointer);
    if (node != null) router.addGlobalRoute(_onPointer);
    _owed = node;
    _behindList = false;
    _pressed = null;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _pressed = event.position;
  }

  void _onFocusMoved() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return;
    if (_node.hasFocus) {
      _mine = primary;
      _byPointer = !FocusRing.keyboardDriven;
    } else if (_isInView(primary)) {
      _mine = null;
    }
    _takeOver();
  }

  /// Whether [node] is a place in the view itself, not in a question or a menu
  /// that lies over it and gives the focus back when it closes.
  bool _isInView(FocusNode node) {
    final view = _node.enclosingScope;
    return node == view ||
        node is! FocusScopeNode &&
            node.enclosingScope == view &&
            !AppDropdown.holdsOpenList(node);
  }

  static bool _usable(FocusNode node) =>
      node.parent != null && node.canRequestFocus;

  void _takeOver() {
    final owed = _owed;
    final primary = FocusManager.instance.primaryFocus;
    if (owed == null || primary == null) return;
    if (!_isInView(primary)) {
      if (AppDropdown.holdsOpenList(primary)) _behindList = true;
      return;
    }
    // Where the user went stays: a key that closed a list leaves the focus on
    // that list's own dropdown, and a press on what has the focus chose it.
    final chosen = FocusRing.keyboardDriven
        ? _behindList
        : _pressed != null && primary.rect.contains(_pressed!);
    _owe(null);
    // A control that is on again gets the focus back by itself.
    if (chosen || _usable(owed)) return;
    _claim();
  }

  void _claim() {
    // A key still down must not press what takes the focus later.
    swallowHeldAnswerKeys();
    _node.requestFocus();
  }

  @override
  Widget build(BuildContext context) => RingFocus(
    radius: widget.pill ? commandButtonRadius : 8,
    horizontalOutset: widget.pill ? 0 : 3,
    ownFocusOnly: true,
    child: Focus(focusNode: _node, child: widget.child),
  );
}
