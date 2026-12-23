import 'command_panel.dart';
import 'id_numbers.dart';

/// A new id for a raw command: a number that no raw command of the panel has
/// or had.
String newRawCommandId(CommandPanel panel) => newRawCommandIds(panel).first;

/// Such ids one after the other, for several raw commands at once.
Iterable<String> newRawCommandIds(CommandPanel panel) =>
    newIdNumbers([for (final c in panel.rawCommands) ?int.tryParse(c.id)])
        .map((n) => '$n');
