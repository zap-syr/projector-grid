import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_migration.dart';

ChoiceKind _choice(String entryId) =>
    libraryEntryById(entryId)!.kind as ChoiceKind;

// What the System tab sent before the panel replaced it, pinned here as the
// shipped strings: command to label, in the order the dropdowns listed them.
const _pictureModeOptions = {
  'VPM:DYN': 'Dynamic',
  'VPM:NAT': 'Natural',
  'VPM:STD': 'Standard',
  'VPM:CIN': 'Cinema',
  'VPM:GRA': 'Graphic',
  'VPM:DIC': 'DICOM sim.',
  'VPM:USR': 'User',
};

const _backColorOptions = {
  'OBC:0': 'Blue',
  'OBC:1': 'Black',
  'OBC:2': 'User logo',
  'OBC:3': 'Default logo',
};

const _startupLogoOptions = {
  'MLO:0': 'Off',
  'MLO:1': 'User logo',
  'MLO:2': 'Default logo',
};

const _projectionMethodOptions = {
  'OIL:0': 'Front, desk',
  'OIL:1': 'Rear, desk',
  'OIL:2': 'Front, ceiling',
  'OIL:3': 'Rear, ceiling',
  'OIL:4': 'Front, auto',
  'OIL:5': 'Rear, auto',
};

Map<String, String> _fadeOptions(int which) => {
  for (final s in [
    '0.0',
    '0.5',
    '1.0',
    '1.5',
    '2.0',
    '2.5',
    '3.0',
    '3.5',
    '4.0',
    '5.0',
    '7.0',
    '10.0',
  ])
    'VXX:SEFS$which=$s': s == '0.0' ? 'Off' : '$s s',
};

/// What the System tab sent for [entryId]'s picks: the same commands under
/// the same labels, in the same order, first.
void _expectSameOptions(String entryId, Map<String, String> shown) {
  final options = _choice(entryId).options;
  expect(
    [for (final o in options.take(shown.length)) o.command],
    shown.keys.toList(),
    reason: entryId,
  );
  expect(
    [for (final o in options.take(shown.length)) o.label],
    shown.values.toList(),
    reason: entryId,
  );
}

String _commandOf(PanelItem item) {
  final entry = item.libraryEntry!;
  final kind = entry.kind as ChoiceKind;
  return kind.optionById(item.pick!)!.command;
}

void main() {
  group('the Library carries what the System tab sent', () {
    test('picture mode', () {
      _expectSameOptions('picture-mode', _pictureModeOptions);
    });

    test('back color', () {
      _expectSameOptions('back-color', _backColorOptions);
    });

    test('startup logo', () {
      _expectSameOptions('startup-logo', _startupLogoOptions);
    });

    test('projection method', () {
      _expectSameOptions('projection-method', _projectionMethodOptions);
    });

    test('shutter fade in and out', () {
      _expectSameOptions('shutter-fade-in', _fadeOptions(1));
      _expectSameOptions('shutter-fade-out', _fadeOptions(2));
      expect(_choice('shutter-fade-in').options, hasLength(12));
    });

    test('Quad Pixel Drive sends the on and off the System tab sent', () {
      final kind = libraryEntryById('quad-pixel-drive')!.kind as ToggleKind;
      expect(kind.on, 'VXX:QPDI1=+00001');
      expect(kind.off, 'VXX:QPDI1=+00000');
    });
  });

  group('buildMigratedPanel', () {
    final panel = buildMigratedPanel(const []);
    final cards = panel.pages.single.cards;

    test('has one page named Panel and shows it', () {
      expect(panel.pages, hasLength(1));
      expect(panel.pages.single.name, 'Panel');
      expect(panel.page, panel.pages.single.id);
    });

    test('has the cards of the System tab with its icons', () {
      expect(
        [for (final c in cards) c.title],
        ['Picture', 'Display', 'Shutter fade'],
      );
      expect(
        [for (final c in cards) c.icon],
        ['image', 'desktop', 'visibility_off'],
      );
      expect(
        [
          for (final c in cards) [for (final i in c.items) i.entry],
        ],
        [
          ['picture-mode', 'quad-pixel-drive'],
          ['back-color', 'startup-logo', 'projection-method'],
          ['shutter-fade-in', 'shutter-fade-out'],
        ],
      );
    });

    test('starts on the picks the System tab starts on', () {
      expect(
        [
          for (final c in cards)
            for (final i in c.items) i.pick,
        ],
        ['standard', null, 'blue', 'default-logo', 'front-desk', 'off', 'off'],
      );
    });

    test('a pick sends the command the System tab starts with', () {
      final items = [for (final c in cards) ...c.items];
      expect(_commandOf(items[0]), 'VPM:STD');
      expect(_commandOf(items[2]), 'OBC:0');
      expect(_commandOf(items[3]), 'MLO:2');
      expect(_commandOf(items[4]), 'OIL:0');
      expect(_commandOf(items[5]), 'VXX:SEFS1=0.0');
      expect(_commandOf(items[6]), 'VXX:SEFS2=0.0');
    });

    test('gives the Library items their OSC names, and the raw ones none', () {
      expect(
        [
          for (final c in buildMigratedPanel(const [
            CustomCommand(id: '1', name: 'House', command: 'OSH:1'),
          ]).pages.single.cards)
            for (final i in c.items) i.osc,
        ],
        [
          'picture-mode',
          'quad-pixel-drive',
          'back-color',
          'startup-logo',
          'projection-method',
          'shutter-fade-in',
          'shutter-fade-out',
          null,
        ],
      );
    });

    test('every id is unique', () {
      final ids = [
        for (final p in panel.pages) ...[
          p.id,
          for (final c in p.cards) ...[c.id, for (final i in c.items) i.id],
        ],
      ];
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('has no Custom card without custom commands', () {
      expect(cards.where((c) => c.title == kCustomCardTitle), isEmpty);
    });

    test('writes a panel that reads back the same', () {
      final withCustom = buildMigratedPanel(const [
        CustomCommand(id: '1', name: 'House', command: 'OSH:1'),
      ]);
      final again = CommandPanel.fromJson(
        jsonDecode(withCustom.toJsonString()),
        source: 'test',
      );
      expect(again.toJsonString(), withCustom.toJsonString());
    });
  });

  group('buildMigratedPanel with custom commands', () {
    const commands = [
      CustomCommand(
        id: '1734',
        name: 'House look',
        command: 'VXX:LOPI2=+00500',
      ),
      CustomCommand(id: '1735', name: 'Dyn', command: 'OAD:1'),
      CustomCommand(id: '1736', name: 'Stage', command: 'OSH:0'),
    ];
    final panel = buildMigratedPanel(commands);

    test('adds a Custom card with the code icon after the others', () {
      final card = panel.pages.single.cards.last;
      expect(card.title, kCustomCardTitle);
      expect(card.icon, 'code');
      expect(panel.pages.single.cards, hasLength(4));
    });

    test('keeps every command with its id, name, command and order', () {
      final raws = panel.rawCommands;
      expect([for (final c in raws) c.id], ['1734', '1735', '1736']);
      expect([for (final c in raws) c.name], ['House look', 'Dyn', 'Stage']);
      expect(
        [for (final c in raws) c.command],
        ['VXX:LOPI2=+00500', 'OAD:1', 'OSH:0'],
      );
      expect([for (final c in raws) c.oscSlug], ['house-look', 'dyn', 'stage']);
    });
  });
}
