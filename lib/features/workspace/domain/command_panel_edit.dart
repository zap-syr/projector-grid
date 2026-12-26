/// The edits of a [CommandPanel] as pure functions: each returns a new panel
/// and leaves its argument alone. An id that matches nothing returns the
/// panel as it is. The functions that add something take an optional `id`
/// for tests; by default [nextPanelId] gives it.
library;

import 'command_library/library_entry.dart';
import 'command_library/library_osc.dart';
import 'command_panel.dart';
import 'custom_command.dart';
import 'id_numbers.dart';
import 'panel_icons.dart';

final RegExp _idNumber = RegExp(r'-(\d+)$');

/// A new id with [prefix] (`p`, `c`, `i`), one that nothing in the panel has
/// or had.
String nextPanelId(CommandPanel panel, String prefix) =>
    newPanelIds(panel, prefix).first;

/// Such ids one after the other, for several parts at once.
Iterable<String> newPanelIds(CommandPanel panel, String prefix) {
  final ids = [
    for (final p in panel.pages) ...[
      p.id,
      for (final c in p.cards) ...[c.id, for (final i in c.items) i.id],
    ],
  ];
  return newIdNumbers([
    for (final id in ids)
      if (id.startsWith('$prefix-'))
        ?int.tryParse(_idNumber.firstMatch(id)?.group(1) ?? ''),
  ]).map((n) => '$prefix-$n');
}

// ---- Pages ----

CommandPanel addPage(CommandPanel panel, String name, {String? id}) {
  final newId = id ?? nextPanelId(panel, 'p');
  return panel.copyWith(
    page: newId,
    pages: [
      ...panel.pages,
      PanelPage(id: newId, name: name.trim()),
    ],
  );
}

CommandPanel renamePage(CommandPanel panel, String pageId, String name) =>
    _mapPage(panel, pageId, (p) => p.copyWith(name: name.trim()));

/// Removes a page with its cards. The last page cannot be deleted. When the
/// shown page goes, the one before it (the first when it was first) is shown.
CommandPanel deletePage(CommandPanel panel, String pageId) {
  final index = panel.pages.indexWhere((p) => p.id == pageId);
  if (index < 0 || panel.pages.length == 1) return panel;
  final pages = [...panel.pages]..removeAt(index);
  final shown = panel.page == pageId
      ? pages[index == 0 ? 0 : index - 1].id
      : panel.page;
  return panel.copyWith(page: shown, pages: pages);
}

/// Moves a page in the order: [newIndex] is the place in the list once the
/// page is out of it.
CommandPanel movePage(CommandPanel panel, int oldIndex, int newIndex) {
  final pages = [...panel.pages];
  final moved = pages.removeAt(oldIndex);
  pages.insert(newIndex, moved);
  return panel.copyWith(pages: pages);
}

CommandPanel showPage(CommandPanel panel, String pageId) =>
    panel.pages.any((p) => p.id == pageId)
    ? panel.copyWith(page: pageId)
    : panel;

// ---- Cards ----

CommandPanel addCard(
  CommandPanel panel,
  String pageId,
  String title, {
  String icon = kDefaultPanelIcon,
  String? id,
}) {
  final newId = id ?? nextPanelId(panel, 'c');
  return _mapPage(
    panel,
    pageId,
    (p) => p.copyWith(
      cards: [
        ...p.cards,
        PanelCard(id: newId, title: title.trim(), icon: icon),
      ],
    ),
  );
}

CommandPanel renameCard(CommandPanel panel, String cardId, String title) =>
    _mapCard(panel, cardId, (c) => c.copyWith(title: title.trim()));

CommandPanel deleteCard(CommandPanel panel, String cardId) => _mapPages(
  panel,
  (p) => p.copyWith(
    cards: [
      for (final c in p.cards)
        if (c.id != cardId) c,
    ],
  ),
);

/// Moves a card to [toIndex] of the page [toPageId]; the page may be another
/// one. [toIndex] is the place in the target list once the card is out of it.
CommandPanel moveCard(
  CommandPanel panel,
  String cardId,
  String toPageId,
  int toIndex,
) {
  PanelCard? moved;
  for (final p in panel.pages) {
    for (final c in p.cards) {
      if (c.id == cardId) moved = c;
    }
  }
  if (moved == null || !panel.pages.any((p) => p.id == toPageId)) return panel;
  final without = deleteCard(panel, cardId);
  return _mapPage(without, toPageId, (p) {
    final cards = [...p.cards];
    cards.insert(toIndex.clamp(0, cards.length), moved!);
    return p.copyWith(cards: cards);
  });
}

