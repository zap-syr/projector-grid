import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/warp_transfer.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';

import '../../tool/projector_simulator.dart';
import '../helpers/fake_warp_projector.dart';

/// Projector 4 has no Free Grid, so nothing but the Library's values matters.
SimProjector _projector([String model = 'PT-RQ25K']) =>
    SimProjector(4, '127.0.0.4', model: model);

PanelReading? _read(SimProjector p, String id) {
  final entry = libraryEntryById(id)!;
  return readingOf(entry, p.reply(entry.query!), model: p.model);
}

void main() {
  test('answers every query the model takes, and only those', () {
    for (final series in knownSeriesKeys) {
      final p = _projector(series);
      for (final e in kLibraryCatalog) {
        if (e.query == null) continue;
        final reading = _read(p, e.id);
        // Quad Pixel Drive belongs to the geometry and the fades to the
        // shutter: every projector answers those.
        final always = {
          'quad-pixel-drive',
          'shutter-fade-in',
          'shutter-fade-out',
        }.contains(e.id);
        final reason = '${e.id} on $series';
        if (always || projectorTakes(e, series)) {
          expect(reading, isNot(isA<NotReadable>()), reason: reason);
          expect(reading, isNot(isA<UnknownReading>()), reason: reason);
        } else {
          expect(reading, const NotReadable(), reason: reason);
        }
      }
    }
  });

  test('takes over every value that is set', () {
    for (final series in ['RQ25K', 'RZ970', 'DZ21K2', 'FRZ60', 'MZ670']) {
      final p = _projector(series);
      for (final e in kLibraryCatalog) {
        if (e.query == null || !projectorTakes(e, series)) continue;
        for (final command in e.commands) {
          final after = readingAfter(e, command, model: series);
          if (after == null) continue;
          if (after case OptionReading(:final option)
              when !projectorTakes(e, series, option)) {
            continue;
          }
          expect(p.reply(command), isNot(startsWith('ER4')));
          expect(_read(p, e.id), after, reason: '$command on $series');
        }
      }
    }
  });

  test('writes the values as a projector does', () {
    final p = _projector();
    p
      ..reply('OAI:D2')
      ..reply('OAI:A007')
      ..reply('VXX:HLGS1=1.35');
    expect(p.reply('QAI:D'), '2');
    expect(p.reply('QAI:A'), '007');
    expect(p.reply('QVX:HLGS1'), 'HLGS1=1.35');
    expect(p.reply('QVX:LNES6'), 'LNES6=ET-D75LE20');
    final speaker = _projector('FRZ60');
    expect(speaker.reply('QBL'), '00');
    speaker.reply('ABL:-05');
    expect(speaker.reply('QBL'), '-5');
  });

  test('a value the model does not have is acknowledged and not kept', () {
    final p = _projector();
    expect(p.reply('VSF:4'), 'VSF:4');
    expect(p.reply('QSF'), '0');
    expect(p.reply('VCN:099'), 'VCN:099');
    expect(p.reply('QVR'), '032');
  });

  group('the Free Grid of an older model', () {
    test('whatever its number: no model id, but the memories', () async {
      for (final number in [1, 2, 3, 4, 20]) {
        final p = SimProjector(number, '127.0.0.$number', model: 'PT-RZ770');
        expect(p.reply('QVX:MIDS1'), 'ER401', reason: '$number');
        expect(p.reply('QID'), 'PT-RZ770');
        expect(p.isOlderFreeGridModel, isTrue);
        expect(p.warpCaps!.id, '6e_00_26');
        expect(p.startLine, contains('older model'));
        expect(p.reply('VXX:GMMI0=+00003'), 'VXX:GMMI0=+00003');

        // PC-1 holds a table of this model, PC-2 is empty.
        await seedWarp(p);
        final link = MemoryWarpLink(p.warp);
        final read = await readWarpBlock(link, type: 0x42);
        final table = decodeTable(
          (read as WarpBlockRead).block,
          WarpEncoding.triple,
          p.warpCaps!.bits,
        );
        expect((table.columns, table.rows), (128, 78));
        expect(table.planes.single.x(60, 38), closeTo(960, 5));
        // Stored, but without a time and a grid size.
        for (final command in [
          ...['QVX:GDTS1=1', 'QVX:GGNS1=1', 'QVX:GDTS1=2', 'QVX:GGNS1=2'],
          ...['VXX:GDTS1=1:20260101120000', 'VXX:GGNS1=1:9:7'],
        ]) {
          expect(p.reply(command), 'ER401', reason: command);
        }
        expect(
          await readWarpBlock(link, type: 0x44),
          isA<WarpBlockNotAvailable>(),
        );
      }
    });

    test('a newer one keeps the stored time and the grid size', () async {
      final p = SimProjector(1, '127.0.0.1', model: 'PT-RQ25K');
      await seedWarp(p);
      expect(p.reply('QVX:GDTS1=1'), startsWith('GDTS1=1:20'));
      expect(p.reply('QVX:GGNS1=1'), 'GGNS1=1:9:7');
    });

    test('a model of 2 bits holds its own table too', () async {
      final p = SimProjector(1, '127.0.0.1', model: 'PT-RQ32K');
      await seedWarp(p);
      expect(p.isOlderFreeGridModel, isTrue);
      expect(p.reply('QVX:MIDS1'), 'ER401');
      final read = await readWarpBlock(MemoryWarpLink(p.warp), type: 0x72);
      final table = decodeTable(
        (read as WarpBlockRead).block,
        WarpEncoding.triple,
        2,
      );
      expect((table.columns, table.rows), (121, 76));
      expect(table.planes.single.x(60, 30), closeTo(1920, 5));
      expect(table.planes.single.y(60, 30), closeTo(960, 5));
    });

    test('it takes the table types it has and refuses the others', () {
      const has = {
        'PT-RZ970': [1, 4, 5],
        'PT-RZ770': [1, 4, 5],
        'PT-RZ670': [1, 4],
        'PT-RZ660': [1, 4],
        'PT-RZ12K': [1, 4, 5],
        'PT-RS11K': [1, 4, 5],
        'PT-RZ31K': [1, 4, 5],
        'PT-RS30K': [1, 4, 5],
        'PT-RQ13K': [1, 4, 5, 6, 7],
        'PT-RQ32K': [1, 4, 5, 6, 7],
      };
      has.forEach((model, bases) {
        final p = SimProjector(1, '127.0.0.1', model: model);
        for (var base = 1; base <= 8; base++) {
          final reply = p.warp!.handleBinary(
            buildWriteFrame(base << 4, 0x10, 3, Uint8List(4)),
          );
          expect(
            reply,
            bases.contains(base) ? '010200A9C00003' : '010200FF8B03',
            reason: '$model, type base $base',
          );
        }
      });
    });

    test('the others stay as they are', () {
      final replies = {
        1: 'MIDS1=0028:00:26',
        2: 'MIDS1=0022:00:26',
        3: 'MIDS1=0024:00:30',
        4: 'ER401',
      };
      for (final model in ['PT-RQ35K2', 'PT-RW730', 'PT-RZ990']) {
        replies.forEach((number, reply) {
          final p = SimProjector(number, '127.0.0.$number', model: model);
          expect(p.reply('QVX:MIDS1'), reply, reason: '$model $number');
          expect(p.warp, number == 4 ? isNull : isNotNull);
          expect(p.isOlderFreeGridModel, isFalse);
          expect(p.startLine, '127.0.0.$number  $model');
        });
      }
    });
  });

  test('the shutter commands are echoed, a closing is reported at once', () {
    final p = _projector()..reply('VXX:SEFS2=10.0');
    for (final close in ['OSH', 'OSH:1']) {
      p.shutter = '0';
      expect(p.reply('QSH'), '0');
      expect(p.reply(close), close);
      expect(p.reply('QSH'), '1');
    }
    expect(p.reply('OSH:0'), 'OSH:0');
  });

  test('an opening is reported after the fade in and 0.6 s', () {
    for (final (fade, ms) in [('0.0', 600), ('3.0', 3600), ('10.0', 10600)]) {
      for (final open in ['OSH', 'OSH:0']) {
        fakeAsync((async) {
          final p = _projector()
            ..reply('VXX:SEFS1=$fade')
            ..reply('OSH:1')
            ..reply(open);
          async.elapse(Duration(milliseconds: ms - 1));
          expect(p.reply('QSH'), '1');
          async.elapse(const Duration(milliseconds: 1));
          expect(p.reply('QSH'), '0');
        });
      }
    }
  });

  test('a second OSH turns the opening round: closed for good', () {
    fakeAsync((async) {
      final p = _projector()
        ..reply('VXX:SEFS1=3.0')
        ..reply('OSH:1')
        ..reply('OSH');
      async.elapse(const Duration(seconds: 1));
      p.reply('OSH');
      expect(p.reply('QSH'), '1');
      async.elapse(const Duration(seconds: 20));
      expect(p.reply('QSH'), '1');
    });
  });

  test('Toggle changes the backup input over', () {
    final p = _projector();
    expect(p.reply('QVX:BACI1'), 'BACI1=+00001');
    p.reply('VXX:BACI1=+00010');
    expect(p.reply('QVX:BACI1'), 'BACI1=+00002');
    p.reply('VXX:BACI1=+00010');
    expect(p.reply('QVX:BACI1'), 'BACI1=+00001');
  });

  test('picture values are not readable without a signal, the rest is', () {
    final p = _projector()..setSignal(false);
    expect(_read(p, 'contrast'), const NotReadable());
    expect(_read(p, 'aspect'), const NotReadable());
    expect(_read(p, 'picture-mode'), isA<OptionReading>());
    expect(_read(p, 'freeze'), isA<SwitchReading>());
    p.setSignal(true);
    expect(_read(p, 'contrast'), const NumberReading(32));
  });

  test('nothing is readable unless it is on', () {
    final p = _projector()..power = 1;
    expect(_read(p, 'freeze'), const NotReadable());
    expect(p.reply('QVX:LNES6'), 'ER401');
  });

  test('one query can be made unreadable', () {
    final p = _projector();
    p.catalog.unreadable.add(p.catalog.queryOf('contrast')!);
    expect(_read(p, 'contrast'), const NotReadable());
    expect(_read(p, 'brightness'), const NumberReading(32));
    p.catalog.unreadable.clear();
    expect(_read(p, 'contrast'), const NumberReading(32));
  });

  test('the console finds the command of a value', () {
    final catalog = _projector().catalog;
    expect(catalog.commandFor('picture-mode', 'cinema'), 'VPM:CIN');
    expect(catalog.commandFor('contrast', '40'), 'VCN:040');
    expect(catalog.commandFor('freeze', 'on'), 'OFZ:1');
    expect(catalog.commandFor('contrast', '99'), isNull);
    expect(catalog.commandFor('screen-setting', '21-9'), isNull);
    expect(catalog.commandFor('volume', '3'), isNull);
    expect(catalog.queryOf('lens'), 'QVX:LNES6');
  });
}
