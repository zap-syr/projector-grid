import 'command_panel.dart';
import 'custom_command.dart';

/// The panel a first start builds: the cards the General tab's System page
/// used to hold, with the picks it started on, and a `Custom` card with the
/// user's custom commands (same ids, names, commands and order, so every OSC
/// address and every scheduled task that names one keeps matching).
CommandPanel buildMigratedPanel(List<CustomCommand> customCommands) {
  var item = 0;
  // The OSC name comes from the entry's name, as it does for an item added
  // later.
  PanelItem entry(String entryId, {String? pick}) {
    final base = PanelItem(id: 'i-${++item}', entry: entryId, pick: pick);
    return base.copyWith(osc: base.oscBase);
  }

  final cards = <PanelCard>[
    PanelCard(
      id: 'c-1',
      title: 'Picture',
      icon: 'image',
      items: [
        entry('picture-mode', pick: 'standard'),
        entry('quad-pixel-drive'),
      ],
    ),
    PanelCard(
      id: 'c-2',
      title: 'Display',
      icon: 'desktop',
      items: [
        entry('back-color', pick: 'blue'),
        entry('startup-logo', pick: 'default-logo'),
        entry('projection-method', pick: 'front-desk'),
      ],
    ),
    PanelCard(
      id: 'c-3',
      title: 'Shutter fade',
      icon: 'visibility_off',
      items: [
        entry('shutter-fade-in', pick: 'off'),
        entry('shutter-fade-out', pick: 'off'),
      ],
    ),
    if (customCommands.isNotEmpty)
      PanelCard(
        id: 'c-4',
        title: kCustomCardTitle,
        icon: 'code',
        items: [
          for (final c in customCommands) PanelItem(id: 'i-${++item}', raw: c),
        ],
      ),
  ];
  return CommandPanel(
    page: 'p-1',
    pages: [PanelPage(id: 'p-1', name: 'Panel', cards: cards)],
  );
}
