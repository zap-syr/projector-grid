import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';

/// A panel with every kind of item an OSC address can name, one card per kind
/// of thing. OSC names: `status-screen`, `qpd`, `lens-memory-load` (buttons
/// with only two options), `contrast`, `volume`, `audio-balance`,
/// `hdr-hlg-system-gamma`, `periphery-focus`, `volume-up-down`, plus the raw
/// command `House look`.
CommandPanel oscPanel() {
  var panel = addCard(CommandPanel.empty(), 'p-1', 'All', id: 'c-1');
  for (final (entry, label) in <(String, String?)>[
    ('status-key', null),
    ('quad-pixel-drive', 'QPD'),
    ('lens-memory-load', null),
    ('contrast', null),
    ('volume', null),
    ('balance', null),
    ('hlg-system-gamma', null),
    ('periphery-focus', null),
    ('volume-step', null),
  ]) {
    panel = addEntryItem(
      panel,
      'c-1',
      libraryEntryById(entry)!,
      label: label,
      show: entry == 'lens-memory-load'
          ? PanelShow.buttons
          : PanelShow.dropdown,
    );
  }
  final memory = panel.pages.first.cards.first.items[2];
  panel = setItemOptions(panel, memory.id, ['memory-1', 'memory-2']);
  return addRawItem(
    panel,
    'c-1',
    'House look',
    'VXX:LOPI2=+00500',
    rawId: 'r',
  )!;
}
