/// What a scheduled task sends and how that is named. A task of a Command
/// Library entry stores the entry and what it is set to beside the command
/// string; every other task has the string alone.
library;

import 'command_library/library_catalog.dart';
import 'panel_send.dart';
import 'scheduled_commands.dart';
import 'scheduled_task.dart';

/// What [task] sends as a command of its Library entry, or null when it
/// sends its saved string: it has no entry, or this version does not know the
/// entry, its option or its number.
PanelSendResolved? taskLibrarySend(ScheduledTask task) {
  final id = task.entryId;
  final entry = id == null ? null : libraryEntryById(id);
  if (entry == null) return null;
  final sent = resolveEntrySend(
    entry,
    label: entry.name,
    optionId: task.optionId,
    value: task.value,
  );
  return sent is PanelSendResolved ? sent : null;
}

/// A command as its name and what it is set to (`Picture mode` and `Cinema`),
/// so a text without room for both can cut the name; [value] is null for a
/// command with nothing to set.
typedef TaskCommandName = ({String name, String? value});

/// How [task]'s command is named everywhere it is shown: by the Library or
/// the built-in table where this version knows it, else as it was saved.
TaskCommandName taskCommandName(ScheduledTask task) {
  final sent = taskLibrarySend(task);
  if (sent != null) return sentCommandName(sent);
  final id = task.entryId;
  if (id == null) {
    return (
      name: scheduledCommandLabel(task.command, task.commandLabel),
      value: null,
    );
  }
  return savedCommandName(task.commandLabel, (
    entryId: id,
    optionId: task.optionId,
    value: task.value,
  ));
}

/// The name of a resolved Library command.
TaskCommandName sentCommandName(PanelSendResolved sent) {
  final name = sent.entry!.name;
  return (
    name: name,
    value: sent.label == name
        ? null
        : sent.label.substring(name.length + _separator.length),
  );
}

/// The name of a command this version does not know, from the [label] it was
/// saved with.
TaskCommandName savedCommandName(String label, SavedEntry ids) {
  // The last one: an entry's own name can have a colon.
  final at = ids.optionId == null && ids.value == null
      ? -1
      : label.lastIndexOf(_separator);
  return at < 0
      ? (name: label, value: null)
      : (
          name: label.substring(0, at),
          value: label.substring(at + _separator.length),
        );
}

const _separator = ': ';

/// `Picture mode: Cinema`, `Power on`.
String taskCommandLabel(ScheduledTask task) {
  final (:name, :value) = taskCommandName(task);
  return value == null ? name : '$name$_separator$value';
}