CommandPanel setCardIcon(CommandPanel panel, String cardId, String icon) =>
    _mapCard(panel, cardId, (c) => c.copyWith(icon: icon));

CommandPanel setCardCollapsed(
  CommandPanel panel,
  String cardId,
  bool collapsed,
) => _mapCard(panel, cardId, (c) => c.copyWith(collapsed: collapsed));

/// Collapses or expands every card of a page.
CommandPanel setAllCollapsed(
  CommandPanel panel,
  String pageId,
  bool collapsed,
) => _mapPage(
  panel,
  pageId,
  (p) => p.copyWith(
    cards: [for (final c in p.cards) c.copyWith(collapsed: collapsed)],
  ),
);

// ---- Items ----

/// The items that hold an OSC name, with the page they are on, in panel order.
/// An item of a newer version keeps its name, so no other one ever takes it.
Iterable<({String name, PanelItem item, PanelPage page})> _oscHolders(
  CommandPanel panel,
) sync* {
  for (final page in panel.pages) {
    for (final card in page.cards) {
      for (final item in card.items) {
        final name = item.isUnknownEntry ? item.unknownJson!['osc'] : item.osc;
        if (name is String && name.isNotEmpty) {
          yield (name: name, item: item, page: page);
        }
      }
    }
  }
}

/// The OSC names in use by the Library items of every page.
Set<String> takenOscNames(CommandPanel panel) => {
  for (final holder in _oscHolders(panel)) holder.name,
};

/// Why a text cannot be the OSC name of an item.
enum OscNameProblem {
  /// Something other than a to z, 0 to 9 and the hyphen.
  character,

  /// Two hyphens in a row.
  doubleHyphen,

  /// The name of another Library item.
  taken,

  empty,

  /// A hyphen at the start or the end.
  edgeHyphen;

  /// Whether the name is what a good one passes through while it is typed:
  /// nothing to complain about before the user says it is done.
  bool get unfinished => this == empty || this == edgeHyphen;
}

/// What stops a text from being an item's OSC name; [item] and [page] say who
/// holds a taken one.
class OscNameIssue {
  const OscNameIssue(this.problem, {this.item, this.page});

  final OscNameProblem problem;
  final PanelItem? item;
  final PanelPage? page;
}

final RegExp _notInOscName = RegExp('[^a-z0-9-]');

/// The one rule for an OSC name typed by the user: null when [name] can be the
/// name of the Library item [itemId] (its own name can), else what is wrong
/// with it. A good name is exactly one that `CustomCommand.slugOf` leaves as
/// it is, the rule a stored name is read back with.
OscNameIssue? oscNameIssue(CommandPanel panel, String itemId, String name) {
  if (name.contains(_notInOscName)) {
    return const OscNameIssue(OscNameProblem.character);
  }
  if (name.contains('--')) {
    return const OscNameIssue(OscNameProblem.doubleHyphen);
  }
  for (final holder in _oscHolders(panel)) {
    if (holder.name == name && holder.item.id != itemId) {
      return OscNameIssue(
        OscNameProblem.taken,
        item: holder.item,
        page: holder.page,
      );
    }
  }
  if (name.isEmpty) return const OscNameIssue(OscNameProblem.empty);
  if (name.startsWith('-') || name.endsWith('-')) {
    return const OscNameIssue(OscNameProblem.edgeHyphen);
  }
  return null;
}

/// Adds a Library entry to the end of a card (or at [index]), with the OSC
/// name made from its label (the label given, else the entry's name), and
/// `-2`, `-3` and so on when that is taken. The name is made once: a later
/// rename of the label leaves it as it is.
CommandPanel addEntryItem(
  CommandPanel panel,
  String cardId,
  LibraryEntry entry, {
  PanelShow show = PanelShow.dropdown,
  PanelSend send = PanelSend.withSet,
  String? label,
  int? index,
  String? id,
}) {
  final item = PanelItem(
    id: id ?? nextPanelId(panel, 'i'),
    entry: entry.id,
    label: label,
    show: show,
    send: send,
  );
  return _insertItem(
    panel,
    cardId,
    item.copyWith(osc: uniqueSlug(item.oscBase, takenOscNames(panel))),
    index,
  );
}

