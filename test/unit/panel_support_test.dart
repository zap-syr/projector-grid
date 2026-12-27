import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

/// RQ35K has Quad Pixel Drive and lens memory, RZ570 has neither. Of the
/// picture modes, only the RQ35K has `user` and only the RZ570 `rec-709`.
const _rq = 'PT-RQ35K';
const _rz = 'PT-RZ570';

/// The model of the series the made-up entries below may work on.
const _may = 'PT-RZ970';

PanelTargets _targets(List<String> models) => PanelTargets([
  for (var i = 0; i < models.length; i++)
    (id: '${i + 1}', model: models[i], address: '192.168.0.${i + 1}'),
]);

List<String> _ids(PanelSupportNote note) => [for (final t in note.listed) t.id];

void main() {
  LibraryEntry entry(String id) => libraryEntryById(id)!;
  LibraryOption option(String id, String optionId) =>
      (entry(id).kind as ChoiceKind).optionById(optionId)!;

  group('projectorTakes', () {
    test('an entry the series lists, and one it does not', () {
      expect(projectorTakes(entry('quad-pixel-drive'), _rq), isTrue);
      expect(projectorTakes(entry('quad-pixel-drive'), _rz), isFalse);
    });

    test('an option narrows the entry', () {
      final mode = entry('picture-mode');
      final user = option('picture-mode', 'user');
      expect(projectorTakes(mode, _rz), isTrue);
      expect(projectorTakes(mode, _rz, user), isFalse);
      expect(projectorTakes(mode, _rq, user), isTrue);
    });

    test('an option does not widen an entry the series lacks', () {
      expect(
        projectorTakes(
          entry('lens-memory-load'),
          _rz,
          option('lens-memory-load', 'memory-1'),
        ),
        isFalse,
      );
    });

    test('a model that is not in the table takes everything', () {
      for (final model in const ['', 'Projector 3', 'PT-ZZ9999']) {
        expect(
          [
            for (final e in kLibraryCatalog) ...[
              if (!projectorTakes(e, model)) e.id,
              if (e.kind case final ChoiceKind kind)
                for (final o in kind.options)
                  if (!projectorTakes(e, model, o)) '${e.id} ${o.id}',
            ],
          ],
          isEmpty,
          reason: model,
        );
      }
    });

    test('a PT-RZ770 may take Picture mode User, listed or not', () {
      final mode = entry('picture-mode');
      final user = option('picture-mode', 'user');
      expect(user.supportsSeries('RZ770'), isFalse);
      expect(projectorTakes(mode, 'PT-RZ770', user), isTrue);
      for (final model in const ['PT-RZ970', 'PT-RZ670']) {
        expect(projectorTakes(mode, model, user), isTrue, reason: model);
      }
      expect(projectorTakes(mode, 'PT-RZ570', user), isFalse);
    });

    test('may work: the panel sends, the Library does not count it', () {
      const listedAndMay = LibraryEntry(
        id: 'x',
        name: 'X',
        description: 'X.',
        category: LibraryCategory.picture,
        series: {'RQ35K'},
        maySeries: {'RZ970'},
        kind: ChoiceKind([
          LibraryOption('a', 'A', 'A', series: {'RQ35K'}, maySeries: {'RZ970'}),
          LibraryOption('b', 'B', 'B', series: {'RQ35K'}),
          LibraryOption('c', 'C', 'C'),
        ]),
      );
      final [a, b, c] = (listedAndMay.kind as ChoiceKind).options;
      expect(projectorTakes(listedAndMay, _may), isTrue);
      expect(projectorTakes(listedAndMay, _may, a), isTrue);
      expect(projectorTakes(listedAndMay, _may, b), isFalse);
      expect(projectorTakes(listedAndMay, _may, c), isTrue);
      expect(projectorTakes(listedAndMay, _rz), isFalse);

      // The entry part has to hold as well.
      const other = LibraryEntry(
        id: 'y',
        name: 'Y',
        description: 'Y.',
        category: LibraryCategory.picture,
        series: {'RQ35K'},
        kind: ActionKind('Y'),
      );
      expect(projectorTakes(other, _may, a), isFalse);

      // What the Library's badge and lines ask.
      expect(entrySupportsModel(listedAndMay, _may), isFalse);
      expect(supportCount(listedAndMay, const [_may, _rq]), 1);
    });

    // By model: an entry it lists, one it does not, and an option it does not
    // have of an entry it lists.
    for (final (model, listed, unlisted, id, optionId) in const [
      ('PT-RZ990', 'contrast-sync', 'tv-system', 'picture-mode', 'user'),
      ('PT-FRQ60', 'audio-mute', 'contrast-sync', 'menu-mode', 'custom'),
      (
        'PT-FRQ50',
        'film-detection',
        'custom-masking',
        'dynamic-contrast',
        'mode-3',
      ),
      ('PT-FRZ60', 'closed-caption', 'backup-input', 'frame-response', 'fixed'),
      ('PT-FRZ55', 'backup-input', 'menu-mode', 'rgb-input-setting', 'video'),
    ]) {
      test('$model takes what its series lists, and no more', () {
        expect(projectorTakes(entry(listed), model), isTrue);
        expect(entrySupportsModel(entry(listed), model), isTrue);

        expect(projectorTakes(entry(unlisted), model), isFalse);
        expect(entrySupportsModel(entry(unlisted), model), isFalse);

        expect(projectorTakes(entry(id), model), isTrue);
        expect(projectorTakes(entry(id), model, option(id, optionId)), isFalse);
        expect(option(id, optionId).supportsSeries(seriesOf(model)), isFalse);
      });
    }

    test('a region suffix and an install variant are the base model', () {
      for (final model in const ['PT-RZ970E', 'PT-SRZ970C', 'rz970']) {
        expect(projectorTakes(entry('quad-pixel-drive'), model), isFalse);
      }
      expect(projectorTakes(entry('quad-pixel-drive'), 'PT-RQ35KE'), isTrue);
    });
  });

  group('panelItemSupport', () {
    const toggle = PanelItem(id: 'i', entry: 'quad-pixel-drive');

    PanelItemSupport of(PanelItem item, List<String> models) =>
        panelItemSupport(item, _targets(models));

    test('nothing without a selection, and nothing when all take it', () {
      expect(of(toggle, const []), PanelItemSupport.supported);
      expect(of(toggle, const [_rq, 'Unknown']), PanelItemSupport.supported);
    });

    test('a raw item and an unknown entry are never checked', () {
      const raw = PanelItem(
        id: 'r',
        raw: CustomCommand(id: '1', name: 'Mine', command: 'VXX:QPDI1=+00001'),
      );
      const unknown = PanelItem(
        id: 'u',
        entry: 'from-a-newer-version',
        unknownJson: {'entry': 'from-a-newer-version'},
      );
      expect(of(raw, const [_rz]), PanelItemSupport.supported);
      expect(of(unknown, const [_rz]), PanelItemSupport.supported);
    });

    test('part of the selection: the count and who is skipped', () {
      final support = of(toggle, const [_rq, _rz, _rq, _rz]);

      expect(support.disabled, isFalse);
      expect(support.note!.line, 'Not supported by 2 of 4 projectors');
      expect(support.note!.heading, 'Sent to 2; skipped on:');
      expect(_ids(support.note!), ['2', '4']);
      expect(support.note!.listed.first.address, '192.168.0.2');
      expect(support.note!.more, 0);
    });

    test('all of the selection: disabled, with no count', () {
      final support = of(toggle, const [_rz, _rz]);

      expect(support.disabled, isTrue);
      expect(support.note!.line, 'Not supported by the selected projectors');
      expect(support.note!.heading, 'Skipped on:');
      expect(_ids(support.note!), ['1', '2']);
    });

    test('one selected projector reads in the singular', () {
      expect(
        of(toggle, const [_rz]).note!.line,
        'Not supported by the selected projector',
      );
    });

    test('more than ten: the first ten and how many more', () {
      final support = of(toggle, [for (var i = 0; i < 17; i++) _rz, _rq]);

      expect(support.note!.line, 'Not supported by 17 of 18 projectors');
      expect(_ids(support.note!), [for (var i = 1; i <= 10; i++) '$i']);
      expect(support.note!.more, 7);
    });

    test('a dropdown speaks of the picked option', () {
      const item = PanelItem(id: 'i', entry: 'picture-mode', pick: 'user');
      final support = of(item, const [_rq, _rz]);

      expect(support.disabled, isFalse);
      expect(support.note!.line, 'Not supported by 1 of 2 projectors');
      expect(_ids(support.note!), ['2']);
      // Each option is taken by one of the two.
      expect(support.deadOptions, isNot(contains('user')));
      expect(support.deadOptions, isNot(contains('rec-709')));

      const standard = PanelItem(
        id: 'i',
        entry: 'picture-mode',
        pick: 'standard',
      );
      expect(of(standard, const [_rq, _rz]).note, isNull);
    });

    test('a picked option nobody takes leaves the dropdown enabled', () {
      const item = PanelItem(id: 'i', entry: 'picture-mode', pick: 'user');
      final support = of(item, const [_rz, _rz]);

      expect(support.disabled, isFalse);
      expect(support.deadOptions, contains('user'));
      expect(support.note!.line, 'Not supported by the selected projectors');
    });

    test('without a stored pick the first listed option is the pick', () {
      final kind = entry('projection-method').kind as ChoiceKind;
      const item = PanelItem(id: 'i', entry: 'projection-method');

      expect(panelPickedOption(item, kind, const {}).id, 'front-desk');
      expect(panelPickedOption(item, kind, {'front-desk'}).id, 'rear-desk');
      expect(
        panelPickedOption(item, kind, {for (final o in kind.options) o.id}).id,
        'front-desk',
      );
      expect(
        panelPickedOption(
          const PanelItem(id: 'i', entry: 'projection-method', pick: 'gone'),
          kind,
          const {},
        ).id,
        'front-desk',
      );
    });

    test('buttons count who lacks the entry', () {
      const item = PanelItem(
        id: 'i',
        entry: 'lens-memory-load',
        show: PanelShow.buttons,
      );
      final part = of(item, const [_rq, _rz]);
      expect(part.note!.line, 'Not supported by 1 of 2 projectors');
      expect(part.note!.heading, 'Sent to 1; skipped on:');
      expect(part.deadOptions, isEmpty);
      expect(part.disabled, isFalse);

      final all = of(item, const [_rz]);
      expect(all.disabled, isTrue);
      expect(all.deadOptions, hasLength(10));
    });

    test('buttons with some options missing on some projectors', () {
      const item = PanelItem(
        id: 'i',
        entry: 'picture-mode',
        show: PanelShow.buttons,
        options: ['standard', 'user', 'rec-709'],
      );
      final mixed = of(item, const [_rq, _rz, 'Unknown']);

      expect(mixed.disabled, isFalse);
      expect(mixed.deadOptions, isEmpty);
      expect(mixed.note!.line, 'Some options not on 2 of 3 projectors');
      expect(mixed.note!.heading, 'Some options skipped on:');
      expect(_ids(mixed.note!), ['1', '2']);

      final rz = of(item, const [_rz, _rz]);
      expect(rz.deadOptions, {'user'});
      expect(rz.note!.line, 'Some options not on the selected projectors');

      expect(
        of(item, const [_rz]).note!.line,
        'Some options not on the selected projector',
      );
    });

    test('buttons none of which works read as not supported', () {
      const item = PanelItem(
        id: 'i',
        entry: 'picture-mode',
        show: PanelShow.buttons,
        options: ['user'],
      );
      final two = of(item, const [_rz, _rz]);
      expect(two.disabled, isTrue);
      expect(two.deadOptions, {'user'});
      expect(two.note!.line, 'Not supported by the selected projectors');
      expect(two.note!.heading, 'Skipped on:');
      expect(_ids(two.note!), ['1', '2']);

      final one = of(item, const [_rz]);
      expect(one.note!.line, 'Not supported by the selected projector');

      // One button that works for somebody keeps the item on.
      final part = of(item, const [_rq, _rz]);
      expect(part.disabled, isFalse);
      expect(part.note!.line, 'Some options not on 1 of 2 projectors');
    });

    test('a dropdown none of whose options works is off as buttons are', () {
      const item = PanelItem(id: 'i', entry: 'picture-mode', options: ['user']);
      const buttons = PanelItem(
        id: 'i',
        entry: 'picture-mode',
        show: PanelShow.buttons,
        options: ['user'],
      );
      final two = of(item, const [_rz, _rz]);
      expect(two.disabled, isTrue);
      expect(two.deadOptions, {'user'});
      expect(two, of(buttons, const [_rz, _rz]));

      // One option that works for somebody keeps the item on.
      final part = of(item, const [_rq, _rz]);
      expect(part.disabled, isFalse);
      expect(part.note!.line, 'Not supported by 1 of 2 projectors');
    });

    test('only the shown options count for buttons', () {
      const item = PanelItem(
        id: 'i',
        entry: 'picture-mode',
        show: PanelShow.buttons,
        options: ['standard', 'cinema'],
      );
      expect(of(item, const [_rq, _rz]), PanelItemSupport.supported);
    });

    test('answers compare by value', () {
      expect(of(toggle, const [_rq, _rz]), of(toggle, const [_rq, _rz]));
      expect(of(toggle, const [_rq, _rz]), isNot(of(toggle, const [_rz, _rq])));
      expect(_targets(const [_rq]), _targets(const [_rq]));
      expect(_targets(const [_rq]), isNot(_targets(const [_rz])));
    });
  });
}
