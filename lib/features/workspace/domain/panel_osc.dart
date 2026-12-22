/// The OSC side of the panel: what a `panel/` address and its argument ask of
/// it. Pure. The command itself comes from [resolvePanelSend], the same rule
/// the Web API uses.
library;

import 'command_library/library_entry.dart';
import 'command_library/library_osc.dart';
import 'command_panel.dart';
import 'panel_send.dart';

/// The words of a Step in a path: `up` is its plus, `down` its minus.
const String kOscStepUp = 'up';
const String kOscStepDown = 'down';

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

  /// The argument that chose the command, as it arrived; null when the path
  /// alone chose it.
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
/// OSC name of a Library item.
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
  String? argument;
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
        optionId = given is String ? _optionNamed(choice, given) : null;
      case final ValueKind number:
        value = _numberOf(number, given);
      case StepKind():
        step = given == kStepPlus || given == kStepMinus
            ? given! as String
            : null;
      case ActionKind():
        break; // excluded above
    }
    argument = '$given';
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
          argument: argument,
          keepNewest: kind is! StepKind && kind is! ActionKind,
        )
      : null;
}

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

String? _switchWord(Object? argument) => switch (argument) {
  true => kToggleOn,
  false => kToggleOff,
  final num n when n == 1 => kToggleOn,
  final num n when n == 0 => kToggleOff,
  final String s when s.toLowerCase() == kToggleOn => kToggleOn,
  final String s when s.toLowerCase() == kToggleOff => kToggleOff,
  _ => null,
};

/// Zeros that end a fraction: `40.0` states the same number as `40`.
final RegExp _closingZeros = RegExp(r'([.,]\d*?)0+$');

/// [argument] as a number of [kind], or null when it is none, out of the range
/// or between two steps.
num? _numberOf(ValueKind kind, Object? argument) {
  final int? steps;
  switch (argument) {
    // As a double: a huge whole number must not wrap round into the range.
    case final num n:
      steps = kind.stepsOf(n.toDouble());
    case final String s:
      steps = kind.parse(
        s.trim().replaceFirstMapped(_closingZeros, (m) => m[1]!),
      );
    default:
      steps = null;
  }
  return steps != null && kind.holds(steps) ? kind.toNumber(steps) : null;
}
