import 'command_panel.dart';

/// A new id for a raw command: the clock in microseconds, moved up until no
/// raw command of the panel has it. The clock alone can repeat on a coarse
/// timer, and an id must name one command.
String newRawCommandId(CommandPanel panel) {
  final taken = {for (final c in panel.rawCommands) c.id};
  var n = DateTime.now().microsecondsSinceEpoch;
  while (taken.contains('$n')) {
    n++;
  }
  return '$n';
}
