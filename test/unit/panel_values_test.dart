import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

/// A model that is not in the series table.
const _unknownModel = 'PT-NEW1';

final _queried = [
  for (final e in kLibraryCatalog)
    if (e.query != null) e,
];

/// How a projector writes the value [command] sets: the command after its
/// colon, without the letter of `QAI:A`, `QAI:D` and `QAI:M`.
String _reply(LibraryEntry entry, String command) {
  final text = command.substring(command.indexOf(':') + 1);
  return entry.query!.startsWith('QAI:') ? text.substring(1) : text;
}

LibraryEntry _entry(String id) => libraryEntryById(id)!;

PanelReading? _read(String id, String? reply, {String model = 'PT-RQ25K'}) =>
    readingOf(_entry(id), reply, model: model);

/// The reading in a word: an option id, `on` / `off`, a number as text.
String _word(String id, PanelReading? reading) => switch (reading) {
  OptionReading(:final option) => option.id,
  SwitchReading(:final on) => on ? 'on' : 'off',
  NumberReading(:final steps) => (_entry(id).kind as ValueKind).text(steps),
  UnknownReading(:final text) => 'unknown $text',
  NotReadable() => 'not readable',
  null => 'no answer',
};

void main() {
  group('a reply to an entry\'s query', () {
    test('names each option, on every series that takes it', () {
      var checked = 0;
      for (final entry in _queried) {
        final kind = entry.kind;
        if (kind is! ChoiceKind) continue;
        for (final series in knownSeriesKeys) {
          for (final o in kind.options) {
            if (!projectorTakes(entry, series, o)) continue;
            checked++;
            expect(
              readingOf(entry, _reply(entry, o.command), model: series),
              OptionReading(o),
              reason: '${entry.id} ${o.id} on $series',
            );
          }
        }
      }
      expect(checked, greaterThan(5000));
    });

    test('fits one option only, but for the two lamp numberings', () {
      final twice = <String>{};
      for (final entry in _queried) {
        final kind = entry.kind;
        if (kind is! ChoiceKind) continue;
        for (final o in kind.options) {
          final reading = readingOf(
            entry,
            _reply(entry, o.command),
            model: _unknownModel,
          );
          if (reading != OptionReading(o)) {
            expect(reading, isA<UnknownReading>());
            twice.add('${entry.id} ${o.id}');
          }
        }
      }
      expect(twice, {
        'lamp-select dual',
        'lamp-select single',
        'lamp-select lamp-1',
        'lamp-select lamp-2',
        'lamp-select quad',
        'lamp-select lamps-1-4',
        'lamp-select lamps-2-3',
        'lamp-select dual-lamps',
      });
    });

    test('the lamp selection is told apart by the model', () {
      expect(
        _word('lamp-select', _read('lamp-select', '0', model: 'DZ13K')), //
        'dual',
      );
      expect(
        _word('lamp-select', _read('lamp-select', '0', model: 'DZ21K2')),
        'quad',
      );
    });

    test('says On and Off', () {
      for (final entry in _queried) {
        if (entry.kind case ToggleKind(:final on, :final off)) {
          PanelReading? read(String command) =>
              readingOf(entry, _reply(entry, command), model: _unknownModel);
          expect(read(on), const SwitchReading(on: true), reason: entry.id);
          expect(read(off), const SwitchReading(on: false), reason: entry.id);
        }
      }
    });

    test('is the number of each Value, and nothing outside its range', () {
      for (final entry in _queried) {
        if (entry.kind case final ValueKind kind) {
          PanelReading? read(int steps) => readingOf(
            entry,
            _reply(entry, kind.command(steps)),
            model: _unknownModel,
          );
          for (var n = kind.min; n <= kind.max; n++) {
            expect(read(n), NumberReading(n), reason: '${entry.id} $n');
          }
          expect(read(kind.min - 1), isA<UnknownReading>(), reason: entry.id);
          expect(read(kind.max + 1), isA<UnknownReading>(), reason: entry.id);
        }
      }
    });

    test('is read with and without the key it repeats', () {
      for (final entry in _queried) {
        if (!entry.query!.startsWith('QVX:')) continue;
        for (final command in entry.commands) {
          final full = _reply(entry, command);
          expect(
            readingOf(entry, full.split('=').last, model: 'PT-RQ25K'),
            readingOf(entry, full, model: 'PT-RQ25K'),
            reason: '${entry.id} $command',
          );
        }
      }
    });

    test('is compared as a number, not as text', () {
      // One zero fewer than the command writes.
      expect(_read('balance', '05'), const NumberReading(5));
      expect(_read('balance', '-5'), const NumberReading(-5));
      expect(_read('balance', '00'), const NumberReading(0));
      expect(_read('contrast', '32'), const NumberReading(32));
      expect(_read('contrast', '+00032'), const NumberReading(32));
      // No plus sign, and with one.
      expect(_read('hlg-system-gamma', 'HLGS1=1.20'), const NumberReading(120));
      expect(_read('hlg-system-gamma', 'HLGS1=+1.2'), const NumberReading(120));
      expect(
        _word('no-signal-shutoff', _read('no-signal-shutoff', '0')), //
        'disabled',
      );
      expect(
        _word('shutter-fade-in', _read('shutter-fade-in', 'SEFS1=0')), //
        'off',
      );
      expect(
        _word('shutter-fade-in', _read('shutter-fade-in', 'SEFS1=10.0')),
        '10-0s',
      );
      // Codes that only look alike stay apart.
      expect(_word('back-color', _read('back-color', '11')), 'user-image-1');
      expect(_word('gamma', _read('gamma', '1.0')), '1-0');
    });

    test('that fits nothing is unknown, never the nearest', () {
      expect(_read('picture-mode', 'XYZ'), const UnknownReading('XYZ'));
      expect(_read('contrast', '064'), const UnknownReading('064'));
      expect(_read('contrast', '32.5'), const UnknownReading('32.5'));
      expect(_read('digital-zoom', '049'), const UnknownReading('049'));
      expect(
        _read('no-signal-lights-out', 'SLOI1=+00015'),
        const UnknownReading('+00015'),
      );
      expect(
        _read('shutter-fade-in', 'SEFS1=0.7'),
        const UnknownReading('0.7'),
      );
      expect(_read('freeze', '2'), const UnknownReading('2'));
      expect(_read('freeze', ''), const UnknownReading(''));
      // The answer to another query.
      expect(
        _read('color-space', 'DLVI0=+00001'),
        const UnknownReading('DLVI0=+00001'),
      );
    });

    test('names an option the model\'s own list does not offer', () {
      expect(
        projectorTakes(
          _entry('waveform-monitor'),
          'RQ13K',
          (_entry('waveform-monitor').kind as ChoiceKind).optionById('red'),
        ),
        isFalse,
      );
      expect(
        _word(
          'waveform-monitor',
          _read('waveform-monitor', '6', model: 'RQ13K'),
        ),
        'red',
      );
    });

    test('that is an error is not readable now, for every entry', () {
      for (final entry in _queried) {
        for (final error in const [
          'ER401', 'ER402', 'ERR1', 'ERR2', 'ERR3', 'ERR4', 'ERR5', 'ERRA', //
        ]) {
          expect(
            readingOf(entry, error, model: 'PT-RQ25K'),
            const NotReadable(),
          );
        }
        expect(readingOf(entry, null, model: 'PT-RQ25K'), isNull);
      }
    });

    test('as a projector really writes it', () {
      const replies = {
        'picture-mode': ('GRA', 'graphic'),
        'gamma': ('DEF', 'default'),
        'dynamic-contrast': ('0', 'off'),
        'daylight-view': ('DLVI0=+00001', 'auto'),
        'color-space': ('CSPI1=+00000', 'native'),
        'dynamic-gamma': ('0', 'level-0'),
        'auto-iris-level': ('000', '0'),
        'manual-iris-intensity': ('255', '255'),
        'film-detection': ('FDTI1=+00000', 'off'),
        'uniformity-correction': ('UFMI1=+00011', 'pre'),
        'uniformity-mode': ('UFMI3=+00001', 'chroma'),
        'convergence-correction': ('CNVI1=+00000', 'off'),
        'freeze': ('0', 'off'),
        'back-color': ('0', 'blue'),
        'startup-logo': ('2', 'default-logo'),
        'warning-message': ('WMDI0=+00001', 'on'),
        'custom-masking': ('MSKI1=+00000', 'off'),
        'input-guide': ('1', 'simple'),
        'osd-position': ('2', 'center-left'),
        'osd-design': ('0', 'yellow'),
        'osd-memory': ('OMYI0=+00001', 'on'),
        'osd-rotation': ('OSRI1=+00000', 'off'),
        'menu-mode': ('MMDI1=+00000', 'normal'),
        'osd-language': ('ENG', 'english'),
        'waveform-monitor': ('0', 'off'),
        'waveform-line': ('WMLI0=+01200', '1200'),
        'shutter-fade-in': ('SEFS1=0.0', 'off'),
        'shutter-fade-out': ('SEFS2=0.0', 'off'),
        'backup-auto-switch': ('BACI3=+00000', 'off'),
        'no-signal-shutoff': ('00', 'disabled'),
        'no-signal-lights-out': ('SLOI1=+00000', 'disabled'),
        'no-signal-secondary-input': ('SINS1=OFF', 'off'),
        'startup-input': ('SISS1=LSU', 'last-used'),
        'displayport-signal-level': ('DPLI1=+00000', 'auto'),
        'hdmi-equalizer': ('HEQI1=+00002', 'level-2'),
        'hdmi-auto-color-space': ('HACI1=+00001', 'on'),
        'hdmi-auto-gamma': ('HAGI1=+00001', 'on'),
        'active-focus-optimizer': ('AFOI1=+00001', 'on'),
        'lens-type': ('LNEI1=+00003', 'et-d75le20'),
        'lens-throw-type': ('LNSI6=+00000', 'normal'),
        'mps-mode': ('MPSI1=+00000', 'off'),
        'projection-method': ('4', 'front-auto'),
        'screen-setting': ('0', '16-10'),
        'schedule': ('SCHI0=+00000', 'off'),
        'contrast': ('032', '32'),
        'brightness': ('032', '32'),
        'color': ('032', '32'),
        'tint': ('032', '32'),
        'sharpness': ('008', '8'),
        'noise-reduction': ('2', 'level-2'),
        'frame-response': ('FDYI0=+00000', 'normal'),
        'gradation-smoother': ('GRSI1=+00002', 'level-2'),
        'frame-lock': ('1', 'on'),
        'digital-zoom-mode': ('0', 'internal'),
        'aspect': ('0', 'default'),
        'color-format': ('2', 'auto'),
      };
      for (final MapEntry(key: id, value: (reply, word)) in replies.entries) {
        expect(_word(id, _read(id, reply)), word, reason: id);
      }
    });
  });

  group('what a command sets', () {
    test('is what the query answers after it, for every entry', () {
      for (final entry in _queried) {
        for (final series in knownSeriesKeys) {
          for (final command in entry.commands) {
            if (command == 'VXX:BACI1=+00010') continue;
            final after = readingAfter(entry, command, model: series);
            expect(
              after,
              readingOf(entry, _reply(entry, command), model: series),
              reason: '${entry.id} $command on $series',
            );
            expect(after, isNotNull);
          }
        }
      }
    });

    test('is a number inside the range as the entry writes it', () {
      final contrast = _entry('contrast');
      expect(entrySends(contrast, 'VCN:045'), isTrue);
      expect(entrySends(contrast, 'VCN:45'), isFalse);
      expect(entrySends(contrast, 'VBR:045'), isFalse);
      expect(
        readingAfter(contrast, 'VCN:045', model: ''),
        const NumberReading(45),
      );
    });

    test('is not known for another entry or a command without a value', () {
      final gamma = _entry('gamma');
      expect(readingAfter(gamma, 'VPM:CIN', model: ''), isNull);
      // Ends on the primary or the secondary input, never on "Toggle".
      final backup = _entry('backup-input');
      expect(entrySends(backup, 'VXX:BACI1=+00010'), isTrue);
      expect(readingAfter(backup, 'VXX:BACI1=+00010', model: ''), isNull);
      // Moves the lens and has no query.
      final load = _entry('lens-memory-load');
      expect(readingAfter(load, 'VXX:LNMI1=+00000', model: ''), isNull);
    });
  });

  group('the detected lens', () {
    test('is the name, however long, with and without the key', () {
      expect(detectedLensIn('LNES6=ET-D75LE20'), 'ET-D75LE20');
      expect(detectedLensIn('ET-D3LEU100'), 'ET-D3LEU100');
      final long = 'ET-${'D75LE20 ' * 20}X';
      expect(detectedLensIn('LNES6=$long'), long);
    });

    test('is nothing for an error, an empty name and no answer', () {
      for (final reply in ['LNES6=', 'LNES6= ', '', 'ER401', 'ERR1', null]) {
        expect(detectedLensIn(reply), isNull, reason: '$reply');
      }
    });
  });

  test('two readings are equal while they say the same', () {
    const a = PanelReadings(
      projectorId: '1',
      values: {'contrast': PanelValue(reading: NumberReading(40))},
      lens: 'ET-D75LE20',
    );
    const same = PanelReadings(
      projectorId: '1',
      values: {'contrast': PanelValue(reading: NumberReading(40))},
      lens: 'ET-D75LE20',
    );
    const other = PanelReadings(
      projectorId: '1',
      values: {
        'contrast': PanelValue(
          reading: NumberReading(40),
          sent: SentValue(NumberReading(45), SentOutcome.awaited),
        ),
      },
      lens: 'ET-D75LE20',
    );
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    expect(a, isNot(other));
  });

  test('the open items of a page are those of its open cards, in order', () {
    PanelItem item(String entry) => PanelItem(id: entry, entry: entry);
    final page = PanelPage(
      id: 'p',
      name: 'Show',
      cards: [
        PanelCard(id: 'a', title: 'A', items: [item('gamma')]),
        PanelCard(
          id: 'b',
          title: 'B',
          collapsed: true,
          items: [item('freeze')],
        ),
        PanelCard(id: 'c', title: 'C', items: [item('tint'), item('color')]),
      ],
    );
    expect(
      [for (final i in openItemsOf(page)) i.id],
      ['gamma', 'tint', 'color'],
    );
  });
}
