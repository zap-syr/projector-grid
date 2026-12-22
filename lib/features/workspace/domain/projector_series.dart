/// Which projector series a model name belongs to, so the Command Library
/// can tell which commands a projector lists. The match never guesses: a name
/// that is not in the table is "not checked", which the callers treat as
/// supported, never as unsupported.
library;

import 'command_library/library_entry.dart';

/// The series with a command list of their own. A key is the table's name;
/// models that share a list share a key where the lists are identical (see
/// the stem table).
const Set<String> kTableSeries = {
  'RQ45K',
  'RZ44K',
  'RQ35K',
  'RZ34K',
  'RQ25K',
  'RZ24K',
  'RQ50K',
  'RZ14K',
  'RQ32K',
  'RZ31K',
  'RS30K',
  'RQ22K',
  'RZ21K',
  'RS20K',
  'RZ16K',
  'RQ13K',
  'RZ12K',
  'RS11K',
  'RQ7',
  'RZ7',
  'REQ12',
  'REQ15',
  'REZ12',
  'REZ15',
  'RZ970',
  'RZ770',
  'RZ670',
  'RZ570',
  'MZ670',
  'MZ10K',
  'MZ20K',
  'RCQ10',
  'RCQ80',
  'RDQ11',
  'RZ120',
  'HTQ20',
  'DZ13K',
  'DZ21K2',
  'DZ780',
  'DZ870',
};

/// Series that are not one of [kTableSeries], with a partial list: an entry
/// names them only where it is known to. The Library reads an entry that does
/// not name one as not listed (badge, "Not on" line); a panel send never skips
/// them (`projectorTakes`).
const Set<String> kNamedOnlySeries = {
  'RZ990',
  'FRQ60',
  'FRQ50',
  'FRZ60',
  'FRZ55',
};

/// The model names (stems) of each series. A stem is the name without `PT-`,
/// the install-variant wrapper and the region letters; no stem is in two
/// series. Prefix matching would be wrong here: MZ10K, MZ13K and MZ16K share
/// one list while MZ11K, MZ14K, MZ17K and MZ20K share another.
///
/// RS30K, RS20K and RS11K have the same names as RZ31K, RZ21K and RZ12K and
/// their lists differ only in blanking ranges, so those names map to the RZ
/// key; RCQ80 shares the RCQ10 names. RQ35K2 / RZ34K2 (and RZ330) are taken
/// as variants of RQ35K / RZ34K: the model name cannot tell them apart.
const Map<String, List<String>> _stemsBySeries = {
  'RQ45K': ['RQ45K'],
  'RZ44K': ['RZ44K', 'RZ430K'],
  'RQ35K': ['RQ35K', 'RQ35K2'],
  'RZ34K': ['RZ34K', 'RZ34K2', 'RZ330'],
  'RQ25K': ['RQ25K', 'RQ18K'],
  'RZ24K': ['RZ24K', 'RZ17K'],
  'RQ50K': ['RQ50K'],
  'RZ14K': ['RZ14K'],
  'RQ32K': ['RQ32K'],
  'RZ31K': ['RZ31K', 'RS30K', 'RZ300'],
  'RQ22K': ['RQ22K'],
  'RZ21K': ['RZ21K', 'RS20K'],
  'RZ16K': ['RZ16K'],
  'RQ13K': ['RQ13K'],
  'RZ12K': ['RZ12K', 'RS11K'],
  'RQ7': ['RQ7', 'RQ6'],
  'RZ7': ['RZ7', 'RZ6'],
  'REQ12': ['REQ12', 'REQ10', 'REQ80', 'EQ120'],
  'REQ15': ['REQ15'],
  'REZ12': ['REZ12', 'REZ10', 'REZ80'],
  'REZ15': ['REZ15'],
  'RZ970': ['RZ970', 'RW930', 'RX110', 'RW93', 'RZ98'],
  'RZ770': ['RZ770', 'RW730'],
  'RZ670': ['RZ670', 'RW630', 'RZ671', 'RW63', 'RX70', 'RZ68'],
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
  'RDQ11': ['RDQ11', 'RDQ10', 'RDQ80', 'RDQ90', 'DQ100', 'DQ80', 'DQ90'],
  'RZ120': ['RZ120', 'SXP12K10'],
  'HTQ20': ['HTQ20'],
  'DZ13K': [
    'DZ13K',
    'DZ10K',
    'DZ981',
    'DZ985',
    'DS12K',
    'DS955',
    'DW11K',
    'DW935',
  ],
  'DZ21K2': ['DZ21K2', 'DZ16K2', 'DZ18K2', 'DS20K2', 'DW17K2'],
  'DZ780': [
    'DZ780',
    'DZ675',
    'DZ88',
    'D601',
    'D605',
    'DW750',
    'DW85',
    'DX820',
    'DX92',
  ],
  'DZ870': ['DZ870', 'DZ97', 'DW830', 'DW93', 'DX100', 'DX110'],
  'RZ990': ['RZ990', 'RZ890', 'RZ790', 'RZ690', 'RZ99'],
  'FRQ60': ['FRQ60'],
  'FRQ50': ['FRQ50'],
  'FRZ60': ['FRZ60', 'FRZ50'],
  'FRZ55': ['FRZ55'],
};

