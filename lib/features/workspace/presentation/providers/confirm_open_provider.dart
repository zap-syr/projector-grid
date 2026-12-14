import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether a question of the control bar or a shortcut is on screen. Key
/// repeats that arrive while it is open (or before its route has taken the
/// focus) must not stack a second question or send a command behind it.
final confirmOpenProvider = NotifierProvider<ConfirmOpenNotifier, bool>(
  ConfirmOpenNotifier.new,
);

class ConfirmOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool open}) => state = open;
}
