import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

import '../../tool/projector_simulator.dart';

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
