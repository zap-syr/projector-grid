import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/library_search.dart';

List<String> ids(Iterable<LibraryEntry> rows) => [for (final e in rows) e.id];

void main() {
  group('the rows', () {
    test('are the 115 entries and Raw command, which is Advanced', () {
      expect(kLibraryRows, hasLength(116));
      expect(kLibraryRows.last.id, kRawCommandEntryId);
      expect(kLibraryRows.last.category, LibraryCategory.advanced);
      expect(isRawCommandEntry(kLibraryRows.last), isTrue);
      expect(isRawCommandEntry(kLibraryRows.first), isFalse);
    });

    test('count per category over the whole Library', () {
      final counts = libraryCategoryCounts(kLibraryRows);
      expect(counts[null], 116);
      expect(
        {for (final c in LibraryCategory.values) c.name: counts[c]},
        {
          'picture': 15,
          'displayAndOsd': 20,
          'shutter': 5,
          'inputAndSignal': 23,
          'lens': 7,
          'lightOutputAndSync': 3,
          'installationAndSystem': 10,
          'audio': 7,
          'threeD': 6,
          'pictureInPicture': 4,
          'advanced': 16,
        },
      );
    });
  });

  group('search', () {
    test('an empty or blank query lists every row', () {
      expect(searchLibrary(kLibraryRows, ''), hasLength(116));
      expect(searchLibrary(kLibraryRows, '   '), hasLength(116));
    });

    test('memory finds the rows that talk about a memory', () {
      expect(ids(searchLibrary(kLibraryRows, 'memory')), [
        'osd-memory',
        'sub-memory-changeover',
        'lens-memory-load',
        'lens-memory-save',
      ]);
    });

    test('every word has to match, in any of name, description, category', () {
      final results = searchLibrary(kLibraryRows, 'lens save');
      expect(ids(results), contains('lens-memory-save'));
      expect(ids(results), isNot(contains('lens-memory-load')));
      for (final e in results) {
        final text = '${e.name} ${e.description} ${e.category.label}'
            .toLowerCase();
        expect(text, contains('lens'));
        expect(text, contains('save'));
      }
      // One word from the name and one from the description.
      expect(ids(searchLibrary(kLibraryRows, 'Lens OVERWRITING')), [
        'lens-memory-save',
      ]);
    });

    test('a category label is searchable', () {
      final shutter = searchLibrary(kLibraryRows, 'shutter');
      expect(
        shutter.where((e) => e.category == LibraryCategory.shutter),
        hasLength(5),
      );
      expect(ids(searchLibrary(kLibraryRows, 'zzzz')), isEmpty);
    });

    test('a category narrows the rows', () {
      final lens = searchLibrary(
        kLibraryRows,
        '',
        category: LibraryCategory.lens,
      );
      // Both lens type entries are among them.
      expect(ids(lens), containsAll(['lens-type', 'lens-throw-type']));
      expect(lens.every((e) => e.category == LibraryCategory.lens), isTrue);
      expect(lens, hasLength(7));
      expect(
        ids(
          searchLibrary(kLibraryRows, 'memory', category: LibraryCategory.lens),
        ),
        ['lens-memory-load', 'lens-memory-save'],
      );
    });

    test('words are split on any white space and lower cased', () {
      expect(libraryQueryWords('  Lens\t Save '), ['lens', 'save']);
    });
  });

  group('the best name', () {
    const names = [
      ['Volume up / down'],
      ['Audio volume'],
      ['Volume'],
      ['Power standby', 'Standby'],
    ];

    test('equal first, then one that starts with the text, else the first', () {
      expect(bestNameMatch(names, 'volume'), 2);
      expect(bestNameMatch(names, 'vol'), 0);
      expect(bestNameMatch(names, 'audio'), 1);
      expect(bestNameMatch(names, 'down'), 0);
      expect(bestNameMatch(names, ''), 0);
    });

    test('ignores case and outer spaces, and takes any name of a command', () {
      expect(bestNameMatch(names, '  VOLUME '), 2);
      expect(bestNameMatch(names, 'standby'), 3);
      expect(bestNameMatch(names, 'power'), 3);
    });

    test('no two rows of the Library share a name', () {
      expect({
        for (final e in kLibraryRows) e.name.toLowerCase(),
      }, hasLength(kLibraryRows.length));
    });
  });

  group('grouping and marking', () {
    test('rows group by category in rail order, empty ones left out', () {
      final groups = groupLibraryByCategory(
        searchLibrary(kLibraryRows, 'memory'),
      );
      expect(
        [for (final (c, _) in groups) c],
        [
          LibraryCategory.displayAndOsd,
          LibraryCategory.inputAndSignal,
          LibraryCategory.lens,
        ],
      );
      expect(ids(groups.last.$2), ['lens-memory-load', 'lens-memory-save']);
    });

    test('match ranges cover every occurrence and merge overlaps', () {
      expect(libraryMatchRanges('Lens memory load', ['memory']), [(5, 11)]);
      expect(libraryMatchRanges('Lens memory load', ['lens', 'o']), [
        (0, 4),
        (8, 9),
        (13, 14),
      ]);
      expect(libraryMatchRanges('abcd', ['ab', 'bc']), [(0, 3)]);
      expect(libraryMatchRanges('abcd', []), isEmpty);
    });

    test('the result count reads in the singular and the plural', () {
      expect(libraryResultCount(1), '1 result');
      expect(libraryResultCount(0), '0 results');
      expect(libraryResultCount(4), '4 results');
    });
  });
}