/// Changes the OSC name of a Library item on purpose. Null when [oscNameIssue]
/// has something against [name], or the item is not a Library item the panel
/// can change; the item's own name is accepted.
CommandPanel? setItemOsc(CommandPanel panel, String itemId, String name) {
  final item = _findItem(panel, itemId);
  if (item == null || item.isRaw || item.isUnknownEntry) return null;
  if (oscNameIssue(panel, itemId, name) != null) return null;
  if (name == item.osc) return panel;
  return _mapItem(panel, itemId, (i) => i.copyWith(osc: name));
}

/// Sets or clears (null or empty) the label that replaces the entry's name.
CommandPanel renameItem(CommandPanel panel, String itemId, String? label) {
  final text = label?.trim();
  return _mapItem(
    panel,
    itemId,
    (i) => i.isUnknownEntry
        ? i
        : i.copyWith(label: text == null || text.isEmpty ? null : text),
  );
}

CommandPanel removeItem(CommandPanel panel, String itemId) => _mapCards(
  panel,
  (c) => c.copyWith(
    items: [
      for (final i in c.items)
        if (i.id != itemId) i,
    ],
  ),
);

/// Moves an item to [toIndex] of the card [toCardId] (any page); [toIndex] is
/// the place in the target list once the item is out of it.
CommandPanel moveItem(
  CommandPanel panel,
  String itemId,
  String toCardId,
  int toIndex,
) {
  final moved = _findItem(panel, itemId);
  if (moved == null || _findCard(panel, toCardId) == null) return panel;
  return _insertItem(removeItem(panel, itemId), toCardId, moved, toIndex);
}

CommandPanel setItemShow(CommandPanel panel, String itemId, PanelShow show) =>
    _mapItem(
      panel,
      itemId,
      (i) => i.isUnknownEntry ? i : i.copyWith(show: show),
    );

CommandPanel setItemSend(CommandPanel panel, String itemId, PanelSend send) =>
    _mapItem(
      panel,
      itemId,
      (i) => i.isUnknownEntry ? i : i.copyWith(send: send),
    );

/// Sets the options a Choice item offers; null shows all of them.
CommandPanel setItemOptions(
  CommandPanel panel,
  String itemId,
  List<String>? options,
) => _mapItem(
  panel,
  itemId,
  (i) => i.isUnknownEntry ? i : i.copyWith(options: options),
);

CommandPanel setItemPick(CommandPanel panel, String itemId, String? pick) =>
    _mapItem(
      panel,
      itemId,
      (i) => i.isUnknownEntry ? i : i.copyWith(pick: pick),
    );

/// Remembers the number of a Value item, in the steps of its kind; null
/// leaves it without one.
CommandPanel setItemValue(CommandPanel panel, String itemId, int? value) =>
    _mapItem(
      panel,
      itemId,
      (i) => i.isUnknownEntry ? i : i.copyWith(value: value),
    );

// ---- Raw commands ----

/// Whether [slug] is the OSC slug of a raw command anywhere in the panel
/// other than [exceptRawId].
bool rawSlugExists(CommandPanel panel, String slug, {String? exceptRawId}) =>
    panel.rawCommands.any(
      (c) => c.oscSlug == slug && (exceptRawId == null || c.id != exceptRawId),
    );

/// Adds a raw command to the end of a card. Null when its slug is already
/// taken by another raw command, on any page, so the OSC addresses stay
/// unique.
CommandPanel? addRawItem(
  CommandPanel panel,
  String cardId,
  String name,
  String command, {
  required String rawId,
  String? id,
}) {
  final raw = CustomCommand(
    id: rawId,
    name: name.trim(),
    command: command.trim(),
  );
  if (rawSlugExists(panel, raw.oscSlug)) return null;
  return _insertItem(
    panel,
    cardId,
    PanelItem(id: id ?? nextPanelId(panel, 'i'), raw: raw),
    null,
  );
}

/// Adds a raw command to the card titled `Custom`: the first one on any page,
/// or a new one at the end of the first page when there is none. Null on a
/// slug clash.
CommandPanel? addRawToCustomCard(
  CommandPanel panel,
  String name,
  String command, {
  required String rawId,
}) {
  var target = panel;
  String? cardId;
  for (final p in panel.pages) {
    for (final c in p.cards) {
      if (c.title == kCustomCardTitle && cardId == null) cardId = c.id;
    }
  }
  if (cardId == null) {
    cardId = nextPanelId(panel, 'c');
    target = addCard(
      panel,
      panel.pages.first.id,
      kCustomCardTitle,
      icon: 'code',
      id: cardId,
    );
  }
  return addRawItem(target, cardId, name, command, rawId: rawId);
}

