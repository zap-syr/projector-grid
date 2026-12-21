import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

/// The model names (QID answers, without `PT-`) each series answers to.
const _namesBySeries = <String, List<String>>{
  'RQ45K': ['RQ45K'],
  'RZ44K': ['RZ44K', 'RZ430K'],
  'RQ35K': ['RQ35K'],
  'RZ34K': ['RZ34K'],
  'RQ25K': ['RQ18K', 'RQ25K'],
  'RZ24K': ['RZ17K', 'RZ24K'],
  'RQ50K': ['RQ50K'],
  'RZ14K': ['RZ14K'],
  'RQ32K': ['RQ32K'],
  'RZ31K': ['RS30K', 'RZ300', 'RZ31K'],
  'RQ22K': ['RQ22K'],
  'RZ21K': ['RS20K', 'RZ21K'],
  'RZ16K': ['RZ16K'],
  'RQ13K': ['RQ13K'],
  'RZ12K': ['RS11K', 'RZ12K'],
  'RQ7': ['RQ7', 'RQ6'],
  'RZ7': ['RZ7', 'RZ6'],
  'REQ12': ['REQ10', 'REQ12', 'REQ80'],
  'REZ12': ['REZ10', 'REZ12', 'REZ80'],
  'RZ970': ['RW930', 'RX110', 'RZ970'],
  'RZ770': ['RZ770', 'RW730'],
  'RZ670': ['RW630', 'RZ670', 'RZ671'],
  'RZ570': ['RZ570', 'RZ575'],
  'MZ670': [
    'MW530',
    'MW531',
    'MW630',
    'MW631',
    'MZ570',
    'MZ571',
    'MZ670',
    'MZ671',
  ],
  'MZ10K': ['MZ10K', 'MZ13K', 'MZ16K'],
  'MZ20K': ['MZ11K', 'MZ14K', 'MZ17K', 'MZ20K'],
  'RCQ10': ['RCQ10', 'RCQ80', 'RQ100'],
  'RDQ11': ['DQ100', 'DQ80', 'DQ90', 'RDQ10', 'RDQ11', 'RDQ80', 'RDQ90'],
  'RZ120': ['RZ120', 'SXP12K10'],
  'DZ13K': [
    'DS12K',
    'DS955',
    'DW11K',
    'DW935',
    'DZ10K',
    'DZ13K',
    'DZ981',
    'DZ985',
  ],
  'DZ21K2': ['DS20K2', 'DW17K2', 'DZ16K2', 'DZ18K2', 'DZ21K2'],
  'DZ780': [
    'D601',
    'D605',
    'DW750',
    'DW85',
    'DX820',
    'DX92',
    'DZ675',
    'DZ780',
    'DZ88',
  ],
  'DZ870': ['DW830', 'DW93', 'DX100', 'DX110', 'DZ870', 'DZ97'],
  // Models with a command list but no known QID name list.
  'REQ15': ['REQ15'],
  'REZ15': ['REZ15'],
  'RZ990': ['RZ990', 'RZ890', 'RZ790', 'RZ690'],
  'FRQ60': ['FRQ60'],
  'FRQ50': ['FRQ50'],
  'FRZ60': ['FRZ60', 'FRZ50'],
  'FRZ55': ['FRZ55'],
};

