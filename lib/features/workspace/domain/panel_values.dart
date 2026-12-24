/// The values a projector has now, as the panel shows them: what the reply to
/// an entry's query means, what a command sets, and the readings the panel's
/// widgets watch. Pure; `panelReaderProvider` asks the queries.
library;

import 'package:flutter/foundation.dart' show setEquals;

import '../../../core/services/panasonic_protocol_service.dart';
import 'command_library/library_entry.dart';
import 'panel_support.dart';

/// What a projector answered for one entry.
sealed class PanelReading {
  const PanelReading();
}

/// The projector has this option of a Choice.
final class OptionReading extends PanelReading {
  const OptionReading(this.option);

  final LibraryOption option;

  @override
  bool operator ==(Object other) =>
      other is OptionReading && other.option.id == option.id;

  @override
  int get hashCode => option.id.hashCode;
}

/// A Toggle is on or off.
final class SwitchReading extends PanelReading {
  const SwitchReading({required this.on});

  final bool on;

  @override
  bool operator ==(Object other) => other is SwitchReading && other.on == on;

  @override
  int get hashCode => on.hashCode;
}

/// The number of a Value, in the steps of its [ValueKind].
final class NumberReading extends PanelReading {
  const NumberReading(this.steps);

  final int steps;

  @override
  bool operator ==(Object other) =>
      other is NumberReading && other.steps == steps;

  @override
  int get hashCode => steps.hashCode;
}

/// An answer that is none of the entry's options and no number in its range.
final class UnknownReading extends PanelReading {
  const UnknownReading(this.text);

  /// The value as the projector wrote it.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is UnknownReading && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// The projector does not say the value now: it answered with an error, gave
/// no answer, or is in a state in which it is not asked.
final class NotReadable extends PanelReading {
  const NotReadable();

  @override
  bool operator ==(Object other) => other is NotReadable;

  @override
  int get hashCode => 0;
}

/// What [reply] to the query of [entry] says about the projector named
/// [model]; null when there was no reply.
///
/// A reply that fits no option or number is an [UnknownReading], never the
/// nearest one. The lamp selection numbers its options in two ways, by series,
/// so [model] decides between two options with one code; when it cannot (a
/// model that is not in the series table) the value is unknown too.
PanelReading? readingOf(
  LibraryEntry entry,
  String? reply, {
  required String model,
}) {
  if (reply == null) return null;
  if (PanasonicProtocolService.isErrorCode(reply)) return const NotReadable();
  final query = entry.query!;
  final value = _valueIn(reply, query);
  final unknown = UnknownReading(value);
  // The same code can be written with more or fewer zeros or without its plus
  // sign.
  final code = _plainNumber(value);
  bool isOf(String command) =>
      _plainNumber(_valueIn(_afterColon(command), query)) == code;
  switch (entry.kind) {
    case ToggleKind(:final on, :final off):
      return isOf(on)
          ? const SwitchReading(on: true)
          : isOf(off)
          ? const SwitchReading(on: false)
          : unknown;
    case ChoiceKind(:final options):
      final fitting = [
        for (final o in options)
          if (isOf(o.command)) o,
      ];
      if (fitting.isEmpty) return unknown;
      if (fitting.length == 1) return OptionReading(fitting.single);
      final taken = [
        for (final o in fitting)
          if (projectorTakes(entry, model, o)) o,
      ];
      return taken.length == 1 ? OptionReading(taken.single) : unknown;
    case final ValueKind kind:
      final steps = kind.parse(value);
      return steps != null && kind.holds(steps)
          ? NumberReading(steps)
          : unknown;
    case ActionKind() || StepKind():
      return unknown;
  }
}

/// Commands that change a value without naming the new one, so the answer
/// after them cannot be compared: `Toggle` of the backup input ends on the
/// primary or the secondary input.
const Set<String> _commandsWithoutValue = {'VXX:BACI1=+00010'};

/// Whether [command] is one of the commands [entry] sends.
bool entrySends(LibraryEntry entry, String command) => switch (entry.kind) {
  final ValueKind kind => kind.numberIn(command) != null,
  _ => entry.commands.contains(command),
};

/// What the query of [entry] answers once the projector named [model] took
/// [command]; null for a command of another entry and for one that does not
/// name the new value.
PanelReading? readingAfter(
  LibraryEntry entry,
  String command, {
  required String model,
}) =>
    entry.query == null ||
        !entrySends(entry, command) ||
        _commandsWithoutValue.contains(command)
    ? null
    : readingOf(entry, _afterColon(command), model: model);

String _afterColon(String command) =>
    command.substring(command.indexOf(':') + 1);

/// [text] without what repeats the query: the `KEY=` of `QVX:KEY`, the letter
/// of `QAI:D` (which the projector leaves out of its replies).
String _valueIn(String text, String query) {
  final colon = query.indexOf(':');
  if (colon < 0) return text;
  final asked = query.substring(colon + 1);
  final prefix = query.startsWith('QVX:') ? '$asked=' : asked;
  return text.startsWith(prefix) ? text.substring(prefix.length) : text;
}

final RegExp _number = RegExp(r'^([+-])?0*(\d+?)(?:\.(\d*?)0*)?$');

/// [text] with a number in its shortest form (`+00010` and `010` are `10`,
/// `0.0` is `0`), so numbers compare as numbers; any other text as it is.
String _plainNumber(String text) {
  final match = _number.firstMatch(text);
  if (match == null) return text;
  final fraction = match[3] ?? '';
  final digits = fraction.isEmpty ? match[2]! : '${match[2]}.$fraction';
  return match[1] == '-' && digits != '0' ? '-$digits' : digits;
}

/// The query for the name of the lens the projector has detected.
const String kDetectedLensQuery = 'QVX:LNES6';

/// The lens name in [reply] to [kDetectedLensQuery], however long; null when
/// there is nothing to show: an error, an empty name or no answer.
String? detectedLensIn(String? reply) {
  if (reply == null || PanasonicProtocolService.isErrorCode(reply)) return null;
  final name = _valueIn(reply, kDetectedLensQuery).trim();
  return name.isEmpty ? null : name;
}

/// Where a command sent to the shown projector stands.
enum SentOutcome {
  /// Sent; no answer yet says whether the projector has it.
  awaited,

