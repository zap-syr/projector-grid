import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The editors of the panel that hold a text the user has not confirmed yet
/// (the OSC name popover). The window can go away with one open, and nothing
/// in the tree hears of that: the close sequence settles them first, as a
/// click elsewhere would.
class PanelOpenEdits {
  final Set<VoidCallback> _open = {};

  /// [settle] keeps what can be kept and closes the editor.
  void add(VoidCallback settle) => _open.add(settle);

  void remove(VoidCallback settle) => _open.remove(settle);

  void settle() {
    for (final settle in _open.toList()) {
      settle();
    }
  }
}

/// One for the app (a plain provider is kept alive). Written by hand: it has no
/// generated sibling.
final panelOpenEditsProvider = Provider<PanelOpenEdits>(
  (ref) => PanelOpenEdits(),
);
