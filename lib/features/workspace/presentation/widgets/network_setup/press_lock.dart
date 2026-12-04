import 'dart:async';

/// The desktop double-click interval: Windows defaults to 500 ms, longer than
/// Flutter's touch double-tap timeout (300 ms), so a slow double click would
/// otherwise get its second click through.
const Duration kDesktopDoubleClickInterval = Duration(milliseconds: 500);

/// True for the double-click interval after [lock]: a button that changes
/// what it does on the first click, or a dialog that has just opened under
/// the pointer, must not act on the second click of the same double click.
class PressLock {
  /// [locked] starts the interval now, for a dialog that has just opened.
  PressLock({bool locked = false}) {
    if (locked) lock();
  }

  var _locked = false;
  Timer? _timer;

  bool get locked => _locked;

  /// Starts the interval again from now.
  void lock() {
    _locked = true;
    _timer?.cancel();
    _timer = Timer(kDesktopDoubleClickInterval, () => _locked = false);
  }

  void dispose() => _timer?.cancel();
}
