import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_osc.dart';

void main() {
  group('uniqueSlug', () {
    test('keeps a free name', () {
      expect(uniqueSlug('gamma', {'other'}), 'gamma');
    });

    test('adds -2, then -3, to a taken one', () {
      expect(uniqueSlug('gamma', {'gamma'}), 'gamma-2');
      expect(uniqueSlug('gamma', {'gamma', 'gamma-2'}), 'gamma-3');
    });

    test('an empty name reads as item', () {
      expect(uniqueSlug('', {}), 'item');
      expect(uniqueSlug('', {'item'}), 'item-2');
    });
  });

  group('optionSlugOf', () {
    test('makes a plain slug of a word', () {
      expect(optionSlugOf('Cinema'), 'cinema');
      expect(optionSlugOf('Memory 1'), 'memory-1');
      expect(optionSlugOf('Front, desk'), 'front-desk');
    });

    test('drops a dot between letters and digits', () {
      expect(optionSlugOf('Rec.709'), 'rec709');
      expect(optionSlugOf('Rec.2020'), 'rec2020');
      expect(optionSlugOf('DICOM sim.'), 'dicom-sim');
    });

    test('turns a dot between two digits into a hyphen', () {
      expect(optionSlugOf('2.2'), '2-2');
      expect(optionSlugOf('0.5 s'), '0-5-s');
      expect(optionSlugOf('10.0 s'), '10-0-s');
    });

    test('reads a ratio and a lamp group', () {
      expect(optionSlugOf('16:9'), '16-9');
      expect(optionSlugOf('Lamp 1/4'), 'lamp-1-4');
    });
  });

  group('optionOscSlugs', () {
    test('names the options of an entry from their labels', () {
      final slugs = optionOscSlugs(
        libraryEntryById('picture-mode')!.kind as ChoiceKind,
      );
      expect(slugs['cinema'], 'cinema');
      expect(slugs['rec-709'], 'rec709');
      expect(slugs['dicom-sim'], 'dicom-sim');
    });

    test('the lamp sets that share a label are told apart', () {
      final slugs = optionOscSlugs(
        libraryEntryById('lamp-select')!.kind as ChoiceKind,
      );
      expect(slugs['dual'], 'dual');
      expect(slugs['dual-lamps'], 'dual-lamps');
      expect(slugs['lamp-1'], 'lamp-1');
      expect(slugs['only-lamp-1'], 'only-lamp-1');
    });

    test('only an option whose label is taken is named by its id', () {
      final changed = <String>[];
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is! ChoiceKind) continue;
        final slugs = optionOscSlugs(kind);
        for (final o in kind.options) {
          if (slugs[o.id] != optionSlugOf(o.label)) {
            changed.add('${e.id} ${o.label}: ${slugs[o.id]}');
          }
        }
      }
      expect(changed, [
        'lamp-select Dual: dual-lamps',
        'lamp-select Lamp 1: only-lamp-1',
        'lamp-select Lamp 2: only-lamp-2',
        'lamp-select Single: single-lamp',
      ]);
    });

    test('are unique within every entry and are slugs', () {
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is! ChoiceKind) continue;
        final slugs = optionOscSlugs(kind);
        expect(slugs, hasLength(kind.options.length), reason: e.id);
        expect(slugs.values.toSet(), hasLength(slugs.length), reason: e.id);
        for (final s in slugs.values) {
          expect(s, matches(RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')), reason: e.id);
        }
      }
    });
  });
}
