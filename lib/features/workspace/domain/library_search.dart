/// What the Command Library dialog lists and how it searches: pure, so the
/// rules are tested without a widget.
library;

import 'command_library/library_catalog.dart';
import 'command_library/library_entry.dart';

/// The id of the `Raw command` row, which opens the command form instead of
/// adding a Library entry.
const String kRawCommandEntryId = 'raw-command';

/// The `Raw command` row of the Advanced category. It is listed with the
/// Library but is not one of its entries: a raw item carries its own command,
/// so it has no place in the catalog a saved panel refers to.
const LibraryEntry kRawCommandEntry = LibraryEntry(
  id: kRawCommandEntryId,
  name: 'Raw command',
  description:
      'Sends a command string you type, with an OSC address of its own.',
  category: LibraryCategory.advanced,
  kind: ActionKind(''),
);

bool isRawCommandEntry(LibraryEntry entry) => entry.id == kRawCommandEntryId;

/// The small kind label of a row and of the detail's subtitle. A typed
/// string is a `Command`: it is not one of the catalog's actions.
String libraryKindLabel(LibraryEntry entry) {
  if (isRawCommandEntry(entry)) return 'Command';
  return switch (entry.kind) {
    ChoiceKind() => 'Choice',
    ToggleKind() => 'Toggle',
    ActionKind() => 'Action',
    ValueKind() => 'Value',
    StepKind() => 'Step',
  };
}

/// Every row the dialog lists: the catalog in its order, then `Raw command`.
/// The rail's counts are taken from this whole list and never change.
final List<LibraryEntry> kLibraryRows = [...kLibraryCatalog, kRawCommandEntry];

/// The words of a search text: lower case, split on white space.
List<String> libraryQueryWords(String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// The rows of [rows] that match [query] within [category] (every category
/// when null), in list order. Every word of the query has to appear in the
/// row's name, description or category, ignoring case, so `memory` finds the
/// rows that talk about a memory and `lens save` finds the one that says
/// both.
List<LibraryEntry> searchLibrary(
  Iterable<LibraryEntry> rows,
  String query, {
  LibraryCategory? category,
}) {
  final words = libraryQueryWords(query);
  return [
    for (final e in rows)
      if (category == null || e.category == category)
        if (libraryEntryMatches(e, words)) e,
  ];
}

/// Whether [e] holds every one of [words] (see [libraryQueryWords]).
bool libraryEntryMatches(LibraryEntry e, List<String> words) {
  final haystack = '${e.name} ${e.description} ${e.category.label}'
      .toLowerCase();
  return words.every(haystack.contains);
}

/// Which of the found commands the user most likely means by [query], as an
/// index in [names], the names each of them goes by: the one with that very
/// name, else the first with a name that starts with it, else the first.
/// Ignores case and outer spaces.
int bestNameMatch(List<List<String>> names, String query) {
  final text = query.trim().toLowerCase();
  int first(bool Function(String name) test) =>
      names.indexWhere((all) => all.any((name) => test(name.toLowerCase())));
  final equal = first((name) => name == text);
  if (equal >= 0) return equal;
  final starting = first((name) => name.startsWith(text));
  return starting >= 0 ? starting : 0;
}

/// How many rows each category holds, and `null` for all of them. Taken from
/// [rows] as they are given, so the rail shows the whole Library whatever the
/// search or the support switch says.
Map<LibraryCategory?, int> libraryCategoryCounts(Iterable<LibraryEntry> rows) {
  final counts = <LibraryCategory?, int>{null: 0};
  for (final c in LibraryCategory.values) {
    counts[c] = 0;
  }
  for (final e in rows) {
    counts[null] = counts[null]! + 1;
    counts[e.category] = counts[e.category]! + 1;
  }
  return counts;
}

/// [rows] grouped by category in rail order; categories without a row are
/// left out.
List<(LibraryCategory, List<LibraryEntry>)> groupLibraryByCategory(
  Iterable<LibraryEntry> rows,
) => [
  for (final c in LibraryCategory.values)
    if (rows.any((e) => e.category == c))
      (
        c,
        [
          for (final e in rows)
            if (e.category == c) e,
        ],
      ),
];

/// The `(start, end)` ranges of [text] that hold one of [words], ignoring
/// case, merged where they touch or overlap: what the list marks in a name.
List<(int, int)> libraryMatchRanges(String text, List<String> words) {
  final lower = text.toLowerCase();
  final spans = <(int, int)>[];
  for (final w in words) {
    var from = 0;
    while (true) {
      final i = lower.indexOf(w, from);
      if (i < 0) break;
      spans.add((i, i + w.length));
      from = i + w.length;
    }
  }
  spans.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final s in spans) {
    if (merged.isNotEmpty && s.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, s.$2 > last.$2 ? s.$2 : last.$2));
    } else {
      merged.add(s);
    }
  }
  return merged;
}

/// The result count shown inside the search field: `1 result`, `4 results`.
String libraryResultCount(int count) =>
    count == 1 ? '1 result' : '$count results';