  /// Read twice and the projector still has something else.
  notTaken,

  /// The projector does not say its value now.
  notReadable,
}

/// The last command of an entry that got through to the shown projector, kept
/// until an answer shows that it was taken.
final class SentValue {
  const SentValue(this.value, this.outcome);

  /// What the projector was told to have, from whatever source.
  final PanelReading value;
  final SentOutcome outcome;

  @override
  bool operator ==(Object other) =>
      other is SentValue && other.value == value && other.outcome == outcome;

  @override
  int get hashCode => Object.hash(value, outcome);
}

/// What is known about one entry on the shown projector.
final class PanelValue {
  const PanelValue({this.reading, this.sent});

  /// The last answer; null while the first one is awaited.
  final PanelReading? reading;

  /// Null when nothing was sent, and once the projector has what was.
  final SentValue? sent;

  @override
  bool operator ==(Object other) =>
      other is PanelValue && other.reading == reading && other.sent == sent;

  @override
  int get hashCode => Object.hash(reading, sent);
}

/// The values of the one selected projector for the entries on screen.
final class PanelReadings {
  const PanelReadings({
    this.projectorId,
    this.values = const {},
    this.slow = const {},
    this.lens,
  });

  /// Whose values these are; null when nothing is shown: several or no
  /// projectors selected, or no part of the bar asks.
  final String? projectorId;

  /// By entry id. An entry that is not in it awaits its first answer, or is
  /// one the projector does not take.
  final Map<String, PanelValue> values;

  /// The ids of the entries that have awaited their first answer long enough
  /// to say so. Only for the control bar: a web page counts by itself.
  final Set<String> slow;

  /// The detected lens; null when there is nothing to show.
  final String? lens;

  @override
  bool operator ==(Object other) =>
      other is PanelReadings &&
      other.projectorId == projectorId &&
      other.lens == lens &&
      setEquals(other.slow, slow) &&
      other.values.length == values.length &&
      values.entries.every((e) => other.values[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    projectorId,
    lens,
    Object.hashAllUnordered(slow),
    Object.hashAllUnordered([
      for (final e in values.entries) Object.hash(e.key, e.value),
    ]),
  );
}
