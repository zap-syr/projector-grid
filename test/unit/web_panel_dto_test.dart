import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_api.dart' show Json;
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/dispatch_result.dart';
import 'package:projector_grid/features/workspace/domain/web_api_dto.dart';
import 'package:projector_grid/features/workspace/domain/web_panel_dto.dart';

import '../helpers/provider_harness.dart';
import '../helpers/sample_panel.dart';

void main() {
  List<PanelProjector> projectorsOf(List<String> models) => [
    for (final (i, model) in models.indexed) (id: '${i + 1}', model: model),
  ];
  final json = panelJson(
    samplePanel,
    projectorsOf(['PT-RQ35K', 'PT-RQ35K', 'PT-RZ970', 'Mystery']),
  );

  List<Json> maps(Object? list) => [for (final e in list! as List) e as Json];
  List<Json> pages() => maps(json['pages']);
  Json item(String id) {
    for (final page in pages()) {
      for (final card in maps(page['cards'])) {
        for (final i in maps(card['items'])) {
          if (i['id'] == id) return i;
        }
      }
    }
    fail('no item $id');
  }

  group('pages and cards', () {
    test('the pages, in order, and the page the app shows', () {
      expect(
        [for (final p in pages()) (p['id'], p['name'])],
        [('p-1', 'Show'), ('p-2', 'Setup')],
      );
      expect(json['page'], 'p-2');
    });

    test('a card: title, icon key, folded state', () {
      final cards = maps(pages().first['cards']);
      expect(
        [
          for (final c in cards)
            (c['id'], c['title'], c['icon'], c['collapsed']),
        ],
        [
          ('c-1', 'Picture', 'image', false),
          ('c-2', 'Lens', 'lens', false),
          ('c-3', 'Signal', 'input', true),
        ],
      );
    });

    test('an icon key no version knows goes out as it is', () {
      expect(maps(pages().last['cards']).last['icon'], 'no-such-icon');
    });

    test('a panel page the app shows that is gone reads as the first', () {
      const gone = CommandPanel(
        page: 'p-9',
        pages: [PanelPage(id: 'p-1', name: 'A')],
      );
      expect(panelJson(gone, const <PanelProjector>[])['page'], 'p-1');
    });
  });

  group('items', () {
    test('the kinds', () {
      expect(
        {
          for (final id in ['i-1', 'i-2', 'i-3', 'i-4', 'i-8', 'i-9'])
            id: item(id)['kind'],
        },
        {
          'i-1': 'choice',
          'i-2': 'toggle',
          'i-3': 'action',
          'i-4': 'choice',
          'i-8': 'raw',
          'i-9': 'unknown',
        },
      );
    });

    test('a label is the item\'s own, else its entry\'s name', () {
      expect(item('i-1')['label'], 'Picture mode');
      expect(item('i-2')['label'], 'QPD');
      expect(item('i-8')['label'], 'House look');
      expect(item('i-9')['label'], 'Newer thing');
    });

    test('a dropdown lists every option and says which the app picked', () {
      final i = item('i-1');
      expect(i['show'], 'dropdown');
      expect(maps(i['options']).first, {
        'id': 'dynamic',
        'label': 'Dynamic',
        'notOn': isEmpty,
      });
      final all = libraryEntryById('picture-mode')!.kind as ChoiceKind;
      expect(maps(i['options']), hasLength(all.options.length));
      expect(i['pick'], 'cinema');
      expect(i['sendLabel'], 'Set');
    });

    test('buttons list the stored subset, in order, without a gone id', () {
      final i = item('i-4');
      expect(i['show'], 'buttons');
      expect(
        [for (final o in maps(i['options'])) (o['id'], o['label'])],
        [('memory-1', 'Memory 1'), ('memory-2', 'Memory 2')],
      );
      expect(i['sendLabel'], 'Load');
    });

    test('buttons stored for twelve options go out as a dropdown with all '
        'twelve', () {
      const twelve = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'A',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'T',
                items: [
                  PanelItem(
                    id: 'i-1',
                    entry: 'shutter-fade-in',
                    show: PanelShow.buttons,
                  ),
                  PanelItem(
                    id: 'i-2',
                    entry: 'shutter-fade-in',
                    show: PanelShow.buttons,
                    options: ['off', '0-5s'],
                  ),
                  PanelItem(
                    id: 'i-3',
                    entry: 'shutter-fade-in',
                    options: ['off', '0-5s'],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final items = maps(
        maps(maps(panelJson(twelve, const [])['pages']).single['cards'])
            .single['items'],
      );
      expect(items[0]['show'], 'dropdown');
      expect(maps(items[0]['options']), hasLength(12));
      // A small stored subset stays buttons.
      expect(items[1]['show'], 'buttons');
      // A dropdown offers its subset and names the options left out.
      expect(items[2]['show'], 'dropdown');
      expect(
        [for (final o in maps(items[2]['options'])) o['id']],
        ['off', '0-5s'],
      );
      expect(maps(items[2]['hiddenOptions']), hasLength(10));
      expect(items[0].containsKey('hiddenOptions'), isFalse);
      expect(items[1].containsKey('hiddenOptions'), isFalse);
    });

    test('a pick the entry no longer has is no pick', () {
      expect(item('i-5')['pick'], 'memory-9');
      const stale = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'A',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'T',
                items: [
                  PanelItem(
                    id: 'i-1',
                    entry: 'picture-mode',
                    pick: 'no-such-mode',
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final i = maps(
        maps(maps(panelJson(stale, const [])['pages']).single['cards'])
            .single['items'],
      ).single;
      expect(i['pick'], isNull);
    });

    test('a toggle, an action and a raw item have no choice fields', () {
      for (final id in ['i-2', 'i-3', 'i-8', 'i-9']) {
        expect(item(id)['options'], isEmpty, reason: id);
        expect(item(id)['show'], isNull, reason: id);
        expect(item(id)['pick'], isNull, reason: id);
        expect(item(id)['sendLabel'], isNull, reason: id);
      }
    });

    test('the confirmation group: the command\'s own, else the panel\'s', () {
      expect(item('i-1')['confirm'], 'customCommands');
      expect(item('i-3')['confirm'], 'customCommands');
      expect(item('i-4')['confirm'], 'lensHome');
      expect(item('i-8')['confirm'], 'customCommands');
      expect(item('i-9')['confirm'], 'customCommands');
    });

    test('a value has its numbers as a person reads them, and Set', () {
      final contrast = item('i-10');
      expect(contrast['kind'], 'value');
      expect(contrast['sendLabel'], 'Set');
      expect(contrast['steps'], isNull);
      expect(contrast['range'], {
        'min': 1,
        'max': 63,
        'step': 1,
        'decimals': 0,
        'start': 32,
        'value': 40,
      });
      // No number yet, and a range in hundredths.
      expect(item('i-11')['range'], {
        'min': 1.0,
        'max': 1.62,
        'step': 0.01,
        'decimals': 2,
        'start': 1.2,
        'value': null,
      });
    });

    test('a value says its look: too long a range stored as a slider is a '
        'number', () {
      const looks = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'A',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'T',
                items: [
                  PanelItem(id: 'i-1', entry: 'contrast'),
                  PanelItem(
                    id: 'i-2',
                    entry: 'contrast',
                    show: PanelShow.slider,
                  ),
                  PanelItem(
                    id: 'i-3',
                    entry: 'digital-zoom',
                    show: PanelShow.slider,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final items = maps(
        maps(maps(panelJson(looks, const [])['pages']).single['cards'])
            .single['items'],
      );
      expect([for (final i in items) i['show']], [null, 'slider', null]);
    });

    test('only a number that is sent without Set says so, with its entry', () {
      const sends = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'A',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'T',
                items: [
                  PanelItem(id: 'i-1', entry: 'contrast'),
                  PanelItem(
                    id: 'i-2',
                    entry: 'contrast',
                    send: PanelSend.atOnce,
                  ),
                  // Stored on what has no number: as with Set.
                  PanelItem(id: 'i-3', entry: 'qpd', send: PanelSend.atOnce),
                ],
              ),
            ],
          ),
        ],
      );
      final [withSet, atOnce, toggle] = maps(
        maps(maps(panelJson(sends, const [])['pages']).single['cards'])
            .single['items'],
      );
      expect(atOnce, {
        ...withSet,
        'id': 'i-2',
        'send': 'atOnce',
        'entry': 'contrast',
      });
      for (final other in [withSet, toggle]) {
        expect(other.keys, isNot(anyOf(contains('send'), contains('entry'))));
      }
    });

    test('a step has its two words and no send button', () {
      final step = item('i-12');
      expect(step['kind'], 'step');
      expect(step['steps'], {'minus': 'Near', 'plus': 'Far'});
      expect(step['range'], isNull);
      expect(step['sendLabel'], isNull);
    });

    test('an item says whether a projector can be asked for its value', () {
      bool has(String id) => item(id)['hasValue']! as bool;
      for (final id in ['i-1', 'i-2', 'i-7', 'i-10', 'i-11']) {
        expect(has(id), isTrue, reason: id);
      }
      // One that only does something, a save, a step, a raw and an unknown one.
      for (final id in ['i-3', 'i-5', 'i-8', 'i-9', 'i-12']) {
        expect(has(id), isFalse, reason: id);
      }
    });

    test('dangerous items say so, raw and unknown ones never', () {
      expect(item('i-5')['dangerous'], isTrue);
      expect(item('i-7')['dangerous'], isTrue);
      for (final id in ['i-1', 'i-2', 'i-3', 'i-4', 'i-8', 'i-9']) {
        expect(item(id)['dangerous'], isFalse, reason: id);
      }
    });
  });

  group('who is not sent what', () {
    Object? optionNotOn(String itemId, String optionId) =>
        maps(item(itemId)['options'])
            .firstWhere((o) => o['id'] == optionId)['notOn'];

    test('the series of each projector, null for a model not known', () {
      expect(json['series'], {
        '1': 'RQ35K',
        '2': 'RQ35K',
        '3': 'RZ970',
        '4': null,
      });
    });

    test('an entry names the series of the project that do not take it', () {
      // Quad Pixel Drive is on the RQ35K, not on the RZ970.
      expect(item('i-2')['notOn'], ['RZ970']);
      expect(item('i-4')['notOn'], ['RZ970']);
      expect(item('i-1')['notOn'], isEmpty);
    });

    test('an option names its own, with the entry\'s in them', () {
      expect(optionNotOn('i-1', 'cinema'), isEmpty);
      expect(optionNotOn('i-1', 'rec-709'), ['RQ35K']);
      expect(optionNotOn('i-1', 'digital-art'), ['RQ35K', 'RZ970']);
      expect(optionNotOn('i-4', 'memory-1'), ['RZ970']);
    });

    test('an option a series may work with is not one it is not sent', () {
      // Picture mode User: the RZ970 is sent it, though the Library does not
      // count it.
      expect(optionNotOn('i-1', 'user'), isEmpty);
    });

    test('the RZ990 and FRZ series are named where their lists lack it', () {
      final wall = panelJson(
        samplePanel,
        projectorsOf(['PT-RZ990', 'PT-FRZ55']),
      );
      final items = [
        for (final page in maps(wall['pages']))
          for (final card in maps(page['cards'])) ...maps(card['items']),
      ];
      Map<String, Object?> itemOf(String id) =>
          items.firstWhere((i) => i['id'] == id);
      Object? notOn(String itemId, String optionId) =>
          maps(itemOf(itemId)['options'])
              .firstWhere((o) => o['id'] == optionId)['notOn'];

      expect(wall['series'], {'1': 'RZ990', '2': 'FRZ55'});
      // Quad Pixel Drive is on neither.
      expect(itemOf('i-2')['notOn'], ['FRZ55', 'RZ990']);
      expect(notOn('i-1', 'cinema'), isEmpty);
      expect(notOn('i-1', 'user'), ['FRZ55', 'RZ990']);
    });

    test('a raw and an unknown item are not checked', () {
      expect(item('i-8')['notOn'], isEmpty);
      expect(item('i-9')['notOn'], isEmpty);
    });

    test('an empty project names nothing', () {
      final empty = panelJson(samplePanel, const []);
      expect(empty['series'], isEmpty);
      final first = maps(
        maps(maps(empty['pages']).first['cards']).first['items'],
      ).first;
      expect(first['notOn'], isEmpty);
    });
  });

  group('no command string', () {
    test(
      'none of the panel\'s commands is in the JSON, raw items included',
      () {
        final text = jsonEncode(json);
        final commands = <String>{
          // What an entry of a newer version stored.
          'ZZZ:SECRET',
          // The number the app's Contrast item shows.
          (libraryEntryById('contrast')!.kind as ValueKind).command(40),
          for (final raw in samplePanel.rawCommands) raw.command,
          for (final page in samplePanel.pages)
            for (final card in page.cards)
              for (final i in card.items) ...?i.libraryEntry?.commands,
        };
        expect(commands, contains('VXX:LOPI2=+00500'));
        expect(commands, contains('VPM:CIN'));
        expect(commands, contains('VXX:LNMI2=+00009'));
        // The step's two.
        expect(commands, containsAll(['LPN', 'LPF']));
        for (final command in commands) {
          expect(text, isNot(contains(command)), reason: command);
        }
      },
    );

    test('the result of a panel action names the item, not the command', () {
      final result = panelDispatchResultJson(
        const DispatchResult(command: 'VXX:LOPI2=+00500', ok: 2),
        item: 'i-8',
        label: 'House look',
        seq: 0,
      );
      expect(result['command'], 'i-8');
      expect(result['label'], 'House look');
      expect(result['summary'], 'House look - 2/2 OK');
      expect(jsonEncode(result), isNot(contains('LOPI2')));
    });

    test('the summary names the choice', () {
      final result = panelDispatchResultJson(
        DispatchResult(command: 'VPM:CIN', ok: 1, failed: [node('1')]),
        item: 'i-1',
        label: 'Picture mode: Cinema',
        seq: 0,
      );
      expect(
        result['summary'],
        'Picture mode: Cinema - 1/2 OK, 1 failed. Failed: Proj 1',
      );
    });
  });

  test('a change to the projectors\' series alone is a change', () {
    Json of(List<String> models) =>
        panelJson(samplePanel, projectorsOf(models));
    expect(samePanelJson(of(['PT-RQ35K']), of(['PT-RQ35K'])), isTrue);
    expect(
      samePanelJson(of(['PT-RQ35K']), of(['PT-RQ35K', 'PT-RZ970'])),
      isFalse,
    );
    // The model of a projector that was not known yet, and another model of
    // the same series.
    expect(samePanelJson(of(['-']), of(['PT-RZ970'])), isFalse);
    expect(samePanelJson(of(['PT-RZ970']), of(['PT-RZ770'])), isFalse);
  });
}
