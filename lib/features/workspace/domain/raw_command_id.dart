import 'command_panel.dart';

/// A new id for a raw command: the clock in microseconds, moved up until no
/// raw command of the panel has it. The clock alone can repeat on a coarse
/// timer, and an id must name one command.
String newRawCommandId(CommandPanel panel) => newRawCommandIds(panel).first;

/// Such ids one after the other, for several raw commands at once.
Iterable<String> newRawCommandIds(CommandPanel panel) sync* {
  final taken = {for (final c in panel.rawCommands) c.id};
  for (var n = DateTime.now().microsecondsSinceEpoch; ; n++) {
    if (!taken.contains('$n')) yield '$n';
  }
}
