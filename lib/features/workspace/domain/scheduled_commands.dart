import 'command_library/library_catalog.dart';
import 'command_library/library_entry.dart';
import 'custom_command.dart';
import 'library_search.dart';
import 'library_support.dart';
import 'panel_support.dart';

/// The command picker's categories, in rail order: Power, the Command
/// Library's with the two that hold built-in commands first, then Custom.
enum CommandCategory {
  power.own('Power'),
  shutter.of(LibraryCategory.shutter),
  input.of(LibraryCategory.inputAndSignal),
  picture.of(LibraryCategory.picture),
  displayAndOsd.of(LibraryCategory.displayAndOsd),
  lens.of(LibraryCategory.lens),
  lightOutputAndSync.of(LibraryCategory.lightOutputAndSync),
  installationAndSystem.of(LibraryCategory.installationAndSystem),
  audio.of(LibraryCategory.audio),
  threeD.of(LibraryCategory.threeD),
  pictureInPicture.of(LibraryCategory.pictureInPicture),
  advanced.of(LibraryCategory.advanced),
  custom.own('Custom');

  const CommandCategory.own(String this._label) : library = null;
  const CommandCategory.of(LibraryCategory this.library) : _label = null;

  static CommandCategory ofEntry(LibraryEntry entry) =>
      values.firstWhere((c) => c.library == entry.category);

  final String? _label;

  /// The Library category whose entries stand here.
  final LibraryCategory? library;

  String get label => _label ?? library!.label;
}

/// What a saved task holds of a Library entry this version cannot send: kept
/// as it is, so saving the task does not lose it.
typedef SavedEntry = ({String entryId, String? optionId, num? value});

/// One command a scheduled task can send: the name the user sees and the
/// NTCONTROL string, which the picker never shows.
class ScheduledCommand {
  const ScheduledCommand(
    this.label,
    String this.command,
    this.category, {
    this.short,
  }) : entry = null,
       saved = null;

  /// A Command Library entry. What it sends depends on what it is set to.
  ScheduledCommand.library(LibraryEntry this.entry)
    : label = entry.name,
      category = CommandCategory.ofEntry(entry),
      command = null,
      short = null,
      saved = null;

  /// The command of a saved task whose Library entry, option or number this
  /// version does not know: it runs as the string it was saved with.
  const ScheduledCommand.unknown(
    this.label,
    String this.command,
    this.category,
    SavedEntry this.saved,
  ) : entry = null,
      short = null;

  final String label;

  /// Null for a Library entry.
  final String? command;
  final CommandCategory category;
  final LibraryEntry? entry;
  final SavedEntry? saved;

  /// The word on the picker's tile where its category header already says
  /// the rest (`Standby` under *Power*), as on the control bar. Everywhere
  /// else the command shows by [label].
  final String? short;

  String get tileLabel => short ?? label;

  @override
  bool operator ==(Object other) =>
      other is ScheduledCommand &&
      other.command == command &&
      other.label == label &&
      other.category == category &&
      other.entry?.id == entry?.id &&
      other.saved == saved;

  @override
  int get hashCode => Object.hash(label, command, category, entry?.id, saved);
}

const builtInScheduledCommands = <ScheduledCommand>[
  ScheduledCommand('Power on', 'PON', CommandCategory.power, short: 'On'),
  ScheduledCommand(
    'Power standby',
    'POF',
    CommandCategory.power,
    short: 'Standby',
  ),
  ScheduledCommand(
    'Shutter open',
    'OSH:0',
    CommandCategory.shutter,
    short: 'Open',
  ),
  ScheduledCommand(
    'Shutter close',
    'OSH:1',
    CommandCategory.shutter,
    short: 'Close',
  ),
  ScheduledCommand('HDMI 1', 'IIS:HD1', CommandCategory.input),
  ScheduledCommand('HDMI 2', 'IIS:HD2', CommandCategory.input),
  ScheduledCommand('SDI 1', 'IIS:SD1', CommandCategory.input),
  ScheduledCommand('SDI 2', 'IIS:SD2', CommandCategory.input),
  ScheduledCommand('Digital Link', 'IIS:DL1', CommandCategory.input),
  ScheduledCommand('DVI-D', 'IIS:DVI', CommandCategory.input),
  ScheduledCommand('DisplayPort', 'IIS:DP1', CommandCategory.input),
  ScheduledCommand('Computer 1', 'IIS:RG1', CommandCategory.input),
  ScheduledCommand('Computer 2', 'IIS:RG2', CommandCategory.input),
  ScheduledCommand('Video', 'IIS:VID', CommandCategory.input),
  ScheduledCommand('Y/C', 'IIS:SVD', CommandCategory.input),
];

/// The built-in commands and the Command Library in rail order, a category's
/// built-in commands first. The two entries that move one step each way are
/// left out: a step repeated by a schedule drifts off the wanted value.
final List<ScheduledCommand> _fixedCommands = [
  for (final category in CommandCategory.values) ...[
    for (final c in builtInScheduledCommands)
      if (c.category == category) c,
    for (final e in kLibraryCatalog)
      if (e.category == category.library && e.kind is! StepKind)
        ScheduledCommand.library(e),
  ],
];

