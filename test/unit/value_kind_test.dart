import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';

const _padded = ValueKind.padded('ABL:', width: 3, min: -16, max: 16, start: 0);
const _signed = ValueKind.signedFive(
  'VXX:WMLI0=',
  min: -5,
  max: 2399,
  start: 0,
);
const _plain = ValueKind.plain(
  'VXX:HLGS1=',
  decimals: 2,
  min: 100,
  max: 162,
  start: 120,
);

void main() {
  group('how a number is written', () {
    test('zero padded, the minus sign counted in the width', () {
      expect(_padded.command(-16), 'ABL:-16');
      expect(_padded.command(-5), 'ABL:-05');
      expect(_padded.command(0), 'ABL:000');
      expect(_padded.command(5), 'ABL:005');
      expect(_padded.command(16), 'ABL:016');
    });

    test('a sign and five digits', () {
      expect(_signed.command(-5), 'VXX:WMLI0=-00005');
      expect(_signed.command(0), 'VXX:WMLI0=+00000');
      expect(_signed.command(5), 'VXX:WMLI0=+00005');
      expect(_signed.command(12), 'VXX:WMLI0=+00012');
      expect(_signed.command(2399), 'VXX:WMLI0=+02399');
    });

    test('plain with its decimals and no plus sign', () {
      expect(_plain.command(100), 'VXX:HLGS1=1.00');
      expect(_plain.command(120), 'VXX:HLGS1=1.20');
      expect(_plain.command(162), 'VXX:HLGS1=1.62');
      expect(_plain.command(105), 'VXX:HLGS1=1.05');
      expect(_plain.text(5), '0.05');
      expect(_plain.text(-5), '-0.05');
    });

    test('the field, the log and the hint read it as a person does', () {
      expect(_padded.text(-5), '-5');
      expect(_padded.text(5), '5');
      expect(_padded.rangeText, '-16 to 16');
      expect(_signed.text(12), '12');
      expect(_signed.rangeText, '-5 to 2399');
      expect(_plain.text(120), '1.20');
      expect(_plain.rangeText, '1.00 to 1.62');
    });
  });

  group('text to number', () {
    test('a comma is the decimal point, and a short fraction is filled', () {
      expect(_plain.parse('1,2'), 120);
      expect(_plain.parse('1.2'), 120);
      expect(_plain.parse('1.'), 100);
      expect(_plain.parse('1'), 100);
      expect(_plain.parse('2'), 200);
    });

    test('text that is no number is none', () {
      for (final text in ['', '-', '.', ',5', 'a', '1.234', '1.2.3']) {
        expect(_plain.parse(text), isNull, reason: text);
      }
      expect(_padded.parse('1.5'), isNull);
      expect(_padded.parse('-'), isNull);
    });

    test('a number out of the range is read, not held', () {
      expect(_padded.parse('99'), 99);
      expect(_padded.parse('-99'), -99);
    });
  });

  group('a command back to its number', () {
    test('every number of every Value entry goes and comes back', () {
      final kinds = [
        for (final e in kLibraryCatalog)
          if (e.kind case final ValueKind kind) kind,
      ];
      expect(kinds, isNotEmpty);
      for (final kind in kinds) {
        for (var n = kind.min; n <= kind.max; n++) {
          final command = kind.command(n);
          expect(kind.numberIn(command), n, reason: command);
          expect(kind.parse(kind.text(n)), n, reason: command);
          expect(kind.stepsOf(kind.toNumber(n)), n, reason: command);
        }
      }
    });

    test('only in the form this kind writes, and only in the range', () {
      expect(_padded.numberIn('ABL:005'), 5);
      for (final other in [
        'ABL:5',
        'ABL:0005',
        'ABL:099',
        'ABL:',
        'ABL:+05',
        'AVL:005',
      ]) {
        expect(_padded.numberIn(other), isNull, reason: other);
      }
      expect(_plain.numberIn('VXX:HLGS1=1.2'), isNull);
      expect(_plain.numberIn('VXX:HLGS1=+1.20'), isNull);
      expect(_signed.numberIn('VXX:WMLI0=12'), isNull);
    });
  });

  group('the number of a panel file', () {
    test('is the number a person reads', () {
      expect(_plain.toNumber(120), 1.2);
      expect(_padded.toNumber(-5), -5);
      expect(_plain.stepsOf(1.2), 120);
      expect(_plain.stepsOf(1), 100);
      expect(_padded.stepsOf(5.0), 5);
    });

    test('another type, out of the range or between steps is none', () {
      for (final bad in <Object?>[
        null,
        '40',
        true,
        double.nan,
        double.infinity,
        17,
        -17,
        1.5,
        1e300,
      ]) {
        expect(_padded.stepsOf(bad), isNull, reason: '$bad');
      }
      expect(_plain.stepsOf(1.205), isNull);
      expect(_plain.stepsOf(1.63), isNull);
    });

    test('a number that overflows when scaled is none', () {
      for (final bad in [1e307, -1e308, double.maxFinite]) {
        expect(_plain.stepsOf(bad), isNull, reason: '$bad');
      }
    });
  });
}
