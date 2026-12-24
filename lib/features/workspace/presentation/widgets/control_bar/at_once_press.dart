import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'answer_guard.dart';

/// One press on a number that is sent at once: a button, a key or the slider's
/// thumb, from the moment it goes down until it is let go, which sends, or is
/// broken off, which does not.
///
/// It calls [onBreak] when Escape is pressed, wherever the focus is, when the
/// panel is scrolled, and when the focus goes to another control or a dialog.
/// The owner calls [end] in every case.
class AtOncePress {
  AtOncePress({
    required this.selection,
    required this.from,
    required this.typed,
    required this.row,
    required this.onBreak,
    this.key,
    this.button = 0,
    this._scroll,
  }) {
    FocusManager.instance
      ..addEarlyKeyEventHandler(_onKey)
      ..addListener(_onFocus);
    _scroll?.addListener(_onScroll);
  }

  /// The selection it is for, see `PanelAtOnce.selection`.
  final int selection;

  /// The number it started from. Null when the row showed none: the press then
  /// only shows one.
  final int? from;

  /// [from] was typed and not sent.
  final bool typed;

  /// The key that is down, or null for a pointer.
  final LogicalKeyboardKey? key;

  /// The - (-1) or + (1) that is down, else 0.
  final int button;

  /// The focus node around all controls of the item.
  final FocusNode row;
  final VoidCallback onBreak;
  final ScrollPosition? _scroll;

  /// The number it has reached; null before its first step.
  int? number;

  /// The number runs under a held button or key, or follows the thumb.
  bool runs = false;

  void end() {
    FocusManager.instance
      ..removeEarlyKeyEventHandler(_onKey)
      ..removeListener(_onFocus);
    _scroll?.removeListener(_onScroll);
  }

  /// A pointer press takes no focus of its own, so the row may never have had
  /// it. A field elsewhere that the press only took the focus from leaves it
  /// around the row.
  void _onFocus() {
    final now = FocusManager.instance.primaryFocus;
    if (now == null ||
        now == row ||
        now.ancestors.contains(row) ||
        row.ancestors.contains(now)) {
      return;
    }
    onBreak();
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    onBreak();
    // The key is down now: its repeats must not close what is around.
    swallowHeldAnswerKeys();
    return KeyEventResult.handled;
  }

  /// The user scrolls. A field that brings itself into view does not count.
  void _onScroll() {
    if (_scroll!.userScrollDirection != ScrollDirection.idle) onBreak();
  }
}