/// Everything the picker offers: the built-in commands and the Command
/// Library by category, then the project's custom commands.
List<ScheduledCommand> scheduledCommandCatalog(List<CustomCommand> customs) => [
  ..._fixedCommands,
  for (final c in customs)
    ScheduledCommand(c.name, c.command, CommandCategory.custom),
];

/// The commands of [catalog] that match [query] within [category] (all
/// categories when null), in catalog order. A Library entry is found as in
/// the Command Library; for the others every word of the query has to appear
/// in the command's name or its category's, ignoring case, so `hdmi 2` finds
/// one.
List<ScheduledCommand> searchScheduledCommands(
  List<ScheduledCommand> catalog,
  String query, {
  CommandCategory? category,
}) {
  final words = libraryQueryWords(query);
  return [
    for (final c in catalog)
      if (category == null || c.category == category)
        if (_matches(c, words)) c,
  ];
}

bool _matches(ScheduledCommand c, List<String> words) {
  final entry = c.entry;
  if (entry != null) return libraryEntryMatches(entry, words);
  final haystack = '${c.label} ${c.category.label}'.toLowerCase();
  return words.every(haystack.contains);
}

/// Which of [shown], the commands found for [query], the picker offers first:
/// the one with that very name, else the first whose name starts with it,
/// else the first. A command goes by the word on its tile too.
int bestMatchIndex(List<ScheduledCommand> shown, String query) {
  final text = query.trim().toLowerCase();
  int named(bool Function(String name) test) => shown.indexWhere(
    (c) => test(c.label.toLowerCase()) || test(c.tileLabel.toLowerCase()),
  );
  final equal = named((name) => name == text);
  if (equal >= 0) return equal;
  final starting = named((name) => name.startsWith(text));
  return starting >= 0 ? starting : 0;
}

/// What the support switch says about the picker's commands in a project of
/// projectors named [models]. Only Library entries are ever hidden or marked:
/// nothing is known about the others.
class ScheduledCommandSupport {
  ScheduledCommandSupport(this.models);

  final List<String> models;
  final _hidden = <String, bool>{};
  final _takenByNone = <String, bool>{};

  /// The switch leaves [c] out, by the same rule as in the Command Library.
  bool hides(ScheduledCommand c) {
    final entry = c.entry;
    return entry != null &&
        (_hidden[entry.id] ??= LibrarySupport.of(entry, models).hiddenBySwitch);
  }

  /// No projector of the project takes [c]: its tile carries the mark.
  bool marks(ScheduledCommand c) {
    final entry = c.entry;
    return entry != null &&
        models.isNotEmpty &&
        (_takenByNone[entry.id] ??= !models.any(
          (m) => projectorTakes(entry, m),
        ));
  }
}

/// What the picker shows: the commands of the picked category, how many the
/// switch hides there, and the count of every category (null for all).
typedef CommandPickerList = ({
  List<ScheduledCommand> shown,
  int hidden,
  Map<CommandCategory?, int> counts,
});

/// The picker's list for [query] in [category], and the rail's counts, which
/// follow the search and the switch. [hides] is null with the switch off.
CommandPickerList commandPickerList(
  List<ScheduledCommand> catalog,
  String query, {
  CommandCategory? category,
  bool Function(ScheduledCommand c)? hides,
}) {
  final counts = <CommandCategory?, int>{
    null: 0,
    for (final c in CommandCategory.values) c: 0,
  };
  final shown = <ScheduledCommand>[];
  var hidden = 0;
  for (final c in searchScheduledCommands(catalog, query)) {
    final here = category == null || c.category == category;
    if (hides?.call(c) ?? false) {
      if (here) hidden++;
      continue;
    }
    counts[null] = counts[null]! + 1;
    counts[c.category] = counts[c.category]! + 1;
    if (here) shown.add(c);
  }
  return (shown: shown, hidden: hidden, counts: counts);
}

/// The catalog entry a saved task's [command] stands for, or null for a
/// command string typed into the task. A built-in command wins over a
/// custom one with the same string, and a custom one with the saved
/// [label] over another with the same string (a renamed custom command
/// still matches by its string). Never a Library entry: a task has one only
/// when it was picked.
ScheduledCommand? scheduledCommandFor(
  List<ScheduledCommand> catalog,
  String command,
  String label,
) {
  final same = catalog.where((c) => c.command == command);
  return same.where((c) => c.category != CommandCategory.custom).firstOrNull ??
      same.where((c) => c.label == label).firstOrNull ??
      same.firstOrNull;
}

/// The name a task's command is shown under: the built-in table's wording
/// for a built-in command (older files saved `Power On`), else what the
/// task saved.
String scheduledCommandLabel(String command, String savedLabel) {
  for (final c in builtInScheduledCommands) {
    if (c.command == command) return c.label;
  }
  return savedLabel;
}
