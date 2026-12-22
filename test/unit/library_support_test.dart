import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/library_search.dart';
import 'package:projector_grid/features/workspace/domain/library_support.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

LibraryEntry entry(String id) => libraryEntryById(id)!;

/// Twelve projectors: four RZ970 and eight RZ34K.
final twelve = [
  for (var i = 0; i < 4; i++) 'PT-RZ970',
  for (var i = 0; i < 8; i++) 'PT-RZ34K',
];

const panel = CommandPanel(
  page: 'p-2',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Picture',
          items: [PanelItem(id: 'i-1', entry: 'picture-mode')],
        ),
        PanelCard(id: 'c-2', title: 'Lens'),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Setup',
      cards: [
        PanelCard(
          id: 'c-3',
          title: 'Picture again',
          items: [
            PanelItem(id: 'i-2', entry: 'picture-mode'),
            PanelItem(id: 'i-3', entry: 'osd-memory'),
          ],
        ),
      ],
    ),
    PanelPage(id: 'p-3', name: 'Empty'),
  ],
);

void main() {
  test('the test models are the ones the lines are about', () {
    expect(seriesOf('PT-RZ970'), isNotNull);
    expect(seriesOf('PT-RZ34K'), isNotNull);
    expect(entrySupportsModel(entry('lens-memory-load'), 'PT-RZ970'), false);
    expect(entrySupportsModel(entry('lens-memory-load'), 'PT-RZ34K'), true);
  });

  group('against the project', () {
    test('an entry every projector lists reads All 12', () {
      final s = LibrarySupport.of(entry('picture-mode'), twelve);
      expect(s.badge, 'All 12');
      expect(s.projectLine, 'All 12 projectors in this project');
      expect(s.notOnLine, isNull);
      expect(s.hiddenBySwitch, isFalse);
    });

    test('some projectors read 8 of 12 and name the models left out', () {
      final s = LibrarySupport.of(entry('lens-memory-load'), twelve);
      expect(s.badge, '8 of 12');
      expect(s.projectLine, '8 of 12 projectors in this project');
      expect(s.notOnLine, 'Not on RZ970 (4 projectors)');
      expect(s.hiddenBySwitch, isFalse);
    });

    test('the models are grouped and a single projector is singular', () {
      final s = LibrarySupport.of(entry('lens-memory-load'), [
        'PT-RZ970',
        'PT-RZ970',
        'PT-RZ770',
        'PT-RZ34K',
      ]);
      expect(s.notOnLine, startsWith('Not on RZ970 (2 projectors), '));
      expect(s.notOnLine, endsWith('(1 projector)'));
      expect(
        LibrarySupport.of(entry('lens-memory-load'), [
          'PT-RZ970',
          'PT-RZ34K',
        ]).notOnLine,
        'Not on RZ970 (1 projector)',
      );
    });

    test('a project of one reads in the singular', () {
      expect(
        LibrarySupport.of(entry('picture-mode'), ['PT-RZ34K']).projectLine,
        'All 1 projector in this project',
      );
    });

    test('the switch hides an entry no known model lists', () {
      final onlyRz970 = ['PT-RZ970', 'PT-RZ970'];
      final s = LibrarySupport.of(entry('lens-memory-load'), onlyRz970);
      expect(s.supported, 0);
      expect(s.hiddenBySwitch, isTrue);
      expect(s.badge, '0 of 2');
    });

    test('with a model that lists it, nothing that model supports hides', () {
      final models = ['PT-RZ970', 'PT-RZ34K'];
      for (final e in kLibraryRows) {
        final s = LibrarySupport.of(e, models);
        if (entrySupportsModel(e, 'PT-RZ34K')) {
          expect(s.hiddenBySwitch, isFalse, reason: e.id);
        }
      }
    });

    test('an empty project hides nothing and has no badge or line', () {
      for (final e in kLibraryRows) {
        final s = LibrarySupport.of(e, const []);
        expect(s.hiddenBySwitch, isFalse, reason: e.id);
        expect(s.badge, isNull);
        expect(s.projectLine, isNull);
        expect(s.notOnLine, isNull);
      }
    });

    test('models that are not in the table are not checked', () {
      for (final e in kLibraryRows) {
        final s = LibrarySupport.of(e, ['Proj 1', 'Proj 2']);
        expect(s.hiddenBySwitch, isFalse, reason: e.id);
        expect(s.badge, isNull);
        expect(s.notOnLine, isNull);
      }
    });

    test(
      'a known model beside unknown ones counts the unknown as supported',
      () {
        final s = LibrarySupport.of(entry('lens-memory-load'), [
          'PT-RZ970',
          'Proj 2',
        ]);
        expect(s.badge, '1 of 2');
        expect(s.notOnLine, 'Not on RZ970 (1 projector)');
      },
    );

    test('the model label drops the PT- the projector answers with', () {
      expect(libraryModelLabel('PT-RZ970'), 'RZ970');
      expect(libraryModelLabel('pt-RZ34K'), 'RZ34K');
      expect(libraryModelLabel('RQ25KE'), 'RQ25KE');
    });
  });

  group('against the panel', () {
    test('where the panel has an entry, as Page / Card in panel order', () {
      expect(entryPlacements(panel, 'picture-mode'), [
        'Show / Picture',
        'Setup / Picture again',
      ]);
      expect(entryPlacements(panel, 'osd-memory'), ['Setup / Picture again']);
      expect(entryPlacements(panel, 'lens-memory-load'), isEmpty);
      expect(entryIdsOnPanel(panel), {'picture-mode', 'osd-memory'});
    });

    test('the default target is the named card, else the shown page first', () {
      expect(
        defaultLibraryTarget(panel, cardId: 'c-2'),
        const LibraryTarget('p-1', 'c-2'),
      );
      expect(defaultLibraryTarget(panel), const LibraryTarget('p-2', 'c-3'));
      expect(
        defaultLibraryTarget(panel, cardId: 'gone'),
        const LibraryTarget('p-2', 'c-3'),
      );
      expect(
        defaultLibraryTarget(panel.copyWith(page: 'p-3')),
        const LibraryTarget('p-3', null),
      );
    });

    test('a target that went away falls back', () {
      expect(
        validLibraryTarget(panel, const LibraryTarget('p-1', 'c-2')),
        const LibraryTarget('p-1', 'c-2'),
      );
      expect(
        validLibraryTarget(panel, const LibraryTarget('p-1', 'gone')),
        const LibraryTarget('p-1', 'c-1'),
      );
      expect(
        validLibraryTarget(panel, const LibraryTarget('gone', 'c-1')),
        const LibraryTarget('p-2', 'c-3'),
      );
    });

    test('the target reads Page / Card, a page without cards New card', () {
      expect(
        libraryTargetLabel(panel, const LibraryTarget('p-1', 'c-1')),
        'Show / Picture',
      );
      expect(
        libraryTargetLabel(panel, const LibraryTarget('p-3', null)),
        'Empty / New card...',
      );
    });
  });
}
