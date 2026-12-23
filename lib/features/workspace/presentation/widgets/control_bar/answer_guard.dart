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
void absorbClicksAfterAnswer(BuildContext context) =>
    _absorbClicks(context, null);

/// The same for a menu row pressed at [at] (in the window), whose menu closes
/// under the pointer. Only the presses around that point are taken, where the
/// second click of a double click lands: a click elsewhere is a choice of its
/// own and ends the wait. They are taken over another route as well, so the
/// second click neither answers nor dismisses a dialog the row opened, and
/// they count as no click elsewhere: a name field or a popover the row opened
/// stays as it is ([keepOpenUnderGuard]).
void absorbSecondClick(BuildContext context, Offset at) =>
    _absorbClicks(context, at);

void _absorbClicks(BuildContext context, Offset? at) {
  final overlay = Navigator.of(context, rootNavigator: true).overlay;
  if (overlay == null) return;
  _endAbsorber();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _ClickAbsorber(
      at: at,
      onDone: () {
        // Another one has taken its place, and the entry with it.
        if (!identical(_absorber, entry)) return;
        _absorber = null;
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

_ClickAbsorberState? _running;

/// True while a press is being taken (see [absorbClicksAfterAnswer]). Handlers
/// that act on a raw press, before the gesture arena decides (a card selecting
/// itself on pan down), read it and do nothing: the press is the second half
/// of a double click, not a choice.
bool get clickGuardActive {
  final running = _running;
  return running != null && !running._done && running._takesPresses;
}

/// Keeps the popover of [controller], which has just opened, open through the
/// second click [absorbSecondClick] waits for: it is no click outside it.
void keepOpenUnderGuard(MenuController controller) =>
    _running?._keepOpen(controller);

/// A member of the gesture arena that wins every press it is added to.
class _ArenaWinner implements GestureArenaMember {
  @override
  void acceptGesture(int pointer) {}

  @override
  void rejectGesture(int pointer) {}
}

class _ClickAbsorber extends StatefulWidget {
  const _ClickAbsorber({required this.at, required this.onDone});

  /// Where the presses are taken; null takes them anywhere.
  final Offset? at;
  final VoidCallback onDone;

  /// How far from [at] a press still is the second click: half a menu row.
  static const double spotRadius = 18;

  @override
  State<_ClickAbsorber> createState() => _ClickAbsorberState();
}

class _ClickAbsorberState extends State<_ClickAbsorber> {
  final _winner = _ArenaWinner();
  Timer? _timer;

  /// The interval is over; the entry is on its way out.
  bool _done = false;

  /// Another route (a question of its own) owns the clicks now.
  bool get _routeOpen => Navigator.maybeOf(context)?.canPop() ?? false;

  /// The press being handled right now is around [_ClickAbsorber.at].
  bool _onSpot = false;

  bool get _takesPresses => widget.at == null ? !_routeOpen : _onSpot;

  /// The popover that opened inside the interval.
  MenuController? _popover;

  void _keepOpen(MenuController controller) {
    if (widget.at != null) setState(() => _popover = controller);
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer(kDesktopDoubleClickInterval, _finish);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _running = this;
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    if (identical(_running, this)) _running = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    _timer?.cancel();
    super.dispose();
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    if (!_takesPresses) {
      // The press after a menu row went elsewhere: it was no double click.
      if (widget.at != null) _finish();
      return;
    }
    GestureBinding.instance.gestureArena
        .add(event.pointer, _winner)
        .resolve(GestureDisposition.accepted);
    // A global route hears of a press last, after all that is under it.
    _onSpot = false;
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.at;
    if (at == null) return const SizedBox.shrink();
    // On top of everything and in the way of nothing. It hears of a press on
    // the spot first, and the press is then inside the tap region of every
    // text field and of the popover: none of them takes it for a click
    // elsewhere.
    return Positioned.fromRect(
      rect: Rect.fromCircle(center: at, radius: _ClickAbsorber.spotRadius),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _onSpot = true,
        child: TapRegion(
          groupId: EditableText,
          behavior: HitTestBehavior.translucent,
          child: TapRegion(
            // A region of a fixed size that only changes its group is left
            // out of both groups: a new one is made for the popover.
            key: ObjectKey(_popover),
            groupId: _popover,
            behavior: HitTestBehavior.translucent,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
