import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;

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
    _timer = Timer(kDoubleTapTimeout, () => _locked = false);
  }

  void dispose() => _timer?.cancel();
}
