import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/domain/panel_import.dart';
import 'package:projector_grid/features/workspace/domain/panel_import_words.dart';

/// A page with one card of [commands] commands, the first [custom] of them
/// custom ones; no card at all with null.
PanelPage _page(String name, int? commands, {int custom = 0}) => PanelPage(
  id: 'p-$name',
  name: name,
  cards: [
    if (commands != null)
      PanelCard(
        id: 'c-$name',
        title: 'Card',
        items: [
          for (var i = 0; i < commands; i++)
            i < custom
                ? PanelItem(
                    id: 'i-$name-$i',
                    raw: CustomCommand(
                      id: '$i',
                      name: 'Look $i',
                      command: 'ABC:$i',
                    ),
                  )
                : PanelItem(
                    id: 'i-$name-$i',
                    entry: 'freeze',
                    osc: 'freeze-${i + 1}',
                  ),
        ],
      ),
  ],
);

CommandPanel _panel(List<PanelPage> pages) =>
    CommandPanel(page: pages.first.id, pages: pages);

String _said(PanelImportChange c) =>
    c.rest.startsWith(',') ? '${c.lead}${c.rest}' : '${c.lead} ${c.rest}';

List<String> _add(List<PanelPage> own, List<PanelPage> file) {
  final panel = _panel(own);
  return [
    for (final c in addPagesChanges(
      panel,
      addPanelFile(panel, PanelFile(_panel(file))),
    ))
      _said(c),
  ];
}

void main() {
  test('a file is summed up in one line', () {
    String summary(List<PanelPage> pages) =>
        panelFileSummary(PanelFile(_panel(pages)));
    expect(
      summary([_page('A', 9, custom: 4), _page('B', 12)]),
      '2 pages, 21 commands, 4 of them custom',
    );
    expect(summary([_page('A', 3)]), '1 page, 3 commands, none of them custom');
    expect(summary([_page('A', 1, custom: 1)]), '1 page, 1 custom command');
    expect(summary([_page('A', 1)]), '1 page, 1 command, not custom');
    expect(summary([_page('A', null)]), '1 page, no commands');
  });

  test('and each of its pages', () {
    expect(panelPageSummary(_page('A', 9)), '1 card, 9 commands');
    expect(panelPageSummary(_page('A', 1)), '1 card, 1 command');
    expect(panelPageSummary(_page('A', 0)), '1 card, no commands');
    expect(panelPageSummary(_page('A', null)), 'no cards');
  });

  test('one of a thing reads as one', () {
    expect(customCommandsHeading(1), (
      '1 custom command',
      'Run sends it to the projectors exactly as written here',
    ));
    expect(unreadPartsHeading(1), (
      '1 part cannot be read',
      'It is left out, everything else is imported',
    ));
    expect(unknownCommandsHeading(1), (
      '1 command is not available in this version',
      'It is imported and stays grey until the app is updated',
    ));
  });

  test('an add names the page that gets a number', () {
    expect(
      _add(
        [_page('Show', 2), _page('Setup', 0)],
        [_page('Show', 1), _page('Lobby', 3), _page('Rear', 0)],
      ),
      [
        '3 pages come after your own 2, Show is added as Show 2',
        'Your own pages and their OSC names stay as they are',
        '3 OSC names are taken, the added ones get a number, such as -2',
      ],
    );
  });

  test('or how many do, and reads right with one of everything', () {
    expect(
      _add(
        [_page('Show', 1), _page('Setup', 0)],
        [_page('Show', 0), _page('Setup', 0)],
      ).first,
      '2 pages come after your own 2, 2 of them get a number',
    );
    expect(_add([_page('Show', 1)], [_page('Lobby', 1)]), [
      '1 page comes after your own page',
      'Your own page and its OSC names stay as they are',
      '1 OSC name is taken, the added one gets a number, such as -2',
    ]);
    expect(
      _add([_page('Show', 0)], [_page('Lobby', 1)]).last,
      'No OSC name is taken, the added ones stay as in the file',
    );
  });

  test('a replace says what goes', () {
    String said(List<PanelPage> own) => _said(replacePanelChange(_panel(own)));
    expect(
      said([_page('A', 9), _page('B', 5)]),
      'Your 2 pages, 14 commands and their OSC names are removed',
    );
    expect(
      said([_page('A', 1)]),
      'Your page, 1 command and their OSC names are removed',
    );
    expect(said([_page('A', 0)]), 'Your page is removed');
    expect(said([_page('A', 0), _page('B', 0)]), 'Your 2 pages are removed');
  });
}
