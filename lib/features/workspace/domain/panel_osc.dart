/// The OSC side of the panel: what a `panel/` address and its argument ask of
/// it. Pure. The command itself comes from [resolvePanelSend], the same rule
/// the Web API uses.
library;

import 'dart:math';

import 'command_library/library_entry.dart';
import 'command_library/library_osc.dart';
import 'command_panel.dart';
import 'panel_send.dart';

/// The words of a Step in a path: `up` is its plus, `down` its minus.
const String kOscStepUp = 'up';
const String kOscStepDown = 'down';

/// The address the Library item with the OSC name [name] answers on for every
/// projector, without a value.
String panelOscAddress(String name) => '/pgrid/all/panel/$name';

/// What an OSC message asks a panel item to send.
class PanelOscRequest {
  const PanelOscRequest(
    this.send, {
    required this.itemId,
    this.argument,
    this.keepNewest = false,
  });

  final PanelSendResolved send;
  final String itemId;

  /// The value the argument chose, as the item spells it; null when the path
  /// alone chose the command.
  final String? argument;

  /// The message states where something should end up (on or off, an option,
  /// a number), so the newest one must not be lost. A step or an action is not
  /// such a state.
  final bool keepNewest;
}

/// The request of the message `panel/[path]` with [arguments], or null when
/// nothing may be sent: an unknown item, a word or number the item does not
/// take, a missing argument. A number is never brought into the range.
///
/// [path] is `<item>` with one argument (none for an Action), or
/// `<item>/<word>`, where the arguments are ignored. `<item>` is the stored
/// OSC name of a Library item. A Step takes `up`, `down`, `+` or `-` as its
/// argument.
PanelOscRequest? resolvePanelOsc(
  CommandPanel panel,
  String path,
  List<Object?> arguments,
) {
  final parts = path.split('/');
  if (parts.length > 2) return null;
  final item = _oscItems(panel).where((i) => i.osc == parts.first).firstOrNull;
  if (item == null) return null;
  final kind = item.libraryEntry!.kind;

  String? optionId;
  num? value;
  String? step;
  var fromArgument = false;
  if (parts.length == 2) {
    final word = parts[1];
    switch (kind) {
      case ToggleKind():
        optionId = word;
      case final ChoiceKind choice:
        optionId = _optionNamed(choice, word);
      case StepKind():
        step = switch (word) {
          kOscStepUp => kStepPlus,
          kOscStepDown => kStepMinus,
          _ => null,
        };
      case ActionKind() || ValueKind():
        return null; // no word of theirs belongs in a path
    }
  } else if (kind is! ActionKind) {
    if (arguments.isEmpty) return null;
    final given = arguments.first;
    switch (kind) {
      case ToggleKind():
        optionId = _switchWord(given);
      case final ChoiceKind choice:
        final name = _optionWord(given);
        optionId = name == null ? null : _optionNamed(choice, name);
      case final ValueKind number:
        value = _numberOf(number, given);
      case StepKind():
        step = switch (given) {
          kStepPlus || kOscStepUp => kStepPlus,
          kStepMinus || kOscStepDown => kStepMinus,
          _ => null,
        };
      case ActionKind():
        break; // excluded above
    }
    fromArgument = true;
  }
  // Anything left unset is refused there: only an Action goes without.
  if (kind is! ActionKind &&
      optionId == null &&
      value == null &&
      step == null) {
    return null;
  }
  final send = resolvePanelSend(
    panel,
    item.id,
    optionId,
    value: value,
    step: step,
    everyOption: true,
  );
  return send is PanelSendResolved
      ? PanelOscRequest(
          send,
          itemId: item.id,
          argument: fromArgument ? _spelled(kind, optionId, value, step) : null,
          keepNewest: kind is! StepKind && kind is! ActionKind,
        )
      : null;
}

/// The value as the item spells it, for the Event Log: never the sender's own
/// text, which can be long or hold line breaks.
String? _spelled(
  LibraryKind kind,
  String? optionId,
  num? value,
  String? step,
) => switch (kind) {
  ToggleKind() => optionId,
  final ChoiceKind choice => optionOscSlugs(choice)[optionId],
  final ValueKind number => number.text(number.stepsOf(value)!),
  StepKind() => step == kStepPlus ? kOscStepUp : kOscStepDown,
  ActionKind() => null,
};

/// The items an address can name: Library items this version knows.
Iterable<PanelItem> _oscItems(CommandPanel panel) sync* {
  for (final page in panel.pages) {
    for (final card in page.cards) {
      for (final item in card.items) {
        if (item.libraryEntry != null && !item.isUnknownEntry) yield item;
      }
    }
  }
}

String? _optionNamed(ChoiceKind kind, String slug) =>
    optionOscSlugs(kind).entries.where((e) => e.value == slug).firstOrNull?.key;

/// The option name [argument] can stand for. A number stands for a name of
/// digits, when the whole number written out is exactly that name.
String? _optionWord(Object? argument) => switch (argument) {
  final String s => s,
  final num n when n.isFinite && n == n.truncateToDouble() => '${n.toInt()}',
  _ => null,
};

String? _switchWord(Object? argument) => switch (argument) {
  true => kToggleOn,
  false => kToggleOff,
  final num n when n == 1 => kToggleOn,
  final num n when n == 0 => kToggleOff,
  final String s when s.toLowerCase() == kToggleOn => kToggleOn,
  final String s when s.toLowerCase() == kToggleOff => kToggleOff,
  _ => null,
};

/// The longest numeric string read: no number here needs a quarter of it, and
/// the length is the sender's choice.
const int _longestNumber = 32;

/// [s] without the zeros that end its fraction: `40.0` states the same number
/// as `40`. A loop, since a pattern for this backtracks for seconds on a long
/// string.
String _withoutClosingZeros(String s) {
  if (!s.contains('.') && !s.contains(',')) return s;
  var end = s.length;
  while (end > 0 && s[end - 1] == '0') {
    end--;
  }
  return s.substring(0, end);
}

/// [number] as the step of [kind] that it is within the error of 32-bit float
/// arithmetic, as a fader scaled in floats gives it, else [number] itself. The
/// error allowed is two float steps of the number's own size, and never near
/// half a step.
double _onStep(ValueKind kind, double number) {
  final scale = pow(10, kind.decimals);
  final scaled = number * scale;
  if (!scaled.isFinite) return number;
  final step = scaled.roundToDouble();
  final slack = min(scaled.abs() / (1 << 22), 0.01);
  return (scaled - step).abs() <= slack ? step / scale : number;
}

/// [argument] as a number of [kind], or null when it is none, out of the range
/// or between two steps.
num? _numberOf(ValueKind kind, Object? argument) {
  final int? steps;
  switch (argument) {
    // As a double: a huge whole number must not wrap round into the range.
    case final num n:
      steps = kind.stepsOf(_onStep(kind, n.toDouble()));
    case final String s when s.length <= _longestNumber:
      steps = kind.parse(_withoutClosingZeros(s.trim()));
    default:
      steps = null;
  }
  return steps != null && kind.holds(steps) ? kind.toNumber(steps) : null;
}