final Map<String, String> _seriesByStem = {
  for (final MapEntry(:key, :value) in _stemsBySeries.entries)
    for (final stem in value) stem: key,
};

/// The stems of every series, for tests that check no stem is listed twice.
int get seriesStemCount =>
    _stemsBySeries.values.fold(0, (sum, stems) => sum + stems.length);

/// How many distinct stems the lookup holds.
int get seriesDistinctStemCount => _seriesByStem.length;

/// Every series key [seriesOf] can answer with.
Set<String> get knownSeriesKeys => _stemsBySeries.keys.toSet();

/// Letters after the model name that Panasonic adds per sales region. They
/// are not documented, so they are removed one at a time and only a result
/// that is a known stem counts.
const List<String> _regionSuffixes = [
  'EJ',
  'UG',
  'D',
  'E',
  'J',
  'U',
  'X',
  'T',
  'A',
];

/// `SRQ25KC`, `FRZ570C`, `FD605CB`: the install variant of a base model, with
/// the S or F in front and the C or CB behind.
final RegExp _installWrapper = RegExp(r'^[SF](.+?)(?:CB|C)$');

/// The series key of the model [modelName] (the projector's `QID` answer, with
/// or without `PT-`), or null when it is not in the table: "not checked".
String? seriesOf(String modelName) =>
    _seriesByName.putIfAbsent(modelName, () => _lookUpSeries(modelName));

/// A wall repeats a few model names, and the panel asks about each of them for
/// every item and option.
final Map<String, String?> _seriesByName = {};

String? _lookUpSeries(String modelName) {
  var text = modelName.trim().toUpperCase();
  if (text.startsWith('PT-')) text = text.substring(3);
  for (final candidate in _candidates(text)) {
    final series = _seriesByStem[candidate];
    if (series != null) return series;
  }
  return null;
}

Iterable<String> _candidates(String text) sync* {
  final bases = [text];
  for (final suffix in _regionSuffixes) {
    if (text.length > suffix.length && text.endsWith(suffix)) {
      bases.add(text.substring(0, text.length - suffix.length));
    }
  }
  for (final base in bases) {
    yield base;
    final wrapped = _installWrapper.firstMatch(base);
    if (wrapped != null) yield wrapped.group(1)!;
  }
}

/// Whether the projector named [modelName] lists [entry]. A model that is
/// not in the table counts as supported.
bool entrySupportsModel(LibraryEntry entry, String modelName) =>
    entry.supportsSeries(seriesOf(modelName));

/// How many of the projectors [modelNames] list [entry]; unknown models
/// count as supported. The Library's badge reads `8 of 12` from this.
int supportCount(LibraryEntry entry, Iterable<String> modelNames) => [
  for (final name in modelNames)
    if (entrySupportsModel(entry, name)) name,
].length;
