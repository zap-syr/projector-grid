/// What a panel item sends, worked out from the stored panel alone: the Web
/// API gets an item id and an option id from a page and never a command, so
/// the command comes from here.
library;

import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'panel_button_layout.dart';

/// The ids of a Toggle's two buttons on the Web API.
const String kToggleOn = 'on';
const String kToggleOff = 'off';

/// The directions of a Step on the Web API.
const String kStepMinus = '-';
const String kStepPlus = '+';

/// The options a Choice item would get a button for: the stored subset in the
/// order the item stores it, every option when none is stored or none of the
/// stored ones is still there. An id the entry no longer has is left out.
List<LibraryOption> buttonOptionsOf(PanelItem item, ChoiceKind kind) {
  final subset = item.options;
  if (subset == null) return kind.options;
  final chosen = [for (final id in subset) ?kind.optionById(id)];
  return chosen.isEmpty ? kind.options : chosen;
}

/// How a Choice item is drawn: as the stored Buttons only while they number no
/// more than [kMaxPanelButtons], otherwise as a Dropdown with every option,
/// so an item stored as Buttons is never cut short.
PanelShow effectivePanelShow(PanelItem item, ChoiceKind kind) =>
    item.show == PanelShow.buttons &&
        buttonOptionsOf(item, kind).length <= kMaxPanelButtons
    ? PanelShow.buttons
    : PanelShow.dropdown;

/// The most numbers a range may have to be shown as a slider: on a longer one
/// a pixel is too many steps to pick a number.
const int kMaxSliderValues = 256;

/// Whether a number of [kind] may be shown as a slider.
bool panelSliderOffered(ValueKind kind) =>
    kind.max - kind.min + 1 <= kMaxSliderValues;

/// How a Value item is drawn: as the stored Slider only while its range allows
/// one, otherwise as a Number.
PanelShow effectiveValueShow(PanelItem item, ValueKind kind) =>
    panelSliderOffered(kind) ? item.show.on(kind) : PanelShow.number;

/// Whether [entry] may be sent at once, without Set: a number that changes
/// nothing of the installation, whose question must come every time.
bool panelAtOnceOffered(LibraryEntry entry) =>
    entry.kind is ValueKind && !entry.dangerous;

/// When [item] sends: at once only while its entry allows it.
PanelSend effectivePanelSend(PanelItem item) => switch (item.libraryEntry) {
  final entry? when panelAtOnceOffered(entry) => item.send,
  _ => PanelSend.withSet,
};

/// The options of a Choice item that the panel shows: every option for what
/// is drawn as a dropdown, the [buttonOptionsOf] for what is drawn as
/// buttons.
List<LibraryOption> shownOptions(PanelItem item, ChoiceKind kind) =>
    effectivePanelShow(item, kind) == PanelShow.buttons
    ? buttonOptionsOf(item, kind)
    : kind.options;

/// The text the panel shows for [item]: its own label, else the name of its
/// entry or of its raw command.
String panelItemLabel(PanelItem item) {
  final label = item.label;
  if (label != null) return label;
  if (item.raw != null) return item.raw!.name;
  final entry = item.libraryEntry;
  if (entry != null) return entry.name;
  final stored = item.unknownJson?['label'];
  return stored is String ? stored : item.entry ?? '';
}

/// The outcome of [resolvePanelSend].
sealed class PanelSendResolution {
  const PanelSendResolution();
}

/// The item and what was asked of it name a command; [label] reads
/// `Picture mode: Cinema`, `QPD: On`, `Contrast: 40`,
/// `Periphery focus: Near` or the item's label alone.
class PanelSendResolved extends PanelSendResolution {
  final String command;
  final String label;

  /// The Library entry and, for a Choice, the option that [command] is of, so
  /// the sender can skip the projectors that do not take them; null for a raw
  /// item.
  final LibraryEntry? entry;
  final LibraryOption? option;

  const PanelSendResolved(this.command, this.label, {this.entry, this.option});
}

