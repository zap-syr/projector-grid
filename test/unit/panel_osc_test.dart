import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/panel_migration.dart';
import 'package:projector_grid/features/workspace/domain/panel_osc.dart';
import 'package:projector_grid/features/workspace/domain/panel_send.dart';

import '../helpers/osc_panel.dart';

void main() {
  final panel = oscPanel();

  PanelOscRequest? ask(String path, [List<Object?> args = const []]) =>
      resolvePanelOsc(panel, path, args);

  void expectCommand(
    String path,
    List<Object?> args,
    String command, {
    String? argument,
    bool keepNewest = false,
  }) {
    final r = ask(path, args);
    expect(r, isNotNull, reason: '$path $args');
    expect(
      (r!.send.command, r.argument, r.keepNewest),
      (command, argument, keepNewest),
      reason: '$path $args',
    );
  }

  void expectNothing(String path, [List<Object?> args = const []]) =>
      expect(ask(path, args), isNull, reason: '$path $args');

  group('action', () {
    test('the item alone; an argument is ignored', () {
      expectCommand('status-screen', [], 'STS');
      expectCommand('status-screen', [1], 'STS');
      expectCommand('status-screen', ['off'], 'STS');
      expectNothing('status-screen/on');
    });
  });

  group('toggle', () {
    test('in the path, whatever the arguments', () {
      expectCommand('qpd/on', [], 'VXX:QPDI1=+00001', keepNewest: true);
      expectCommand('qpd/off', [1], 'VXX:QPDI1=+00000', keepNewest: true);
    });

    test('as an argument', () {
      for (final on in <Object>['on', 'On', 'ON', 1, 1.0, true]) {
        expectCommand(
          'qpd',
          [on],
          'VXX:QPDI1=+00001',
          argument: 'on',
          keepNewest: true,
        );
      }
      for (final off in <Object>['off', 'OFF', 0, 0.0, false]) {
        expectCommand(
          'qpd',
          [off],
          'VXX:QPDI1=+00000',
          argument: 'off',
          keepNewest: true,
        );
      }
    });

    test('only the first argument counts', () {
      expectCommand(
        'qpd',
        ['on', 'off'],
        'VXX:QPDI1=+00001',
        argument: 'on',
        keepNewest: true,
      );
    });

    test('a wrong word or number, or none, sends nothing', () {
      expectNothing('qpd');
      for (final wrong in <Object?>['toggle', '1', 'on ', 2, -1, 0.5, null]) {
        expectNothing('qpd', [wrong]);
      }
      expectNothing('qpd/1');
      expectNothing('qpd/On');
      expectNothing('qpd/on/off');
      expectNothing('qpd/');
    });
  });

  group('choice', () {
    test('both forms, every option whatever the item shows', () {
      // The item has buttons for Memory 1 and 2 only.
      expectCommand(
        'lens-memory-load/memory-10',
        [],
        'VXX:LNMI1=+00009',
        keepNewest: true,
      );
      expectCommand(
        'lens-memory-load',
        ['memory-3'],
        'VXX:LNMI1=+00002',
        argument: 'memory-3',
        keepNewest: true,
      );
      // The page of the Web API still gets only what the item shows.
      final item = panel.pages.first.cards.first.items[2];
      expect(
        resolvePanelSend(panel, item.id, 'memory-10'),
        isA<PanelSendStale>(),
      );
    });

    test('a wrong option, a number or none sends nothing', () {
      expectNothing('lens-memory-load');
      expectNothing('lens-memory-load/memory-99');
      for (final wrong in <Object?>['Memory 1', 'MEMORY-1', 1, true, null]) {
        expectNothing('lens-memory-load', [wrong]);
      }
    });

    test('an option named in digits takes the number too', () {
      final digits = addEntryItem(
        addCard(CommandPanel.empty(), 'p-1', 'Card', id: 'c-1'),
        'c-1',
        libraryEntryById('noise-reduction')!,
      );
      PanelOscRequest? given(Object? argument) =>
          resolvePanelOsc(digits, 'noise-reduction', [argument]);
      for (final one in <Object>[1, 1.0, '1']) {
        final r = given(one);
        expect((r?.send.command, r?.argument), ('VNS:1', '1'), reason: '$one');
      }
      for (final wrong in <Object?>[
        1.5,
        -1,
        0,
        99,
        true,
        '1.0',
        '01',
        double.nan,
        double.infinity,
        1e300,
      ]) {
        expect(given(wrong), isNull, reason: '$wrong');
      }
    });
  });

  group('value', () {
    test('an int, a float or a numeric string, to the ends of the range', () {
      // The log shows the number as the item spells it, not as it arrived.
      for (final (arg, command, shown) in <(Object, String, String)>[
        (0, 'AVL:000', '0'),
        (63, 'AVL:063', '63'),
        (40.0, 'AVL:040', '40'),
        ('40', 'AVL:040', '40'),
        ('40.0', 'AVL:040', '40'),
        (' +5 ', 'AVL:005', '5'),
        ('  40\n', 'AVL:040', '40'),
      ]) {
        expectCommand(
          'volume',
          [arg],
          command,
          argument: shown,
          keepNewest: true,
        );
      }
      expectCommand(
        'audio-balance',
        [-16],
        'ABL:-16',
        argument: '-16',
        keepNewest: true,
      );
      expectCommand(
        'audio-balance',
        ['16'],
        'ABL:016',
        argument: '16',
        keepNewest: true,
      );
    });

    test('decimals', () {
      for (final arg in <Object>[1.2, '1.2', '1,2', '1.200']) {
        final r = ask('hdr-hlg-system-gamma', [arg]);
        expect(r?.send.command, endsWith('.20'));
        expect(r?.argument, '1.20');
      }
      expectNothing('hdr-hlg-system-gamma', [1.205]);
      expectNothing('hdr-hlg-system-gamma', ['1.205']);
      expectNothing('hdr-hlg-system-gamma', [0.99]);
      expectNothing('hdr-hlg-system-gamma', [1.63]);
      expect(ask('hdr-hlg-system-gamma', [1]), isNotNull);
    });

    test('a float that is a step within 32-bit arithmetic counts', () {
      final single = Float32List(1);
      double f(double x) {
        single[0] = x;
        return single[0];
      }

      // Every place of a 0 to 1 fader, scaled to the range in floats.
      for (final (item, min, max, scale) in [
        ('volume', 0, 63, 1),
        ('audio-balance', -16, 16, 1),
        ('hdr-hlg-system-gamma', 100, 162, 100),
      ]) {
        final lo = f(min / scale);
        final span = f(f(max / scale) - lo);
        for (var step = min; step <= max; step++) {
          final value = f(f(f((step - min) / (max - min)) * span) + lo);
          expect(ask(item, [value]), isNotNull, reason: '$item $value');
          // And a float32 that went on as a 64-bit one.
          expect(ask(item, [f(step / scale)]), isNotNull, reason: item);
        }
      }
      // Further off than such an error is still between two steps.
      expectNothing('volume', [40.001]);
      expectNothing('hdr-hlg-system-gamma', [1.20001]);
    });

    test('a long string is refused before it is read', () {
      final watch = Stopwatch()..start();
      expectNothing('volume', ['1.${'0' * 60000}x']);
      expectNothing('volume', ['${'0' * 60000}5']);
      expectNothing('volume', ['${'0' * 32}5']);
      expect(ask('volume', ['${'0' * 31}5'])?.send.command, 'AVL:005');
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('out of the range, between two steps or no number: nothing, never '
        'clamped', () {
      expectNothing('volume');
      for (final wrong in <Object?>[
        64,
        -1,
        10.5,
        '10.5',
        'loud',
        '',
        '0x10',
        '1e1',
        true,
        null,
        double.nan,
        double.infinity,
        1e300,
        '99999999999999999999',
      ]) {
        expectNothing('volume', [wrong]);
      }
      expectNothing('audio-balance', [-17]);
      expectNothing('audio-balance', [17]);
      // A whole number this large must not wrap round into the range.
      expectNothing('hdr-hlg-system-gamma', [0x28F5C28F5C28F5C]);
    });

    test('has no path form', () {
      expectNothing('volume/10');
      expectNothing('volume/up');
    });
  });

  group('step', () {
    test('up is plus, down is minus, in both forms', () {
      expectCommand('periphery-focus/up', [], 'LPF');
      expectCommand('periphery-focus/down', ['+'], 'LPN');
      // A step is never held back for later.
      for (final plus in ['+', 'up']) {
        expectCommand('periphery-focus', [plus], 'LPF', argument: 'up');
      }
      for (final minus in ['-', 'down']) {
        expectCommand('periphery-focus', [minus], 'LPN', argument: 'down');
      }
    });

    test('anything else sends nothing', () {
      expectNothing('periphery-focus');
      expectNothing('periphery-focus/+');
      for (final wrong in <Object?>['Up', '++', 1, -1, true, null]) {
        expectNothing('periphery-focus', [wrong]);
      }
    });
  });

  group('what has an address', () {
    test('an unknown name, a raw command or an empty path has none', () {
      expectNothing('');
      expectNothing('nothing');
      expectNothing('house-look');
      expectNothing('custom/house-look');
    });

    test('an item of an entry this version does not know has none', () {
      final newer = CommandPanel.fromJson({
        'version': 1,
        'page': 'p-1',
        'pages': [
          {
            'id': 'p-1',
            'name': 'Panel',
            'cards': [
              {
                'id': 'c-1',
                'title': 'New',
                'items': [
                  {'id': 'i-1', 'entry': 'from-the-future', 'osc': 'future'},
                ],
              },
            ],
          },
        ],
      }, source: 'test');
      expect(resolvePanelOsc(newer, 'future', []), isNull);
    });

    test('an item on another page answers, a renamed label keeps the name, a '
        'duplicate gets -2', () {
      var p = addPage(panel, 'Second', id: 'p-9');
      p = addCard(p, 'p-9', 'More', id: 'c-9');
      p = addEntryItem(p, 'c-9', libraryEntryById('contrast')!, id: 'i-90');
      p = renameItem(p, 'i-90', 'Contrast B');
      p = renameItem(p, p.pages.first.cards.first.items[3].id, 'White level');
      expect(
        resolvePanelOsc(p, 'contrast-2', [40])?.send.label,
        'Contrast B: 40',
      );
      expect(
        resolvePanelOsc(p, 'contrast', [40])?.send.label,
        'White level: 40',
      );
      expect(resolvePanelOsc(p, 'contrast-b', [40]), isNull);
    });
  });

  test('every removed built-in address has a new one on a migrated panel', () {
    final migrated = buildMigratedPanel([]);
    String? sent(String path) =>
        resolvePanelOsc(migrated, path, [])?.send.command;

    // Old path under /pgrid/all/, the command it sent, and the new path under
    // panel/.
    const same = [
      ('back-color/blue', 'OBC:0', 'back-color/blue'),
      ('back-color/black', 'OBC:1', 'back-color/black'),
      ('back-color/user-logo', 'OBC:2', 'back-color/user-logo'),
      ('back-color/default-logo', 'OBC:3', 'back-color/default-logo'),
      ('startup-logo/off', 'MLO:0', 'startup-logo/off'),
      ('startup-logo/user-logo', 'MLO:1', 'startup-logo/user-logo'),
      ('startup-logo/default-logo', 'MLO:2', 'startup-logo/default-logo'),
      ('projection/front-desk', 'OIL:0', 'projection-method/front-desk'),
      ('projection/rear-desk', 'OIL:1', 'projection-method/rear-desk'),
      ('projection/front-ceiling', 'OIL:2', 'projection-method/front-ceiling'),
      ('projection/rear-ceiling', 'OIL:3', 'projection-method/rear-ceiling'),
      ('projection/front-auto', 'OIL:4', 'projection-method/front-auto'),
      ('projection/rear-auto', 'OIL:5', 'projection-method/rear-auto'),
      ('quad-pixel/on', 'VXX:QPDI1=+00001', 'quad-pixel-drive/on'),
      ('quad-pixel/off', 'VXX:QPDI1=+00000', 'quad-pixel-drive/off'),
    ];
    for (final (old, command, path) in same) {
      expect(sent(path), command, reason: old);
    }
    const fades = {
      '0': ('0.0', 'off'),
      '0.5': ('0.5', '0-5-s'),
      '1': ('1.0', '1-0-s'),
      '1.5': ('1.5', '1-5-s'),
      '2': ('2.0', '2-0-s'),
      '3': ('3.0', '3-0-s'),
      '5': ('5.0', '5-0-s'),
      '7': ('7.0', '7-0-s'),
      '10': ('10.0', '10-0-s'),
    };
    for (final (which, group) in [(1, 'in'), (2, 'out')]) {
      for (final MapEntry(key: old, value: (seconds, slug)) in fades.entries) {
        expect(
          sent('shutter-fade-$group/$slug'),
          'VXX:SEFS$which=$seconds',
          reason: 'shutter-fade-$group/$old',
        );
      }
    }
    // Picture mode now sends the Library's command, on purpose.
    const modes = {
      'dynamic': 'VPM:DYN',
      'natural': 'VPM:NAT',
      'standard': 'VPM:STD',
      'cinema': 'VPM:CIN',
      'graphic': 'VPM:GRA',
      'dicom-sim': 'VPM:DIC',
      'rec709': 'VPM:709',
      'user': 'VPM:USR',
    };
    for (final MapEntry(key: mode, value: command) in modes.entries) {
      expect(sent('picture-mode/$mode'), command, reason: mode);
    }
  });
}
