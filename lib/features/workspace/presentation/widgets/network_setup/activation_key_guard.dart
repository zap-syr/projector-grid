import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps a held Enter or Space from pressing a button that takes the focus
/// while the key is still down: the Enter that pressed Review reaches
/// Configure N, and the one that pressed Configure N reaches Done when the run
/// ends. Such a key repeats (the platform's key repeat), and a repeat would
/// press the button before anyone has seen what it confirms or reports.
///
/// Put [onKeyEvent] on a `Focus` above the buttons, call [record] when the
/// focus is about to move to them, and [attach] / [detach] with the owner's
/// lifetime. Repeats of the activation keys are always dropped, and so is a
/// key-down of one that [record] saw held, until it has been let go. A new
/// press passes.
class ActivationKeyGuard {
  /// The keys that press a focused button.
  static final activationKeys = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
  };

  final Set<LogicalKeyboardKey> _held = {};

  /// Starts watching key-ups, so a key that was let go is armed again.
  void attach() => HardwareKeyboard.instance.addHandler(_onHardwareKey);

  void detach() => HardwareKeyboard.instance.removeHandler(_onHardwareKey);

  /// Notes the activation keys that are down now.
  void record() => _held.addAll(
    HardwareKeyboard.instance.logicalKeysPressed.intersection(activationKeys),
  );

  /// Notes that Escape is down: the press that closed a popover. Its repeats
  /// must not go on to close the dialog and drop what was typed; [escapeHeld]
  /// is true until the key is let go, and a new press passes.
  void recordEscape() {
    if (HardwareKeyboard.instance.isLogicalKeyPressed(
      LogicalKeyboardKey.escape,
    )) {
      _held.add(LogicalKeyboardKey.escape);
    }
  }

  bool get escapeHeld => _held.contains(LogicalKeyboardKey.escape);

  /// Whether an activation key that [record] saw is still down. For an action
  /// that can be reached without the key event (a text field's done action),
  /// where [onKeyEvent] cannot drop the repeats.
  bool get activationKeyHeld => _held.any(activationKeys.contains);

  bool _onHardwareKey(KeyEvent event) {
    if (event is KeyUpEvent) _held.remove(event.logicalKey);
    return false;
  }

  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    if (!activationKeys.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent ||
        (event is KeyDownEvent && _held.contains(event.logicalKey))) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Drops the repeats of an activation key and nothing else: for a control
  /// that is pressed with the key while it has the focus (a switch), where a
  /// held key must act once per press, not with every repeat. No state, so no
  /// [attach] is needed; put it on a `Focus` around the control.
  static KeyEventResult dropRepeats(FocusNode node, KeyEvent event) =>
      event is KeyRepeatEvent && activationKeys.contains(event.logicalKey)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;
}

/// [child] (a button, or a row of them) where a held Enter or Space presses
/// once, not with every key repeat. Takes no focus itself.
class OncePerPress extends StatelessWidget {
  const OncePerPress({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: ActivationKeyGuard.dropRepeats,
    child: child,
  );
}

/// [child] (a button) behind [guard]. Takes no focus itself.
class ActivationKeyGuarded extends StatelessWidget {
  const ActivationKeyGuarded({
    super.key,
    required this.guard,
    required this.child,
  });

  final ActivationKeyGuard guard;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: guard.onKeyEvent,
      child: child,
    );
  }
}
