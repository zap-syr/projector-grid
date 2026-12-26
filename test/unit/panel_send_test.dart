import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_confirm.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/panel_send.dart';

import '../helpers/sample_panel.dart';

void main() {
  PanelSendResolution resolve(String item, [String? option]) =>
      resolvePanelSend(samplePanel, item, option);

  void expectSends(PanelSendResolution r, String command, String label) {
    expect(r, isA<PanelSendResolved>());
    final sent = r as PanelSendResolved;
    expect((sent.command, sent.label), (command, label));
  }

  group('what each kind sends', () {
    test('a dropdown choice: the option the page names', () {
      expectSends(resolve('i-1', 'cinema'), 'VPM:CIN', 'Picture mode: Cinema');
      expectSends(
        resolve('i-1', 'dynamic'),
        'VPM:DYN',
        'Picture mode: Dynamic',
      );
    });

    test('a toggle: on and off', () {
      expectSends(resolve('i-2', 'on'), 'VXX:QPDI1=+00001', 'QPD: On');
      expectSends(resolve('i-2', 'off'), 'VXX:QPDI1=+00000', 'QPD: Off');
    });

    test('an action: its command, with its label', () {
      expectSends(resolve('i-3'), 'STS', 'Status screen');
      expectSends(resolve('i-6'), 'OAS', 'Auto setup');
    });

    test('buttons: only the options the item shows', () {
      expectSends(
        resolve('i-4', 'memory-2'),
        'VXX:LNMI1=+00001',
        'Lens memory load: Memory 2',
      );
      // Memory 3 exists on the entry but has no button: a page that sends it
      // is showing an older panel.
      expect(resolve('i-4', 'memory-3'), isA<PanelSendStale>());
    });

    test('a dangerous choice sends like any other', () {
      expectSends(
        resolve('i-5', 'memory-9'),
        'VXX:LNMI2=+00008',
        'Lens memory save: Memory 9',
      );
      expectSends(
        resolve('i-7', 'rear-ceiling'),
        'OIL:3',
        'Projection method: Rear, ceiling',
      );
    });

    test('a raw item: its own command, named by its label', () {
      expectSends(resolve('i-8'), 'VXX:LOPI2=+00500', 'House look');
    });
  });

  group('a Value and a Step', () {
    const panel = CommandPanel(
      page: 'p-1',
      pages: [
        PanelPage(
          id: 'p-1',
          name: 'Show',
          cards: [
            PanelCard(
              id: 'c-1',
              title: 'Picture',
              items: [
                PanelItem(id: 'v', entry: 'contrast', value: 12),
                PanelItem(id: 'h', entry: 'hlg-system-gamma', label: 'HLG'),
                PanelItem(id: 's', entry: 'periphery-focus'),
              ],
            ),
          ],
        ),
      ],
    );
    PanelSendResolution send(
      String item, {
      String? option,
      num? value,
      String? step,
    }) => resolvePanelSend(panel, item, option, value: value, step: step);

    test('a Value sends the number it is given, not the stored one', () {
      expectSends(send('v', value: 40), 'VCN:040', 'Contrast: 40');
      expectSends(send('h', value: 1.2), 'VXX:HLGS1=1.20', 'HLG: 1.20');
    });

    test('a Step sends the command of the direction', () {
      expectSends(send('s', step: kStepMinus), 'LPN', 'Periphery focus: Near');
      expectSends(send('s', step: kStepPlus), 'LPF', 'Periphery focus: Far');
    });

    test('what does not fit is malformed', () {
      for (final r in [
        send('v'),
        send('v', value: 64),
        send('v', value: 0),
        send('v', value: 40.5),
        send('h', value: 1.205),
        send('v', option: 'on'),
        send('v', step: kStepPlus),
        send('v', value: 40, step: kStepPlus),
        send('s'),
        send('s', step: 'up'),
        send('s', value: 1),
        send('s', option: kStepPlus),
      ]) {
        expect(r, isA<PanelSendMalformed>());
      }
    });

    test('no other kind takes a number or a direction', () {
      for (final item in ['i-1', 'i-2', 'i-3', 'i-8']) {
        expect(
          resolvePanelSend(samplePanel, item, null, value: 1),
          isA<PanelSendMalformed>(),
          reason: item,
        );
        expect(
          resolvePanelSend(samplePanel, item, null, step: kStepPlus),
          isA<PanelSendMalformed>(),
          reason: item,
        );
      }
    });

    test('a gone item is stale', () {
      expect(send('gone', value: 40), isA<PanelSendStale>());
      expect(send('gone', step: kStepPlus), isA<PanelSendStale>());
    });
  });

  group('stale ids', () {
    test('an item the panel does not have', () {
      expect(resolve('i-99'), isA<PanelSendStale>());
      expect(resolve('i-99', 'on'), isA<PanelSendStale>());
    });

    test('an option the entry does not have', () {
      expect(resolve('i-1', 'no-such-mode'), isA<PanelSendStale>());
    });

    test('an item of an entry this version does not know', () {
      expect(resolve('i-9'), isA<PanelSendStale>());
    });
  });

  group('malformed requests', () {
    test('an option on an action or a raw item', () {
      expect(resolve('i-3', 'on'), isA<PanelSendMalformed>());
      expect(resolve('i-8', 'on'), isA<PanelSendMalformed>());
    });

    test('a toggle with no option or another word', () {
      expect(resolve('i-2'), isA<PanelSendMalformed>());
      expect(resolve('i-2', 'toggle'), isA<PanelSendMalformed>());
    });

    test('a choice with no option', () {
      expect(resolve('i-1'), isA<PanelSendMalformed>());
    });
  });

  group('effectivePanelShow', () {
    // Twelve options.
    final kind = libraryEntryById('shutter-fade-in')!.kind as ChoiceKind;
    const buttons = PanelItem(
      id: 'i-1',
      entry: 'shutter-fade-in',
      show: PanelShow.buttons,
    );

    test('buttons stored for ten options or fewer stay buttons', () {
      final ten = [for (final o in kind.options.take(10)) o.id];
      expect(
        effectivePanelShow(buttons.copyWith(options: ten), kind),
        PanelShow.buttons,
      );
      expect(
        effectivePanelShow(buttons.copyWith(options: ['off']), kind),
        PanelShow.buttons,
      );
    });

    test('buttons stored with no subset for twelve options are a dropdown', () {
      expect(kind.options, hasLength(12));
      expect(effectivePanelShow(buttons, kind), PanelShow.dropdown);
    });

    test('a stored subset of eleven is a dropdown too', () {
      final eleven = [for (final o in kind.options.take(11)) o.id];
      expect(
        effectivePanelShow(buttons.copyWith(options: eleven), kind),
        PanelShow.dropdown,
      );
    });

    test('a subset whose ids are all gone counts every option', () {
      expect(
        effectivePanelShow(buttons.copyWith(options: ['gone']), kind),
        PanelShow.dropdown,
      );
    });

    test('a dropdown stays a dropdown', () {
      expect(
        effectivePanelShow(buttons.copyWith(show: PanelShow.dropdown), kind),
        PanelShow.dropdown,
      );
    });

    test('shownOptions of a twelve option item stored as buttons are all '
        'twelve', () {
      expect(shownOptions(buttons, kind), hasLength(12));
    });

    test('an option past the tenth can be sent from the dropdown', () {
      final panel = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Panel',
            cards: [
              PanelCard(id: 'c-1', title: 'T', items: [buttons]),
            ],
          ),
        ],
      );
      final last = kind.options.last;
      final r = resolvePanelSend(panel, 'i-1', last.id);
      expect(r, isA<PanelSendResolved>());
      expect((r as PanelSendResolved).command, last.command);
    });
  });

  group('a number as a slider', () {
    ValueKind kindOf(int values) =>
        ValueKind.padded('X:', width: 4, min: 1, max: values, start: 1);
    const slider = PanelItem(id: 'i', show: PanelShow.slider);

    test('is offered up to 256 values and shows as a Number past them', () {
      expect(panelSliderOffered(kindOf(256)), isTrue);
      expect(panelSliderOffered(kindOf(257)), isFalse);
      expect(effectiveValueShow(slider, kindOf(256)), PanelShow.slider);
      expect(effectiveValueShow(slider, kindOf(257)), PanelShow.number);
      expect(
        effectiveValueShow(const PanelItem(id: 'i'), kindOf(256)),
        PanelShow.number,
      );
    });

    test('is left out only for the two long ranges of the Library', () {
      expect([
        for (final e in kLibraryCatalog)
          if (e.kind case final ValueKind kind)
            if (!panelSliderOffered(kind)) e.id,
      ], unorderedEquals(['digital-zoom', 'waveform-line']));
    });
  });

  group('a number sent at once', () {
    LibraryEntry entry(LibraryKind kind, {bool dangerous = false}) =>
        LibraryEntry(
          id: 'x',
          name: 'X',
          description: '',
          category: LibraryCategory.picture,
          dangerous: dangerous,
          kind: kind,
        );
    const number = ValueKind.padded('X:', width: 3, min: 0, max: 9, start: 1);

    test('is offered for a number, and never for a dangerous one', () {
      expect(panelAtOnceOffered(entry(number)), isTrue);
      expect(panelAtOnceOffered(entry(number, dangerous: true)), isFalse);
      expect(panelAtOnceOffered(entry(const ActionKind('X'))), isFalse);
    });

    test('is with Set for an entry that is no number or is not known', () {
      PanelSend send(String entry) => effectivePanelSend(
        PanelItem(id: 'i', entry: entry, send: PanelSend.atOnce),
      );
      expect(send('contrast'), PanelSend.atOnce);
      expect(send('picture-mode'), PanelSend.withSet);
      expect(send('from-a-newer-version'), PanelSend.withSet);
      expect(
        effectivePanelSend(const PanelItem(id: 'i', entry: 'contrast')),
        PanelSend.withSet,
      );
    });

    // One yes counts for all numbers of a group: what the Library has decides
    // what a yes covers.
    test('every number of the Library is a panel command and may be one', () {
      final numbers = [
        for (final e in kLibraryCatalog)
          if (e.kind is ValueKind) e,
      ];
      expect(numbers, hasLength(greaterThan(10)));
      expect(
        {for (final e in numbers) e.confirm},
        {ConfirmGroup.customCommands},
      );
      expect(numbers.every(panelAtOnceOffered), isTrue);
    });
  });

  test('shownOptions: buttons and a dropdown list the stored subset', () {
    final buttons = samplePanel.pages.first.cards[1].items.first;
    final kind = buttons.libraryEntry!.kind as ChoiceKind;
    expect(shownOptions(buttons, kind).map((o) => o.id), [
      'memory-1',
      'memory-2',
    ]);
    expect(
      shownOptions(
        buttons.copyWith(show: PanelShow.dropdown),
        kind,
      ).map((o) => o.id),
      ['memory-1', 'memory-2'],
    );
    expect(shownOptions(buttons.copyWith(options: null), kind), hasLength(10));
  });
}
