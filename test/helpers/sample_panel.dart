import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';

/// A two-page panel with every kind of item: a dropdown, an On / Off pair,
/// buttons, an action, a dangerous choice, a raw command, an item of an entry
/// this version does not know, a number with and without one remembered, a
/// step, a folded card and a card with an icon key no version knows. The page
/// shown is the second one.
const samplePanel = CommandPanel(
  page: 'p-2',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Picture',
          icon: 'image',
          items: [
            PanelItem(
              id: 'i-1',
              entry: 'picture-mode',
              pick: 'cinema',
              osc: 'picture-mode',
            ),
            PanelItem(
              id: 'i-2',
              entry: 'quad-pixel-drive',
              label: 'QPD',
              osc: 'qpd',
            ),
            PanelItem(id: 'i-3', entry: 'status-key', osc: 'status-screen'),
          ],
        ),
        PanelCard(
          id: 'c-2',
          title: 'Lens',
          icon: 'lens',
          items: [
            PanelItem(
              id: 'i-4',
              entry: 'lens-memory-load',
              show: PanelShow.buttons,
              options: ['memory-1', 'memory-2', 'gone'],
              osc: 'lens-memory-load',
            ),
            PanelItem(
              id: 'i-5',
              entry: 'lens-memory-save',
              pick: 'memory-9',
              osc: 'lens-memory-save',
            ),
          ],
        ),
        PanelCard(
          id: 'c-3',
          title: 'Signal',
          icon: 'input',
          collapsed: true,
          items: [PanelItem(id: 'i-6', entry: 'auto-setup', osc: 'auto-setup')],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Setup',
      cards: [
        PanelCard(
          id: 'c-4',
          title: 'Display',
          icon: 'desktop',
          items: [
            PanelItem(
              id: 'i-7',
              entry: 'projection-method',
              pick: 'front-desk',
              osc: 'projection-method',
            ),
            PanelItem(
              id: 'i-8',
              raw: CustomCommand(
                id: '1734',
                name: 'House look',
                command: 'VXX:LOPI2=+00500',
              ),
            ),
            PanelItem(
              id: 'i-9',
              entry: 'from-a-newer-version',
              unknownJson: {
                'id': 'i-9',
                'entry': 'from-a-newer-version',
                'label': 'Newer thing',
                'command': 'ZZZ:SECRET',
              },
            ),
          ],
        ),
        PanelCard(
          id: 'c-6',
          title: 'Levels',
          icon: 'tune',
          items: [
            PanelItem(
              id: 'i-10',
              entry: 'contrast',
              value: 40,
              osc: 'contrast',
            ),
            PanelItem(id: 'i-11', entry: 'hlg-system-gamma', osc: 'hlg-gamma'),
            PanelItem(id: 'i-12', entry: 'periphery-focus', osc: 'periphery'),
          ],
        ),
        PanelCard(id: 'c-5', title: 'Other', icon: 'no-such-icon'),
      ],
    ),
  ],
);
