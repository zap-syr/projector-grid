import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/confirm_wording.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/panel_button_layout.dart';

/// A fit rule where a label of [chars] characters or fewer fits when [perRow]
/// share the row, like a measured width would.
bool Function(String, int) _fitsBy(Map<int, int> charsPerRow) =>
    (label, perRow) => label.length <= (charsPerRow[perRow] ?? 0);

void main() {
  group('panelButtonLabel', () {
    test('a lens memory reads as its number', () {
      expect(panelButtonLabel('Memory 1'), '1');
      expect(panelButtonLabel('Memory 10'), '10');
    });

    test('any other label is kept', () {
      expect(panelButtonLabel('Blue'), 'Blue');
      expect(panelButtonLabel('Memory'), 'Memory');
      expect(panelButtonLabel('Memory 3 of 5'), 'Memory 3 of 5');
    });
  });

  group('panelButtonsPerRow', () {
    test('three labels that fit share one row', () {
      expect(panelButtonsPerRow(['Off', 'Low', 'High'], (_, _) => true), 3);
    });

    test('four or more labels that fit take four a row', () {
      final labels = [for (var i = 1; i <= 7; i++) 'Mode $i'];
      expect(panelButtonsPerRow(labels, (_, _) => true), 4);
    });

    test('Back color steps down to two when Default logo does not fit', () {
      final fits = _fitsBy({4: 5, 3: 9, 2: 20});
      expect(panelButtonsPerRow(['Blue', 'Black', 'Default logo'], fits), 2);
    });

    test('it steps down one at a time and stops at the first that fits', () {
      final fits = _fitsBy({4: 4, 3: 9, 2: 20});
      expect(
        panelButtonsPerRow([
          'Dynamic',
          'Natural',
          'Standard',
          'Cinema',
          'Graphic',
        ], fits),
        3,
      );
    });

    test('one name that does not fit at two a row puts every button on its '
        'own', () {
      final fits = _fitsBy({4: 4, 3: 9, 2: 17, 1: 40});
      const long = 'Ultra short throw zoom';
      expect(panelButtonsPerRow(['Normal', long], fits), 1);
      expect(
        panelButtonsPerRow(['Normal', 'Ultra short throw', long], fits),
        1,
      );
      expect(panelButtonsPerRow(['a', 'b', 'c', 'd', long], fits), 1);
      expect(panelButtonsPerRow(['a', 'b', 'c', 'd', 'e', 'f', long], fits), 1);
    });

    test('two names that fit at two a row stay side by side', () {
      final fits = _fitsBy({2: 17, 1: 40});
      expect(panelButtonsPerRow(['Normal', 'Ultra short throw'], fits), 2);
      expect(
        panelButtonsPerRow(['Normal', 'Ultra short throw', 'Off'], fits),
        2,
      );
    });

    test('one is the least, even for labels that fit nowhere', () {
      expect(
        panelButtonsPerRow(['A long label', 'Another one'], (_, _) => false),
        1,
      );
      expect(panelButtonsPerRow(['a', 'b', 'c', 'd'], (_, _) => false), 1);
    });

    test('a single button takes its own row', () {
      expect(panelButtonsPerRow(['Only'], (_, _) => false), 1);
      expect(panelButtonsPerRow(['Only'], (_, _) => true), 1);
    });

    test('ten one or two character labels take five a row', () {
      final labels = [
        for (var i = 1; i <= 10; i++) panelButtonLabel('Memory $i'),
      ];
      expect(labels, ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10']);
      expect(panelButtonsPerRow(labels, (_, _) => true), 5);
    });

    test('fewer short labels than five share the row between them', () {
      expect(panelButtonsPerRow(['1', '2', '3'], (_, _) => true), 3);
    });

    test('one three character label keeps the row at four', () {
      expect(
        panelButtonsPerRow(['1', '2', '3', '4', '100'], (_, _) => true),
        4,
      );
    });
  });

  group('panelButtonsOffered', () {
    test('six words at two a row are offered', () {
      expect(panelButtonsOffered(6, 2), isTrue);
    });

    test('seven words at two a row are not', () {
      expect(panelButtonsOffered(7, 2), isFalse);
    });

    test('more than six need three or more in a row', () {
      expect(panelButtonsOffered(7, 3), isTrue);
      expect(panelButtonsOffered(9, 4), isTrue);
    });

    test('ten short labels at five a row are offered', () {
      expect(panelButtonsOffered(10, 5), isTrue);
    });

    test('ten word labels that fall to two a row are not', () {
      expect(panelButtonsOffered(10, 2), isFalse);
    });

    test('eleven are never offered', () {
      expect(panelButtonsOffered(11, 5), isFalse);
      expect(panelButtonsOffered(11, 3), isFalse);
      expect(panelButtonsOffered(kMaxPanelButtons + 1, 5), isFalse);
    });

    test('none are not offered', () {
      expect(panelButtonsOffered(0, 4), isFalse);
    });

    test('one is offered', () {
      expect(panelButtonsOffered(1, 1), isTrue);
    });
  });

  group('the Library entries the panel shows as buttons', () {
    test('lens memory load has ten options and a Load button', () {
      final e = libraryEntryById('lens-memory-load')!;
      final kind = e.kind as ChoiceKind;
      expect(kind.options, hasLength(kMaxPanelButtons));
      expect(kind.sendLabel, 'Load');
    });
  });

  group('panelEntryWording', () {
    test('an ordinary entry asks by the entry group and names the pick', () {
      final e = libraryEntryById('picture-mode')!;
      final w = panelEntryWording(
        entry: e,
        what: 'Picture mode: Cinema',
        button: 'Set',
      );
      expect(w.kind, ConfirmKind.panel);
      expect(w.alwaysAsks, isFalse);
      expect(w.group, ConfirmGroup.customCommands);
      expect(w.single, 'Picture mode: Cinema?');
      expect(w.many(3), 'Picture mode: Cinema on 3 projectors?');
      expect(w.button, 'Set');
      expect(w.warningAt(1), isNull);
      expect(w.warningAt(3), isNull);
    });

    test('a dangerous entry always asks, in red, with its risk line', () {
      final e = libraryEntryById('projection-method')!;
      final w = panelEntryWording(
        entry: e,
        what: 'Projection method: Rear, desk',
        button: 'Set',
      );
      expect(w.kind, ConfirmKind.panelDangerous);
      expect(w.alwaysAsks, isTrue);
      expect(w.destructive, isTrue);
      expect(
        w.warningAt(1),
        'The picture flips on the projector until it is set back.',
      );
      expect(
        w.warningAt(4),
        'The picture flips on every projector below until it is set back.',
      );
    });

    test('every dangerous entry has a risk line that says what goes wrong', () {
      final dangerous = [
        for (final e in kLibraryCatalog)
          if (e.dangerous) e,
      ];
      expect(dangerous.map((e) => e.id), [
        'digital-link-mode',
        'lens-memory-save',
        'mps-mode',
        'lamp-select',
        'projection-method',
        'screen-setting',
        'image-rotation',
      ]);
      for (final e in dangerous) {
        final w = panelEntryWording(entry: e, what: e.name, button: 'Set');
        for (final n in [1, 5]) {
          final line = w.warningAt(n);
          expect(line, isNotNull, reason: e.id);
          expect(line, endsWith('.'), reason: e.id);
          expect(line, isNot(contains('{')), reason: e.id);
          expect(line, isNot(equals(e.description)), reason: e.id);
        }
      }
    });

    test('the risk lines name the target count and the picked option', () {
      String risk(String id, int n, {String? option}) => panelEntryWording(
        entry: libraryEntryById(id)!,
        what: id,
        button: 'Set',
        option: option,
      ).warningAt(n)!;
      expect(
        risk('lens-memory-save', 1, option: 'Memory 3'),
        'Overwrites the lens position stored in Memory 3.',
      );
      expect(
        risk('screen-setting', 1),
        'The image area changes on the projector.',
      );
      expect(
        risk('screen-setting', 2),
        'The image area changes on every projector below.',
      );
      expect(
        risk('image-rotation', 3),
        'The picture turns on every projector below until it is set back.',
      );
      expect(
        risk('digital-link-mode', 1),
        'A wrong mode drops the picture from the Digital Link input.',
      );
      expect(
        risk('mps-mode', 1),
        'A wrong role breaks the sync of the projector array.',
      );
      expect(risk('lamp-select', 1), 'Fewer lamps make the picture darker.');
    });

    test('a lens memory load warns that the lens moves and asks by the lens '
        'group', () {
      final e = libraryEntryById('lens-memory-load')!;
      final w = panelEntryWording(
        entry: e,
        what: 'Lens memory load: Memory 2',
        button: 'Load',
      );
      expect(w.kind, ConfirmKind.panelLens);
      expect(w.group, ConfirmGroup.lensHome);
      expect(w.warning, 'The lens will move.');
      expect(w.button, 'Load');
    });

    test('the lens throw type asks as a panel command and says nothing of the '
        'lens moving', () {
      final w = panelEntryWording(
        entry: libraryEntryById('lens-throw-type')!,
        what: 'Lens throw type: Normal',
        button: 'Set',
      );
      expect(w.kind, ConfirmKind.panel);
      expect(w.group, ConfirmGroup.customCommands);
      expect(w.warningAt(1), isNull);
    });
  });
}
