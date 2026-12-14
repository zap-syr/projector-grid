import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network_setup/press_lock.dart';

/// The keys that answer a question or press what has the focus.
final _answerKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.escape,
};

/// The answer keys that were down when the last question was answered and
/// still are.
final Set<LogicalKeyboardKey> _heldAnswerKeys = {};

/// Notes the Enter, Space or Esc that is down right now. Call it the moment a
/// question has been answered: the focus goes back to the control bar button
/// (or the canvas) that opened it, and a repeat of the answering key would
/// press that button again or, for Esc, leave Alignment mode. Until the key is
/// let go [dropHeldAnswerKeyRepeats] drops its repeats; a new press passes.
void swallowHeldAnswerKeys() {
  _heldAnswerKeys
    ..clear()
    ..addAll(
      HardwareKeyboard.instance.logicalKeysPressed.intersection(_answerKeys),
    );
}

/// The `onKeyEvent` of a `Focus` that owns the focus after a question closes
/// (the control bar, the canvas), below the shortcuts that would act on a
/// repeat.
KeyEventResult dropHeldAnswerKeyRepeats(FocusNode node, KeyEvent event) {
  final key = event.logicalKey;
  if (!_heldAnswerKeys.contains(key)) return KeyEventResult.ignored;
  // A new press (or a release that was never seen) ends the hold.
  if (event is! KeyRepeatEvent ||
      !HardwareKeyboard.instance.isLogicalKeyPressed(key)) {
    _heldAnswerKeys.remove(key);
    return KeyEventResult.ignored;
  }
  return KeyEventResult.handled;
}

/// Follows what answers a question while it is open: whether the last thing
/// the operator did was press a pointer button or a key. A click on a button
/// or the barrier can be the first half of a double click, which the second
/// half must not carry onto what is under the dialog; a key answer has no
/// second half. Call [dispose] once the question has closed.
class AnswerInput {
  AnswerInput() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _byPointer = false;

  /// True when a pointer press, not a key press, came last.
  bool get byPointer => _byPointer;

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _byPointer = true;
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) _byPointer = false;
    // Only watching: the key still goes to the focused widget.
    return false;
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
  }
}

/// The entry of the click absorber that is running, if any.
OverlayEntry? _absorber;

/// For the double-click interval after a question was answered with the
/// pointer, takes the pointer presses (and only those: wheel, hover and moves
/// go on to what is under the pointer): the second click of a double click on
/// the answering button would otherwise fall through the closing barrier onto
/// what is under the dialog (the canvas, a dropdown). A new press is claimed
/// in the gesture arena, so the buttons, fields and canvas under it see it
/// cancelled. It stands back while another route is open, so a question
/// opened inside the interval takes its clicks. The entry holds the timer, so
/// it goes with the window.
void absorbClicksAfterAnswer(BuildContext context) {
  final overlay = Navigator.of(context, rootNavigator: true).overlay;
  if (overlay == null) return;
  _endAbsorber();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _ClickAbsorber(
      onDone: () {
        if (identical(_absorber, entry)) _absorber = null;
        entry.remove();
        entry.dispose();
      },
    ),
  );
  _absorber = entry;
  overlay.insert(entry);
}

void _endAbsorber() {
  final running = _absorber;
  _absorber = null;
  if (running == null) return;
  running.remove();
  running.dispose();
}

/// A member of the gesture arena that wins every press it is added to.
class _ArenaWinner implements GestureArenaMember {
  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {}
}

class _ClickAbsorber extends StatefulWidget {
  const _ClickAbsorber({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_ClickAbsorber> createState() => _ClickAbsorberState();
}

class _ClickAbsorberState extends State<_ClickAbsorber> {
  final _winner = _ArenaWinner();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(kDesktopDoubleClickInterval, widget.onDone);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _timer?.cancel();
    super.dispose();
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    // Another route (a question of its own) owns the clicks now.
    if (Navigator.maybeOf(context)?.canPop() ?? false) return;
    GestureBinding.instance.gestureArena
        .add(event.pointer, _winner)
        .resolve(GestureDisposition.accepted);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
