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

/// The item and option name a command; [label] reads `Picture mode: Cinema`,
/// `QPD: On` or the item's label alone.
class PanelSendResolved extends PanelSendResolution {
  final String command;
  final String label;

  const PanelSendResolved(this.command, this.label);
}

/// The request cannot be right for any panel: an option on an Action item, a
/// Toggle with a word other than `on` or `off`, a Choice with no option.
class PanelSendMalformed extends PanelSendResolution {
  const PanelSendMalformed();
}

/// The panel has no such item, or no such option on it: the page is showing
/// an older panel.
class PanelSendStale extends PanelSendResolution {
  const PanelSendStale();
}

/// The command that sending [itemId] with [optionId] runs. [optionId] is null
/// for an Action or a raw item, `on` or `off` for a Toggle and an option id
/// for a Choice.
PanelSendResolution resolvePanelSend(
  CommandPanel panel,
  String itemId,
  String? optionId,
) {
  final item = _find(panel, itemId);
  // An item of an entry this version does not know cannot be sent.
  if (item == null || item.isUnknownEntry) return const PanelSendStale();
  final label = panelItemLabel(item);

  final raw = item.raw;
  if (raw != null) {
    return optionId == null
        ? PanelSendResolved(raw.command, label)
        : const PanelSendMalformed();
  }

  final kind = item.libraryEntry!.kind;
  switch (kind) {
    case ActionKind(:final command):
      return optionId == null
          ? PanelSendResolved(command, label)
          : const PanelSendMalformed();
    case ToggleKind(:final on, :final off):
      return switch (optionId) {
        kToggleOn => PanelSendResolved(on, '$label: On'),
        kToggleOff => PanelSendResolved(off, '$label: Off'),
        _ => const PanelSendMalformed(),
      };
    case final ChoiceKind choice:
      if (optionId == null) return const PanelSendMalformed();
      final option = shownOptions(
        item,
        choice,
      ).where((o) => o.id == optionId).firstOrNull;
      return option == null
          ? const PanelSendStale()
          : PanelSendResolved(option.command, '$label: ${option.label}');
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
