import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
///
/// Around a list, give its [rows]: a row that goes is held like a control that
/// turns off, and Tab goes on from the place it had.
class FocusHold extends StatefulWidget {
  const FocusHold({
    super.key,
    required this.change,
    required this.radius,
    this.distance = 2,
    this.horizontalOutset = 0,
    this.rows,
    required this.child,
  });

  /// What can, from outside, turn a control of [child] off or build it anew,
  /// compared by value. A pick made in a list of [child] is not such a change:
  /// the list then keeps the focus itself.
  ///
  /// With [rows] any rebuild can take a control away, so this is only which
  /// view of the list is shown: with another one the lost place is forgotten.
  final Object change;

  /// The ring drawn while the focus is held, see [RingFocus]. Around a single
  /// button these are the values of the button's own ring, so it stays where
  /// it was. A null [radius] draws none.
  final double? radius;
  final double distance;
  final double horizontalOutset;

  /// The keys of the list's rows in order, each with one control in it. While
  /// the focus is held, Tab goes to the row now at the lost row's place, else
  /// to the one above; Shift+Tab to the one above. Past the rows, and for a
  /// control that was in none, they go on in the order the controls had.
  final List<Key>? rows;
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

/// Where a lost control was: its row, if it had one, among [rows], and the
/// controls [before] and [after] it.
typedef _Place = ({
  Key? row,
  List<Key> rows,
  List<FocusNode> before,
  List<FocusNode> after,
});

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

  /// The place of the control that is owed, and of the one held for.
  _Place? _owedPlace;
  _Place? _place;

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
    if (old.change != widget.change) {
      _place = null;
      _owedPlace = null;
    } else if (widget.rows == null) {
      return;
    }
    // Read before the controls are rebuilt.
    final had = _mine;
    // Where the pointer put the focus and no key has been used since, the
    // focus is left to go back where it was.
    if (had == null ||
        had == _node ||
        _byPointer && !FocusRing.keyboardDriven) {
      return;
    }
    // A control that is owed is gone already: only its place then is known.
    final place = had == _owed ? _owedPlace : _placeOf(had, old.rows);
    // After every callback of this frame: a dropdown built anew with its list
    // open focuses its new field in one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted || _usable(had)) return;
        _owe(had);
        _owedPlace = place;
        _takeOver();
      });
    });
  }

  /// The controls in [child] in the order they are built, each with the one of
  /// [rows] it is in.
  /// [had] counts also where Tab does not reach it: far outside a lazy list.
  List<({FocusNode node, Key? row})> _controls(
    List<Key> rows, {
    FocusNode? had,
  }) {
    final nodes = {
      for (final n in _node.traversalDescendants) n.context: n,
      had?.context: ?had,
    };
    final keys = rows.toSet();
    final found = <({FocusNode node, Key? row})>[];
    void visit(Element element, Key? row) {
      final key = element.widget.key;
      final inRow = keys.contains(key) ? key : row;
      if (nodes[element] case final node?) found.add((node: node, row: inRow));
      element.visitChildren((child) => visit(child, inRow));
    }

    (context as Element).visitChildren((child) => visit(child, null));
    return found;
  }

  _Place? _placeOf(FocusNode node, List<Key>? rows) {
    if (rows == null) return null;
    final all = _controls(rows, had: node);
    final at = all.indexWhere((c) => c.node == node);
    if (at < 0) return null;
    return (
      row: all[at].row,
      rows: rows,
      before: [for (final c in all.take(at)) c.node],
      after: [for (final c in all.skip(at + 1)) c.node],
    );
  }

  /// Where the row lost at [place] would be among [rows] now.
  int _indexNow(_Place place, List<Key> rows) {
    final back = rows.indexOf(place.row!);
    if (back >= 0) return back;
    for (var i = place.rows.indexOf(place.row!) - 1; i >= 0; i--) {
      final above = rows.indexOf(place.rows[i]);
      if (above >= 0) return above + 1;
    }
    return 0;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final place = _place;
    final rows = widget.rows;
    if (place == null || rows == null || !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final back = const SingleActivator(
      LogicalKeyboardKey.tab,
      shift: true,
    ).accepts(event, keyboard);
    if (!back &&
        !const SingleActivator(LogicalKeyboardKey.tab)
            .accepts(event, keyboard)) {
      return KeyEventResult.ignored;
    }
    final now = _controls(rows);
    final next = _nextFrom(place, rows, now, back: back);
    if (next != null) {
      next.requestFocus();
    } else if (back || now.isEmpty) {
      return KeyEventResult.ignored;
    } else {
      // Nothing is left after the place in here: go on as from the last
      // control.
      now.last.node
        ..requestFocus()
        ..nextFocus();
    }
    return KeyEventResult.handled;
  }

  FocusNode? _nextFrom(
    _Place place,
    List<Key> rows,
    List<({FocusNode node, Key? row})> now, {
    required bool back,
  }) {
    if (place.row != null) {
      final inRow = {for (final c in now) c.row: c.node};
      final at = _indexNow(place, rows);
      for (final row in [
        if (!back) ...rows.skip(at),
        ...rows.take(at).toList().reversed,
      ]) {
        // A lazy list may not have built it.
        if (inRow[row] case final node?) return node;
      }
    }
    return (back ? place.before.reversed : place.after)
        .where(_usable)
        .firstOrNull;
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
    if (primary != _node && (_node.hasFocus || _isInView(primary))) {
      _place = null;
    }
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
    _place = _owedPlace;
    _node.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final hold = Focus(
      focusNode: _node,
      onKeyEvent: _onKey,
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
    );
    return switch (widget.radius) {
      null => hold,
      final radius => RingFocus(
        radius: radius,
        distance: widget.distance,
        horizontalOutset: widget.horizontalOutset,
        ownFocusOnly: true,
        child: hold,
      ),
    };
  }
}
