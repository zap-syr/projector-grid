/// The panel as the OSC reference page lists it. Pure.
library;

import 'command_library/library_entry.dart';
import 'command_library/library_osc.dart';
import 'command_panel.dart';
import 'panel_osc.dart';
import 'panel_send.dart';

/// One command of the panel on the reference page. [values] are the words its
/// address takes; where there are none, [note] says what it takes instead.
/// [page] and [card] tell two commands of one label apart.
typedef PanelOscLine = ({
  String name,
  String page,
  String card,
  String address,
  List<String> values,
  String? note,
});

/// The Library items of [panel], in panel order. A raw command has its address
/// under `custom/`, which the page explains on its own.
List<PanelOscLine> panelOscLines(CommandPanel panel) => [
  for (final page in panel.pages)
    for (final card in page.cards)
      for (final item in card.items)
        if (item.libraryEntry case final entry?)
          if (!item.isUnknownEntry)
            (
              name: panelItemLabel(item),
              page: page.name,
              card: card.title,
              address: panelOscAddress(item.osc!),
              values: panelOscValues(entry.kind),
              note: _note(entry.kind),
            ),
];

/// The words an item of [kind] takes in its address: every option of a choice,
/// also those without a button on the panel. None for an action, nor for a
/// number, which only an argument can carry.
List<String> panelOscValues(LibraryKind kind) => switch (kind) {
  ToggleKind() => const [kToggleOn, kToggleOff],
  final ChoiceKind choice => optionOscSlugs(choice).values.toList(),
  StepKind() => const [kOscStepUp, kOscStepDown],
  ActionKind() || ValueKind() => const [],
};

String? _note(LibraryKind kind) => switch (kind) {
  ActionKind() => 'None',
  final ValueKind number => 'Number, ${number.rangeText}, only as the argument',
  ToggleKind() || ChoiceKind() || StepKind() => null,
};
