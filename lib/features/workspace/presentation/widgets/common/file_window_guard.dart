import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/native_file_dialog.dart';
import '../network_setup/press_lock.dart';

/// Around the whole app: for the double-click interval after a file window of
/// the system has closed, no press and no key does anything in it. The second
/// click of a double click on that window's button, or its held Enter, lands
/// on whatever is under it, and one of the buttons there sends a command.
///
/// Unlike `absorbClicksAfterAnswer`, which lets a press through to its target
/// and wins the gesture afterwards, this keeps the press from every target: it
/// can land on anything in the app, also on what acts on the raw press. The
/// wheel and hover go on. While the file window is open nothing is held back.
class FileWindowGuard extends StatefulWidget {
  const FileWindowGuard({super.key, required this.child});

  final Widget child;

  static _FileWindowGuardState? _running;

  /// Whether the interval runs. For what comes neither as a press nor as a key
  /// of the app: the native menu of macOS.
  static bool get active => _running?._active ?? false;

  /// Whether [event] is of a key that does nothing until it is let go. For
  /// handlers of [HardwareKeyboard] and early ones of the focus manager, which
  /// all hear of every key.
  static bool holds(KeyEvent event) =>
      event is! KeyUpEvent &&
      (_running?._keys.contains(event.physicalKey) ?? false);

  @override
  State<FileWindowGuard> createState() => _FileWindowGuardState();
}

class _FileWindowGuardState extends State<FileWindowGuard> {
  /// The interval passes in steps. One that comes a frame late says that the
  /// app was busy: what was pressed meanwhile is still on its way, behind the
  /// timer, and gets another step to arrive.
  static const _step = Duration(milliseconds: 50);
  static const _late = Duration(milliseconds: 16);

  /// How many late steps get another one once the interval is over. In an app
  /// that stays busy every step is late, and without an end no click would ever
  /// be taken again.
  static const _lateSteps = 3;

  final _filter = GlobalKey();
  bool _active = false;
  Timer? _timer;

  /// The keys that do nothing until they are let go.
  final _keys = <PhysicalKeyboardKey>{};

  @override
  void initState() {
    super.initState();
    FileWindowGuard._running = this;
    fileDialogClosed.addListener(_begin);
    // The first one: the other handlers ask [FileWindowGuard.holds].
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addEarlyKeyEventHandler(_keepFromFocus);
  }

  @override
  void dispose() {
    if (identical(FileWindowGuard._running, this)) {
      FileWindowGuard._running = null;
    }
    fileDialogClosed.removeListener(_begin);
    HardwareKeyboard.instance.removeHandler(_onKey);
    FocusManager.instance.removeEarlyKeyEventHandler(_keepFromFocus);
    _timer?.cancel();
    super.dispose();
  }

  void _begin() {
    _active = true;
    // The app hears of the closed window a moment after it has gone. A press
    // that is down now came in that moment.
    (_filter.currentContext?.findRenderObject() as _RenderPressFilter?)
        ?.cancelPresses();
    _timer?.cancel();
    _wait(clock.stopwatch()..start(), _step);
  }

  /// Ends the interval at the first step from its length on that comes on time,
  /// or at a late one after [left] others.
  void _wait(Stopwatch since, Duration due, [int left = _lateSteps]) {
    _timer = Timer(due - since.elapsed, () {
      final now = since.elapsed;
      final late = now - due >= _late;
      final over = (late ? now : due) >= kDesktopDoubleClickInterval;
      if (over && (!late || left == 0)) {
        _active = false;
      } else {
        _wait(since, (late ? now : due) + _step, over ? left - 1 : left);
      }
    });
  }

  bool _onKey(KeyEvent event) {
    switch (event) {
      case KeyDownEvent():
        _active
            ? _keys.add(event.physicalKey)
            : _keys.remove(event.physicalKey);
      case KeyRepeatEvent():
        if (_active) _keys.add(event.physicalKey);
      case KeyUpEvent():
        _keys.remove(event.physicalKey);
    }
    return FileWindowGuard.holds(event);
  }

  static KeyEventResult _keepFromFocus(KeyEvent event) =>
      FileWindowGuard.holds(event)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

  @override
  Widget build(BuildContext context) =>
      _PressFilter(key: _filter, active: () => _active, child: widget.child);
}

class _PressFilter extends SingleChildRenderObjectWidget {
  const _PressFilter({super.key, required this.active, super.child});

  final bool Function() active;

  @override
  _RenderPressFilter createRenderObject(BuildContext context) =>
      _RenderPressFilter(active);

  @override
  void updateRenderObject(BuildContext context, _RenderPressFilter object) =>
      object.active = active;
}

/// Decides at the hit test of a press what hears of it, up to its release: a
/// press that began while [active] never reaches the app, however long it is.
class _RenderPressFilter extends RenderProxyBox {
  _RenderPressFilter(this.active);

  bool Function() active;

  /// The presses that are down, less the ones kept from the app.
  final _down = <int>{};

  void cancelPresses() => _down.forEach(GestureBinding.instance.cancelPointer);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _down.add(event.pointer);
      case PointerUpEvent() || PointerCancelEvent():
        _down.remove(event.pointer);
    }
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!active()) return super.hitTest(result, position: position);
    final under = BoxHitTestResult();
    final hit = super.hitTest(under, position: position);
    for (final entry in under.path) {
      final target = entry.target;
      if (target is! RenderMouseRegion) continue;
      // The mouse tracker looks for them: the cursor and what is hovered stay.
      result.addWithRawTransform(
        transform: entry.transform,
        position: position,
        hitTest: (result, position) {
          result.add(BoxHitTestEntry(target, position));
          return true;
        },
      );
    }
    result.add(HitTestEntry(_WithoutPresses(under.path)));
    return hit;
  }
}

/// Hands the wheel, a trackpad scroll and hover on to [under], and no press.
class _WithoutPresses implements HitTestTarget {
  const _WithoutPresses(this.under);

  final Iterable<HitTestEntry> under;

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    final goesOn = switch (event) {
      PointerSignalEvent() ||
      PointerHoverEvent() ||
      PointerPanZoomStartEvent() ||
      PointerPanZoomUpdateEvent() ||
      PointerPanZoomEndEvent() => true,
      _ => false,
    };
    if (!goesOn) return;
    for (final entry in under) {
      if (entry.target is RenderMouseRegion) continue;
      entry.target.handleEvent(event.transformed(entry.transform), entry);
    }
  }
}