void main() {
  group('seriesOf', () {
    test(
      'every listed model name maps to its series, with and without PT-',
      () {
        for (final MapEntry(:key, :value) in _namesBySeries.entries) {
          for (final name in value) {
            expect(seriesOf(name), key, reason: name);
            expect(seriesOf('PT-$name'), key, reason: 'PT-$name');
          }
        }
      },
    );

    test(
      'RS30K, RS20K and RS11K read as the RZ series they share names with',
      () {
        expect(seriesOf('PT-RS30K'), seriesOf('PT-RZ31K'));
        expect(seriesOf('PT-RS20K'), seriesOf('PT-RZ21K'));
        expect(seriesOf('PT-RS11K'), seriesOf('PT-RZ12K'));
      },
    );

    test('is not case sensitive and trims', () {
      expect(seriesOf('  pt-rq25k '), 'RQ25K');
    });

    test('drops one region suffix', () {
      expect(seriesOf('PT-RQ25KEJ'), 'RQ25K');
      expect(seriesOf('PT-REQ10UG'), 'REQ12');
      expect(seriesOf('RZ970A'), 'RZ970');
      expect(seriesOf('PT-RZ34KE'), 'RZ34K');
      expect(seriesOf('PT-MZ20KU'), 'MZ20K');
      expect(seriesOf('PT-RZ21KJ'), 'RZ21K');
      expect(seriesOf('PT-RQ32KX'), 'RQ32K');
      expect(seriesOf('PT-RQ13KT'), 'RQ13K');
      expect(seriesOf('PT-RZ16KD'), 'RZ16K');
    });

    test('never cuts a name that is a stem on its own', () {
      expect(seriesOf('RQ13K'), 'RQ13K');
      expect(seriesOf('RQ13'), isNull);
    });

    test('the S install variant is the base model', () {
      expect(seriesOf('PT-SRQ25KC'), 'RQ25K');
      expect(seriesOf('SRZ31KC'), 'RZ31K');
      expect(seriesOf('PT-SMZ20KC'), 'MZ20K');
      expect(seriesOf('SRZ300C'), 'RZ31K');
      expect(seriesOf('SRZ430KC'), 'RZ44K');
    });

    test('the F install variant keeps its own stems', () {
      expect(seriesOf('FRZ570C'), 'RZ570');
      expect(seriesOf('PT-FRZ120C'), 'RZ120');
      expect(seriesOf('FRQ100C'), 'RCQ10');
      expect(seriesOf('FDQ100C'), 'RDQ11');
      expect(seriesOf('FEQ120C'), 'REQ12');
      for (final name in [
        'FD601C',
        'FD605CB',
        'FDW85C',
        'FDX92C',
        'FDZ675CB',
      ]) {
        expect(seriesOf(name), 'DZ780', reason: name);
      }
      expect(seriesOf('FDZ88C'), 'DZ780');
      for (final name in ['FRW93C', 'FRX110C', 'FRZ98C']) {
        expect(seriesOf(name), 'RZ970', reason: name);
      }
      for (final name in ['FRW63C', 'FRX70C', 'FRZ68C']) {
        expect(seriesOf(name), 'RZ670', reason: name);
      }
    });

    test('a name that is not in the table is not checked', () {
      expect(seriesOf(''), isNull);
      expect(seriesOf('PT-ZZ99K'), isNull);
      expect(seriesOf('PT-RQ6L'), isNull);
      expect(seriesOf('PT-RZ7L'), isNull);
    });

    test('no stem is listed under two series', () {
      expect(seriesDistinctStemCount, seriesStemCount);
    });

    test('every series the catalog names can be the answer', () {
      final named = {
        for (final e in kLibraryCatalog) ...e.series,
        for (final e in kLibraryCatalog)
          if (e.kind is ChoiceKind)
            for (final o in (e.kind as ChoiceKind).options) ...?o.series,
      };
      expect(named.difference({...kTableSeries, ...kNamedOnlySeries}), isEmpty);
    });
  });

  group('supportCount', () {
    final quadPixelDrive = libraryEntryById('quad-pixel-drive')!;

    test('counts the models whose series lists the entry', () {
      expect(
        supportCount(quadPixelDrive, ['PT-RQ25K', 'PT-RQ32K', 'PT-RZ24K']),
        2,
      );
    });

    test('counts a model that is not in the table as supported', () {
      expect(
        supportCount(quadPixelDrive, ['PT-RZ24K', 'PT-ZZ99K', 'unknown']),
        2,
      );
    });

    test('an entry without a series is listed by every model', () {
      final freeze = libraryEntryById('freeze')!;
      expect(supportCount(freeze, ['PT-RZ24K', 'PT-MZ670', 'x']), 3);
    });

    test('no models count zero', () {
      expect(supportCount(quadPixelDrive, const []), 0);
    });
  });
}