/// The request cannot be right for any panel: an option on an Action item, a
/// Toggle with a word other than `on` or `off`, a Choice with no option, a
/// number that is not one of a Value item's, or anything a kind does not take.
class PanelSendMalformed extends PanelSendResolution {
  const PanelSendMalformed();
}

/// The panel has no such item, or no such option on it: the page is showing
/// an older panel.
class PanelSendStale extends PanelSendResolution {
  const PanelSendStale();
}

/// The command that sending [itemId] runs. [optionId] is `on` or `off` for a
/// Toggle and an option id for a Choice, [value] the number of a Value item as
/// a person reads it, [step] the direction of a Step ([kStepMinus] or
/// [kStepPlus]). An Action or a raw item takes none of them.
///
/// A Choice answers for the options its item shows, as a page only offers
/// those; with [everyOption] for every option of its entry, as an OSC address
/// can name any.
PanelSendResolution resolvePanelSend(
  CommandPanel panel,
  String itemId,
  String? optionId, {
  num? value,
  String? step,
  bool everyOption = false,
}) {
  final item = _find(panel, itemId);
  // An item of an entry this version does not know cannot be sent.
  if (item == null || item.isUnknownEntry) return const PanelSendStale();
  final label = panelItemLabel(item);

  final raw = item.raw;
  if (raw != null) {
    return optionId == null && value == null && step == null
        ? PanelSendResolved(raw.command, label)
        : const PanelSendMalformed();
  }
  final entry = item.libraryEntry!;
  final kind = entry.kind;
  return resolveEntrySend(
    entry,
    label: label,
    optionId: optionId,
    value: value,
    step: step,
    offered: kind is ChoiceKind && !everyOption
        ? shownOptions(item, kind)
        : null,
  );
}

/// The command that sending [entry] under the name [label] runs, for a panel
/// item or a scheduled task; [optionId], [value] and [step] as in
/// [resolvePanelSend]. [offered] limits a Choice to some of its options.
PanelSendResolution resolveEntrySend(
  LibraryEntry entry, {
  required String label,
  String? optionId,
  num? value,
  String? step,
  List<LibraryOption>? offered,
}) {
  if ([optionId, value, step].nonNulls.length > 1) {
    return const PanelSendMalformed();
  }
  final kind = entry.kind;
  // Only a Value takes a number, only a Step a direction.
  if ((value != null && kind is! ValueKind) ||
      (step != null && kind is! StepKind)) {
    return const PanelSendMalformed();
  }
  switch (kind) {
    case ActionKind(:final command):
      return optionId == null
          ? PanelSendResolved(command, label, entry: entry)
          : const PanelSendMalformed();
    case ToggleKind(:final on, :final off):
      return switch (optionId) {
        kToggleOn => PanelSendResolved(on, '$label: On', entry: entry),
        kToggleOff => PanelSendResolved(off, '$label: Off', entry: entry),
        _ => const PanelSendMalformed(),
      };
    case final ChoiceKind choice:
      if (optionId == null) return const PanelSendMalformed();
      final option = (offered ?? choice.options)
          .where((o) => o.id == optionId)
          .firstOrNull;
      return option == null
          ? const PanelSendStale()
          : PanelSendResolved(
              option.command,
              '$label: ${option.label}',
              entry: entry,
              option: option,
            );
    case final ValueKind number:
      final steps = number.stepsOf(value);
      return steps == null
          ? const PanelSendMalformed()
          : PanelSendResolved(
              number.command(steps),
              '$label: ${number.text(steps)}',
              entry: entry,
            );
    case StepKind(:final minus, :final plus):
      final chosen = switch (step) {
        kStepMinus => minus,
        kStepPlus => plus,
        _ => null,
      };
      return chosen == null
          ? const PanelSendMalformed()
          : PanelSendResolved(
              chosen.command,
              '$label: ${chosen.word}',
              entry: entry,
            );
  }
}

PanelItem? _find(CommandPanel panel, String itemId) {
  for (final page in panel.pages) {
    for (final card in page.cards) {
      for (final item in card.items) {
        if (item.id == itemId) return item;
      }
    }
  }
  return null;
}