/// Changes the name and command of the raw command [rawId]. Null on a slug
/// clash with another raw command.
CommandPanel? updateRawItem(
  CommandPanel panel,
  String rawId,
  String name,
  String command,
) {
  final raw = CustomCommand(
    id: rawId,
    name: name.trim(),
    command: command.trim(),
  );
  if (rawSlugExists(panel, raw.oscSlug, exceptRawId: rawId)) return null;
  return _mapItems(panel, (i) => i.raw?.id == rawId ? i.copyWith(raw: raw) : i);
}

CommandPanel removeRawItem(CommandPanel panel, String rawId) => _mapCards(
  panel,
  (c) => c.copyWith(
    items: [
      for (final i in c.items)
        if (i.raw?.id != rawId) i,
    ],
  ),
);

/// Moves the raw command [rawId] so that it stands at [newIndex] of the list
/// of every raw command in panel order, once it is out of that list. The item
/// goes into the card of the raw command it now precedes, right before it; at
/// the end of the list it goes right after the last raw command. Entry items
/// never move, so the flat order is exactly what was asked for.
CommandPanel moveRawToIndex(CommandPanel panel, String rawId, int newIndex) {
  final moved = [
    for (final c in panel.pages.expand((p) => p.cards))
      for (final i in c.items)
        if (i.raw?.id == rawId) i,
  ];
  if (moved.isEmpty) return panel;
  // Already there: the item keeps its card.
  final from = panel.rawCommands.indexWhere((c) => c.id == rawId);
  if (from == newIndex) return panel;
  final without = removeRawItem(panel, rawId);
  final rest = [
    for (final c in without.pages.expand((p) => p.cards))
      for (final i in c.items)
        if (i.raw != null) i,
  ];
  if (rest.isEmpty) return panel;
  final at = newIndex.clamp(0, rest.length);
  final anchor = at == rest.length ? rest.last : rest[at];
  for (final card in without.pages.expand((p) => p.cards)) {
    final position = card.items.indexWhere((i) => i.id == anchor.id);
    if (position >= 0) {
      return _insertItem(
        without,
        card.id,
        moved.first,
        at == rest.length ? position + 1 : position,
      );
    }
  }
  return panel;
}

// ---- Helpers ----

/// The item [itemId] on any page, or null when it is gone.
PanelItem? findPanelItem(CommandPanel panel, String itemId) =>
    _findItem(panel, itemId);

PanelItem? _findItem(CommandPanel panel, String itemId) {
  for (final p in panel.pages) {
    for (final c in p.cards) {
      for (final i in c.items) {
        if (i.id == itemId) return i;
      }
    }
  }
  return null;
}

PanelCard? _findCard(CommandPanel panel, String cardId) {
  for (final p in panel.pages) {
    for (final c in p.cards) {
      if (c.id == cardId) return c;
    }
  }
  return null;
}

CommandPanel _insertItem(
  CommandPanel panel,
  String cardId,
  PanelItem item,
  int? index,
) => _mapCard(panel, cardId, (c) {
  final items = [...c.items];
  items.insert(
    index == null ? items.length : index.clamp(0, items.length),
    item,
  );
  return c.copyWith(items: items);
});

CommandPanel _mapPages(CommandPanel panel, PanelPage Function(PanelPage) f) =>
    panel.copyWith(pages: [for (final p in panel.pages) f(p)]);

CommandPanel _mapPage(
  CommandPanel panel,
  String pageId,
  PanelPage Function(PanelPage) f,
) => _mapPages(panel, (p) => p.id == pageId ? f(p) : p);

CommandPanel _mapCards(CommandPanel panel, PanelCard Function(PanelCard) f) =>
    _mapPages(panel, (p) => p.copyWith(cards: [for (final c in p.cards) f(c)]));

CommandPanel _mapCard(
  CommandPanel panel,
  String cardId,
  PanelCard Function(PanelCard) f,
) => _mapCards(panel, (c) => c.id == cardId ? f(c) : c);

CommandPanel _mapItems(CommandPanel panel, PanelItem Function(PanelItem) f) =>
    _mapCards(panel, (c) => c.copyWith(items: [for (final i in c.items) f(i)]));

CommandPanel _mapItem(
  CommandPanel panel,
  String itemId,
  PanelItem Function(PanelItem) f,
) => _mapItems(panel, (i) => i.id == itemId ? f(i) : i);
