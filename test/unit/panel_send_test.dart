import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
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

  test('shownOptions: buttons list the stored subset, a dropdown all', () {
    final buttons = samplePanel.pages.first.cards[1].items.first;
    final kind = buttons.libraryEntry!.kind as ChoiceKind;
    expect(shownOptions(buttons, kind).map((o) => o.id), [
      'memory-1',
      'memory-2',
    ]);
    expect(
      shownOptions(buttons.copyWith(show: PanelShow.dropdown), kind),
      hasLength(10),
    );
    expect(shownOptions(buttons.copyWith(options: null), kind), hasLength(10));
  });
}
