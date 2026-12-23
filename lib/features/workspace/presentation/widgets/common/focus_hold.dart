import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../control_bar/answer_guard.dart';
import 'app_dropdown.dart';
import 'focus_ring.dart';
import 'ring_focus.dart';

/// Keeps the keyboard in place when something outside turns off, or builds
/// anew, the control inside [child] that has the focus: this widget takes the
/// focus itself, does nothing on Enter or Space, and Tab goes on from there.
/// The focus would else go back to what had it before, such as another button,
/// where the next press of the same key would act.
///
/// [child] is one control, or a row of controls that belong together. Once the
/// control is on again the focus stays here and a key still does nothing; the
/// next Tab goes into [child].
///
/// The control may turn off while a question or a menu lies over the view and
/// has the focus; this widget then takes over when the focus comes back to the
/// view. A list or a field the pointer went to, with no key used since, is
/// only a visit: the focus goes back to what had it before, such as the canvas.
class FocusHold extends StatefulWidget {
  const FocusHold({
    super.key,
    required this.change,
    required this.radius,
    this.distance = 2,
    this.horizontalOutset = 0,
    required this.child,
  });

  /// What can, from outside, turn a control of [child] off or build it anew,
  /// compared by value. A pick made in a list of [child] is not such a change:
  /// the list then keeps the focus itself.
  final Object change;

  /// The ring drawn while the focus is held, see [RingFocus]. Around a single
  /// button these are the values of the button's own ring, so it stays where
  /// it was.
  final double radius;
  final double distance;
  final double horizontalOutset;
  final Widget child;

  /// Where a focus that [opener] gave away goes back to: [opener] while it
  /// takes it, else the hold around it, else nothing (also when that one is
  /// out of sight, on another tab).
  static FocusNode? returnTarget(FocusNode opener) {
    if (opener.parent == null) return null;
    if (opener.canRequestFocus) return opener;
    final hold = opener.context
        ?.findAncestorStateOfType<_FocusHoldState>()
        ?._node;
    return hold != null && hold.canRequestFocus ? hold : null;
  }

  @override
  State<FocusHold> createState() => _FocusHoldState();
}

class _FocusHoldState extends State<FocusHold> with WidgetsBindingObserver {
  final _node = FocusNode(debugLabel: 'focus hold', skipTraversal: true);

  /// The control in here the keyboard is on, or comes back to once what lies
  /// over the view is closed.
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
  void didUpdateWidget(FocusHold old) {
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
    radius: widget.radius,
    distance: widget.distance,
    horizontalOutset: widget.horizontalOutset,
    ownFocusOnly: true,
    child: Focus(
      focusNode: _node,
      // A screen reader meets the hold only while it has the focus: else it
      // would be a stop without a name around every control.
      includeSemantics: false,
      child: ListenableBuilder(
        listenable: _node,
        builder: (context, child) {
          final held = _node.hasPrimaryFocus ? true : null;
          return Semantics(focusable: held, focused: held, child: child);
        },
        child: widget.child,
      ),
    ),
  );
}
