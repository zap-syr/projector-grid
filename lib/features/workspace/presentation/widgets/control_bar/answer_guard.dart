import 'dart:async';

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

/// For the double-click interval after a question is answered, takes every
/// pointer press: the second click of a double click on the answering button
/// would otherwise fall through the closing barrier onto what is under the
/// dialog (the canvas, a dropdown). Held by the overlay, so the timer goes
/// with the window.
void absorbClicksAfterAnswer(BuildContext context) {
  final overlay = Navigator.of(context, rootNavigator: true).overlay;
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned.fill(
      child: _ClickAbsorber(
        onDone: () {
          entry.remove();
          entry.dispose();
        },
      ),
    ),
  );
  overlay.insert(entry);
}

class _ClickAbsorber extends StatefulWidget {
  const _ClickAbsorber({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_ClickAbsorber> createState() => _ClickAbsorberState();
}

class _ClickAbsorberState extends State<_ClickAbsorber> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(kDesktopDoubleClickInterval, widget.onDone);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Listener(
    behavior: HitTestBehavior.opaque,
    child: SizedBox.expand(),
  );
}
