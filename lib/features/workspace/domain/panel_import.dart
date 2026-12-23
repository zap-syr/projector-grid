/// What importing a panel file makes of the panel, as pure functions of the
/// panel in use and the file.
///
/// Every page, card, item and custom command of the file gets a new id that
/// the panel in use does not have, also when the file replaces it: what is
/// still open for an item (a pick that is not sent, a running step, a web page
/// that has not fetched the new panel) is kept by its id.
library;

import 'command_panel.dart';
import 'command_panel_edit.dart';
import 'custom_command.dart';
import 'panel_file.dart';
import 'raw_command_id.dart';

/// The panel after an import, and which names of the file it had to change:
/// those of pages the panel has too, and OSC names, each of which can be there
/// only once.
class PanelImport {
  const PanelImport({
    required this.panel,
    required this.pageCount,
    required this.renamedPages,
    required this.renamedOscCount,
  });

  final CommandPanel panel;

  /// The pages that came from the file.
  final int pageCount;

  final List<({String from, String to})> renamedPages;

  /// The OSC names that were taken, those of custom commands included.
  final int renamedOscCount;
}

/// The pages of [file] after those of [panel], of which nothing changes, with
/// the first one shown. The one empty page of a blank panel gives way to them.
PanelImport addPanelFile(CommandPanel panel, PanelFile file) {
  final own = panel.isBlank ? const <PanelPage>[] : panel.pages;
  final added = _fitted(panel, file.panel.pages, beside: own);
  return PanelImport(
    panel: CommandPanel(
      page: added.pages.first.id,
      pages: [...own, ...added.pages],
    ),
    pageCount: added.pages.length,
    renamedPages: added.renamedPages,
    renamedOscCount: added.renamedOscCount,
  );
}

/// The pages of [file] in place of those of [panel], with the page shown that
/// the file names. They keep their names, so a saved copy comes back as it
/// was; an OSC name changes only when the file has it twice.
PanelImport replaceWithPanelFile(CommandPanel panel, PanelFile file) {
  final pages = file.panel.pages;
  final fitted = _fitted(panel, pages, beside: const []);
  return PanelImport(
    panel: CommandPanel(
      page: fitted.pages[pages.indexOf(file.panel.currentPage)].id,
      pages: fitted.pages,
    ),
    pageCount: pages.length,
    renamedPages: fitted.renamedPages,
    renamedOscCount: fitted.renamedOscCount,
  );
}

/// [pages] with ids [panel] does not have and names that [beside] leaves free.
({
  List<PanelPage> pages,
  List<({String from, String to})> renamedPages,
  int renamedOscCount,
})
_fitted(
  CommandPanel panel,
  List<PanelPage> pages, {
  required List<PanelPage> beside,
}) {
  final own = CommandPanel(page: '', pages: beside);
  final items = [for (final p in pages) ...p.items];

  final pageNames = _freeNames(
    [for (final p in pages) p.name],
    {for (final p in beside) p.name},
    mayRepeat: true,
    numbered: (name, n) => '$name $n',
  );

  // What has a name first, so an item without one does not take it.
  final named = [
    for (final (index, item) in items.indexed)
      if (_oscOf(item) case final name?) (index: index, name: name),
  ];
  final unnamed = [
    for (final (index, item) in items.indexed)
      if (_oscOf(item) == null && !item.isRaw && !item.isUnknownEntry)
        (index: index, name: item.oscBase),
  ];
  final oscNames = _freeNames(
    [for (final i in named) i.name, for (final i in unnamed) i.name],
    takenOscNames(own),
    numbered: (name, n) => '$name-$n',
  );
  final oscByIndex = {
    for (final (at, i) in [...named, ...unnamed].indexed) i.index: oscNames[at],
  };

  final raws = [for (final i in items) ?i.raw];
  final rawNames = _freeNames(
    [for (final r in raws) r.name],
    {for (final r in own.rawCommands) r.oscSlug},
    keyOf: CustomCommand.slugOf,
    numbered: (name, n) => '$name $n',
  );

  final pageIds = _source(newPanelIds(panel, 'p'));
  final cardIds = _source(newPanelIds(panel, 'c'));
  final itemIds = _source(newPanelIds(panel, 'i'));
  final rawIds = _source(newRawCommandIds(panel));
  var item = 0;
  var raw = 0;
  PanelItem renewed(PanelItem i) => i.renewed(
    id: itemIds(),
    osc: oscByIndex[item++],
    raw: i.raw == null
        ? null
        : CustomCommand(
            id: rawIds(),
            name: rawNames[raw++],
            command: i.raw!.command,
          ),
  );

  return (
    pages: [
      for (final (index, p) in pages.indexed)
        PanelPage(
          id: pageIds(),
          name: pageNames[index],
          cards: [
            for (final c in p.cards)
              PanelCard(
                id: cardIds(),
                title: c.title,
                icon: c.icon,
                collapsed: c.collapsed,
                items: [for (final i in c.items) renewed(i)],
              ),
          ],
        ),
    ],
    renamedPages: [
      for (final (index, p) in pages.indexed)
        if (pageNames[index] != p.name) (from: p.name, to: pageNames[index]),
    ],
    renamedOscCount: [
      for (final (at, i) in named.indexed)
        if (oscNames[at] != i.name) i,
      for (final (at, r) in raws.indexed)
        if (rawNames[at] != r.name) r,
    ].length,
  );
}

/// The OSC name [item] has in the file, or null: a Library item's only when it
/// is a slug, that of a newer version's item as it is.
String? _oscOf(PanelItem item) {
  final name = item.isUnknownEntry ? item.unknownJson!['osc'] : item.osc;
  if (name is! String || name.isEmpty) return null;
  return item.isUnknownEntry || CustomCommand.slugOf(name) == name
      ? name
      : null;
}

/// [names] with a number on each one that is in [taken] or, unless a name
/// [mayRepeat], came before in the list. A name that is free is never given to
/// another one. Two names are the same when their [keyOf] is.
List<String> _freeNames(
  List<String> names,
  Set<String> taken, {
  required String Function(String name, int n) numbered,
  String Function(String name)? keyOf,
  bool mayRepeat = false,
}) {
  String key(String name) => keyOf == null ? name : keyOf(name);
  final used = {...taken};
  final free = [
    for (final name in names)
      used.add(key(name)) || mayRepeat && !taken.contains(key(name)),
  ];
  // Where the numbers of a name go on, for a file with thousands of doubles.
  final next = <String, int>{};
  String withNumber(String name) {
    var n = next[key(name)] ?? 2;
    while (!used.add(key(numbered(name, n)))) {
      n++;
    }
    next[key(name)] = n + 1;
    return numbered(name, n);
  }

  return [
    for (final (index, name) in names.indexed)
      free[index] ? name : withNumber(name),
  ];
}

String Function() _source(Iterable<String> ids) {
  final iterator = ids.iterator;
  return () => (iterator..moveNext()).current;
}
