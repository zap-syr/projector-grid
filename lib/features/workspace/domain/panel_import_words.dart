/// What the import dialog says about a panel file and about what an import
/// does to the panel in use, as pure functions.
library;

import 'command_panel.dart';
import 'panel_file.dart';
import 'panel_import.dart';

/// One consequence of an import: [lead] is set in bold before [rest], which
/// follows it directly when it starts with a comma.
typedef PanelImportChange = ({String lead, String rest});

String _count(int n, String one, [String? many]) =>
    n == 1 ? '1 $one' : '$n ${many ?? '${one}s'}';

String _commands(int n) => n == 0 ? 'no commands' : _count(n, 'command');

/// `3 pages, 21 commands, 4 of them custom`.
String panelFileSummary(PanelFile file) {
  final pages = _count(file.panel.pages.length, 'page');
  final commands = file.commandCount;
  final custom = file.customCommands.length;
  return switch ((commands, custom)) {
    (0, _) => '$pages, no commands',
    (1, 0) => '$pages, 1 command, not custom',
    (1, _) => '$pages, 1 custom command',
    (_, 0) => '$pages, $commands commands, none of them custom',
    _ => '$pages, $commands commands, $custom of them custom',
  };
}

/// What a page of the file holds: `3 cards, 9 commands`.
String panelPageSummary(PanelPage page) => page.cards.isEmpty
    ? 'no cards'
    : '${_count(page.cards.length, 'card')}, ${_commands(page.items.length)}';

/// The heading and the line under it for the custom commands of a file.
(String, String) customCommandsHeading(int n) => (
  _count(n, 'custom command'),
  'Run sends ${n == 1 ? 'it' : 'them'} to the projectors exactly as written '
      'here',
);

/// The same for the parts that cannot be read.
(String, String) unreadPartsHeading(int n) => (
  '${_count(n, 'part')} cannot be read',
  '${n == 1 ? 'It is' : 'They are'} left out, everything else is imported',
);

/// The same for the commands this version does not know.
(String, String) unknownCommandsHeading(int n) => (
  '${n == 1 ? '1 command is' : '$n commands are'} not available in this '
      'version',
  n == 1
      ? 'It is imported and stays grey until the app is updated'
      : 'They are imported and stay grey until the app is updated',
);

/// What [import] of a file does beside the pages of [own]: where its pages
/// come, that [own] stays, and what becomes of names that are taken.
List<PanelImportChange> addPagesChanges(CommandPanel own, PanelImport import) {
  final ownPages = own.pages.length;
  final renamed = import.renamedPages;
  final names = switch (renamed) {
    [] => '',
    [final r] => ', ${r.from} is added as ${r.to}',
    _ => ', ${renamed.length} of them get a number',
  };
  final osc = import.renamedOscCount;
  return [
    (
      lead: _count(import.pageCount, 'page'),
      rest:
          '${import.pageCount == 1 ? 'comes' : 'come'} after your own '
          '${ownPages == 1 ? 'page' : '$ownPages'}$names',
    ),
    ownPages == 1
        ? (lead: 'Your own page', rest: 'and its OSC names stay as they are')
        : (
            lead: 'Your own pages',
            rest: 'and their OSC names stay as they are',
          ),
    switch (osc) {
      0 => (
        lead: 'No OSC name is taken',
        rest: ', the added ones stay as in the file',
      ),
      1 => (
        lead: '1 OSC name is taken',
        rest: ', the added one gets a number, such as -2',
      ),
      _ => (
        lead: '$osc OSC names are taken',
        rest: ', the added ones get a number, such as -2',
      ),
    },
  ];
}

/// What replacing [own] removes: `Your 2 pages, 14 commands and their OSC
/// names are removed`.
PanelImportChange replacePanelChange(CommandPanel own) {
  final pages = own.pages.length;
  final commands = own.items.length;
  final lead = 'Your ${pages == 1 ? 'page' : '$pages pages'}';
  return commands == 0
      ? (lead: lead, rest: pages == 1 ? 'is removed' : 'are removed')
      : (
          lead: '$lead, ${_commands(commands)}',
          rest: 'and their OSC names are removed',
        );
}

/// Why nothing of a file can be imported, as sentences.
String panelFileRefusalText(PanelFileProblem problem) => switch (problem) {
  PanelFileProblem.cannotOpen =>
    'The file could not be read. Nothing was changed.',
  PanelFileProblem.notAPanel =>
    'The file is not a command panel of Projector Grid. Nothing was changed.',
  PanelFileProblem.newerVersion =>
    'The file was made by a newer version of Projector Grid. '
        'Update the app, then import it again. Nothing was changed.',
  PanelFileProblem.noPage => 'No page in the file could be read.',
};
