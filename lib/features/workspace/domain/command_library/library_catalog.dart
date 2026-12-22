/// The commands the panel can offer: every entry that sends one command, an
/// On / Off pair, one of several codes, a number in a range or a step each
/// way.
///
/// Every command string is protocol data. An entry's `series` lists the
/// projector series whose command list has it; an option's `series` is set
/// only where the options of one entry differ between series. `maySeries`, on
/// either, adds series the panel still sends to.
library;

import '../projector_series.dart';
import 'library_entry.dart';

/// Projector families as the entries list them (a lower-case token in a
/// series spec); an upper-case token is one series.
const Map<String, List<String>> _families = {
  'rq45k': ['RQ45K', 'RZ44K'],
  'rq35k': ['RQ35K', 'RZ34K'],
  'rq25k': ['RQ25K', 'RZ24K'],
  'rq32k': ['RQ32K', 'RZ31K', 'RS30K'],
  'rq22k': ['RQ22K', 'RZ21K', 'RS20K', 'RZ16K'],
  'rq13k': ['RQ13K', 'RZ12K', 'RS11K'],
  'rq7': ['RQ7', 'RZ7'],
  'req': ['REQ12', 'REQ15'],
  'rez': ['REZ12', 'REZ15'],
  'mz': ['MZ10K', 'MZ20K'],
  'rcq': ['RCQ10', 'RCQ80', 'RDQ11', 'RZ120'],
  'rz970': ['RZ970', 'RZ770', 'RZ670'],
  'rz570': ['RZ570', 'MZ670'],
  'dz': ['DZ13K', 'DZ21K2', 'DZ780', 'DZ870'],
  'fr': ['FRQ60', 'FRQ50', 'FRZ60', 'FRZ55'],
  'frq': ['FRQ60', 'FRQ50'],
  'frz': ['FRZ60', 'FRZ55'],
};

/// The series named by [spec], a space separated list of families and
/// series.
Set<String> _t(String spec) => {
  for (final token in spec.split(' '))
    ...(_families[token] ??
        [
          if (kTableSeries.contains(token))
            token
          else
            throw ArgumentError.value(token, 'spec', 'not a series'),
        ]),
};

/// The series an "all but" spec never covers: their lists lack much that the
/// others have, so an entry or option reaches them only by naming them.
final Set<String> _namedOnly = _t('RZ990 fr');

/// Every other series with a command list except those in [spec], and then the
/// series in [add].
Set<String> _not(String spec, {String? add}) => {
  ...kTableSeries.difference(_namedOnly).difference(_t(spec)),
  if (add != null) ..._t(add),
};

/// [base] without the series in [spec].
Set<String> _less(Set<String> base, String spec) => base.difference(_t(spec));

LibraryOption _o(
  String id,
  String label,
  String command, [
  Set<String>? s,
  Set<String> may = const {},
]) => LibraryOption(id, label, command, series: s, maySeries: may);

/// Memory 1 to 10 of a lens memory command: memory n is `+0000(n-1)`.
List<LibraryOption> _memories(String key) => [
  for (var i = 1; i <= 10; i++)
    _o('memory-$i', 'Memory $i', '$key=+0000${i - 1}'),
];

/// The twelve fade times shown in seconds; zero reads `Off`.
List<LibraryOption> _fades(int which) => [
  for (final s in const [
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
    _o(
      s == '0.0' ? 'off' : '${s.replaceAll('.', '-')}s',
      s == '0.0' ? 'Off' : '$s s',
      'VXX:SEFS$which=$s',
    ),
];

Set<String> get _userLogoSeries =>
    _not('rq45k rq7 rez HTQ20 REQ15', add: 'RZ990 fr');
Set<String> get _startupUserLogoSeries =>
    _not('rq45k rq7 HTQ20 REQ15 REZ15', add: 'RZ990 fr');
Set<String> get _userImageSeries => _t('rq45k rq7 HTQ20 REQ15 REZ15');

/// The series that take more ET-D75LE lenses than the ET-D75LE95 alone.
Set<String> get _manyLensSeries => _t('rq35k rq25k RQ50K RZ14K rq32k rq22k');

/// The series with a built-in speaker.
Set<String> get _speakerSeries => _t('rz570 FRQ60 FRQ50 FRZ60 FRZ55');

/// The picture levels, three digits from 1 to 63.
ValueKind _pictureLevel(String prefix) =>
    ValueKind.padded(prefix, width: 3, min: 1, max: 63, start: 32);

/// The iris levels, three digits from 0 to 255.
ValueKind _irisLevel(String prefix) =>
    ValueKind.padded(prefix, width: 3, min: 0, max: 255, start: 128);

/// The series that list the legacy picture-in-picture windows.
Set<String> get _pipSeries =>
    _t('rz970 dz RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K RZ570');

/// The series with the four lamp sets (the DZ21K2 has fourteen).
final Set<String> _lampSetsA = _t('DZ13K DZ780 DZ870');

/// The entry with this id, or null for an id this version does not know (a
/// panel saved by a newer one).
LibraryEntry? libraryEntryById(String id) => _entriesById[id];

final Map<String, LibraryEntry> _entriesById = {
  for (final e in kLibraryCatalog) e.id: e,
};

/// All entries, in the order the Library lists them within a category.
final List<LibraryEntry> kLibraryCatalog = [
  // ---- Picture ----
  LibraryEntry(
    id: 'picture-mode',
    name: 'Picture mode',
    description: 'Sets the picture look for the source or the room.',
    category: LibraryCategory.picture,
    query: 'QPM',
    kind: ChoiceKind([
      _o('dynamic', 'Dynamic', 'VPM:DYN'),
      _o('natural', 'Natural', 'VPM:NAT'),
      _o('standard', 'Standard', 'VPM:STD'),
      _o('cinema', 'Cinema', 'VPM:CIN'),
      _o('graphic', 'Graphic', 'VPM:GRA', _not('HTQ20 MZ670', add: 'RZ990 fr')),
      _o('dicom-sim', 'DICOM sim.', 'VPM:DIC', _not('HTQ20', add: 'RZ990 fr')),
      _o(
        'user',
        'User',
        'VPM:USR',
        _t(
          'rq45k rq35k rq25k RQ50K RZ14K rq32k rq22k rq13k MZ20K DZ13K DZ21K2',
        ),
        _t('rz970'),
      ),
      _o(
        'rec-709',
        'Rec.709',
        'VPM:709',
        _t(
          'DZ780 DZ870 HTQ20 mz RCQ10 RCQ80 RDQ11 req rez rq7 RZ120 RZ570 '
          'RZ670 RZ770 RZ970 RZ990 fr',
        ),
      ),
      _o('digital-art', 'Digital art', 'VPM:DAR', _t('rq7 HTQ20')),
      _o('rec-2020', 'Rec.2020', 'VPM:202', _t('HTQ20')),
      _o('dci-p3', 'DCI-P3', 'VPM:DP3', _t('HTQ20')),
      _o('black-board', 'Black board', 'VPM:BBD', _t('MZ670')),
      _o('white-board', 'White board', 'VPM:WBD', _t('MZ670')),
    ]),
  ),
  LibraryEntry(
    id: 'default-picture-mode',
    name: 'Default picture mode',
    description: 'Sets the picture mode a new signal starts in.',
    category: LibraryCategory.picture,
    query: 'QVX:DPMS1',
    series: _t('rq7 req rez mz rcq RZ990'),
    maySeries: _t('HTQ20'),
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VXX:DPMS1=AUT'),
      _o('standard', 'Standard', 'VXX:DPMS1=STD'),
      _o('dynamic', 'Dynamic', 'VXX:DPMS1=DYN'),
      _o('natural', 'Natural', 'VXX:DPMS1=NAT'),
      _o('cinema', 'Cinema', 'VXX:DPMS1=CIN'),
      _o('graphic', 'Graphic', 'VXX:DPMS1=GRA'),
      _o('dicom-sim', 'DICOM sim.', 'VXX:DPMS1=DIC'),
      _o('rec-709', 'Rec.709', 'VXX:DPMS1=709'),
      _o('user', 'User', 'VXX:DPMS1=USR', _t('MZ20K')),
    ]),
  ),
  LibraryEntry(
    id: 'contrast',
    name: 'Contrast',
    description: 'Sets the white level, to match a source or the room.',
    category: LibraryCategory.picture,
    query: 'QVR',
    kind: _pictureLevel('VCN:'),
  ),
  LibraryEntry(
    id: 'brightness',
    name: 'Brightness',
    description:
        'Sets the black level when shadows look washed out or crushed.',
    category: LibraryCategory.picture,
    query: 'QVB',
    kind: _pictureLevel('VBR:'),
  ),
  LibraryEntry(
    id: 'color',
    name: 'Color',
    description: 'Sets the saturation when a source looks pale or too strong.',
    category: LibraryCategory.picture,
    query: 'QVC',
    kind: _pictureLevel('VCO:'),
  ),
  LibraryEntry(
    id: 'tint',
    name: 'Tint',
    description: 'Shifts the hue when skin tones lean to green or red.',
    category: LibraryCategory.picture,
    query: 'QVT',
    kind: _pictureLevel('VTN:'),
  ),
  LibraryEntry(
    id: 'sharpness',
    name: 'Sharpness',
    description: 'Sets the edge enhancement for a soft or ringing source.',
    category: LibraryCategory.picture,
    query: 'QVS',
    kind: const ValueKind.padded('VSR:', width: 3, min: 0, max: 15, start: 8),
  ),
  LibraryEntry(
    id: 'gamma',
    name: 'Gamma',
    description: 'Picks the gamma curve for the content, HDR or standard.',
    category: LibraryCategory.picture,
    query: 'QGA',
    series: _not('MZ10K MZ20K MZ670', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('default', 'Default', 'VGA:DEF'),
      _o('1-8', '1.8', 'VGA:1.8'),
      _o(
        '1-0',
        '1.0',
        'VGA:1.0',
        _not('MZ10K MZ20K MZ670 req rez rq7', add: 'frq'),
      ),
      _o('2-0', '2.0', 'VGA:2.0'),
      _o('2-2', '2.2', 'VGA:2.2'),
      for (final g in const ['2.1', '2.3', '2.4', '2.5', '2.6', '2.7', '2.8'])
        _o(
          g.replaceAll('.', '-'),
          g,
          'VGA:$g',
          _not('mz rz570 DZ780 DZ870 rz970 rcq req rez rq7', add: 'frq'),
        ),
      _o(
        'user-1',
        'User 1',
        'VGA:US1',
        _not('mz rz570 DZ780 DZ870 RZ670', add: 'RZ990 frq'),
      ),
      _o(
        'user-2',
        'User 2',
        'VGA:US2',
        _not('mz rz570 DZ780 DZ870 rz970 rcq req rez rq7', add: 'frq'),
      ),
      _o(
        'dicom',
        'DICOM',
        'VGA:DIC',
        _not('mz rz570 DZ780 DZ870 rz970 rcq req rez rq7', add: 'frq'),
      ),
      _o(
        'hlg',
        'HDR HLG',
        'VGA:HD1',
        _not('mz rz570 dz rz970 rq13k RCQ10 RCQ80 RZ120', add: 'frq'),
      ),
      _o(
        'st2084-500',
        'HDR ST2084-500',
        'VGA:HD2',
        _not('mz rz570 dz rz970 rq13k RCQ10 RCQ80 RZ120', add: 'frq'),
      ),
      _o(
        'st2084-1000',
        'HDR ST2084-1000',
        'VGA:HD3',
        _not('mz rz570 dz rz970 rq13k RCQ10 RCQ80 RZ120', add: 'frq'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'dynamic-contrast',
    name: 'Dynamic contrast',
    description: 'Adds punch in bright rooms; turn it off for calibrated runs.',
    category: LibraryCategory.picture,
    query: 'QAI',
    series: _not('DZ780 RZ570', add: 'RZ990 fr'),
    maySeries: _t('RZ570 DZ780'),
    kind: ChoiceKind([
      _o('off', 'Off', 'OAI:0'),
      _o('mode-1', '1', 'OAI:1'),
      // The two series that may work with the entry have no mode 2.
      _o('mode-2', '2', 'OAI:2', _not('DZ780 RZ570', add: 'RZ990 fr')),
      _o('mode-3', '3', 'OAI:3', _not('MZ670 DZ780 RZ570', add: 'RZ990')),
      _o('user', 'User', 'OAI:4', _not('MZ670 DZ780 RZ570', add: 'RZ990')),
    ]),
  ),
  LibraryEntry(
    id: 'daylight-view',
    name: 'Daylight view',
    description: 'Lifts the picture for rehearsals with the house lights on.',
    category: LibraryCategory.picture,
    query: 'QVX:DLVI0',
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:DLVI0=+00000'),
      _o('auto', 'Auto', 'VXX:DLVI0=+00001'),
      for (var i = 2; i <= 9; i++)
        _o(
          'level-$i',
          '$i',
          'VXX:DLVI0=+0000$i',
          i <= 4
              ? null
              : i <= 6
              ? _not('RZ570 MZ670', add: 'RZ990 frq')
              : _t('rq7 req rez'),
          i <= 6 ? const {} : _t('HTQ20'),
        ),
    ]),
  ),
  LibraryEntry(
    id: 'noise-reduction',
    name: 'Noise reduction',
    description: 'Cleans up a noisy camera feed.',
    category: LibraryCategory.picture,
    query: 'QNS',
    kind: ChoiceKind([
      _o('off', 'Off', 'VNS:0'),
      _o('level-1', '1', 'VNS:1'),
      _o('level-2', '2', 'VNS:2'),
      _o('level-3', '3', 'VNS:3'),
      for (var i = 4; i <= 6; i++)
        _o(
          'level-$i',
          '$i',
          'VNS:$i',
          _t('RS20K RZ16K RZ21K'),
          _t('rq45k rq35k rq25k RQ50K RZ14K RQ22K rq7 req rez HTQ20'),
        ),
    ]),
  ),
  LibraryEntry(
    id: 'digital-cinema-reality',
    name: 'Digital cinema reality',
    description: 'Sets how the cadence of 24p film content is handled.',
    category: LibraryCategory.picture,
    query: 'QPD',
    kind: ChoiceKind([
      _o('auto', 'Auto', 'OPD:0'),
      _o('off', 'Off', 'OPD:1'),
      _o('fixed', '30p/25p fixed', 'OPD:2'),
    ]),
  ),
  LibraryEntry(
    id: 'color-space',
    name: 'Color space',
    description: 'Matches the color gamut to the content.',
    category: LibraryCategory.picture,
    query: 'QVX:CSPI1',
    series: _t(
      'rq45k rq35k rq25k RQ50K RZ14K rq32k rq22k rq7 req rez RDQ11 HTQ20',
    ),
    kind: ChoiceKind([
      _o('native', 'Native', 'VXX:CSPI1=+00000'),
      _o('itu-709', 'ITU-709', 'VXX:CSPI1=+00001'),
      _o('dci-p3', 'DCI-P3', 'VXX:CSPI1=+00002'),
      _o('itu-2020', 'ITU-2020', 'VXX:CSPI1=+00003'),
    ]),
  ),
  LibraryEntry(
    id: 'frame-response',
    name: 'Frame response',
    description: 'Trades smoothness for latency; Fast suits a live camera.',
    category: LibraryCategory.picture,
    query: 'QVX:FDYI0',
    series: _not('MZ670', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:FDYI0=+00000'),
      _o(
        'fixed',
        'Fixed',
        'VXX:FDYI0=+00005',
        _not('MZ670 RZ570', add: 'RZ990 frq'),
      ),
      _o(
        'fast',
        'Fast',
        'VXX:FDYI0=+00001',
        _not(
          'MZ670 HTQ20 MZ20K RDQ11 req rez rq25k rq45k rq7 RZ14K',
          add: 'RZ990 fr',
        ),
      ),
      _o(
        'compatible-normal',
        'Compatible normal',
        'VXX:FDYI0=+00010',
        _t('DZ21K2'),
      ),
      _o(
        'compatible-fast',
        'Compatible fast',
        'VXX:FDYI0=+00011',
        _t('DZ21K2'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'quad-pixel-drive',
    name: 'Quad Pixel Drive',
    description: 'Turns the sharpness mode of the 4K models on or off.',
    category: LibraryCategory.picture,
    query: 'QVX:QPDI1',
    series: _t('HTQ20 REQ12 REQ15 RQ13K RQ22K RQ25K RQ32K RQ35K RQ45K RQ7'),
    kind: const ToggleKind(on: 'VXX:QPDI1=+00001', off: 'VXX:QPDI1=+00000'),
  ),

  // ---- Advanced ----
  LibraryEntry(
    id: 'dynamic-gamma',
    name: 'Dynamic gamma',
    description: 'Sets the strength of the contrast curve of the dynamic contrast block.',
    category: LibraryCategory.advanced,
    query: 'QAI:D',
    series: _not('DZ780 MZ670 RZ570', add: 'RZ990'),
    kind: ChoiceKind([
      for (var i = 0; i <= 3; i++) _o('level-$i', '$i', 'OAI:D$i'),
    ]),
  ),
  LibraryEntry(
    id: 'auto-iris-level',
    name: 'Auto iris contrast level',
    description: 'Sets how strongly the automatic iris follows the picture.',
    category: LibraryCategory.advanced,
    query: 'QAI:A',
    series: _not('DZ780 MZ670 RZ570', add: 'RZ990'),
    kind: _irisLevel('OAI:A'),
  ),
  LibraryEntry(
    id: 'manual-iris-intensity',
    name: 'Manual iris intensity',
    description: 'Sets the iris by hand, to trade light for deeper black.',
    category: LibraryCategory.advanced,
    query: 'QAI:M',
    series: _not('DZ780 MZ670 RZ570', add: 'RZ990'),
    kind: _irisLevel('OAI:M'),
  ),
  LibraryEntry(
    id: 'hlg-system-gamma',
    name: 'HDR HLG system gamma',
    description: 'Adjusts an HLG picture to the brightness of the screen.',
    category: LibraryCategory.advanced,
    query: 'QVX:HLGS1',
    series: _t(
      'rq45k rq35k rq25k RQ50K RZ14K RQ32K RQ22K rq7 req rez RDQ11 HTQ20 frq',
    ),
    kind: const ValueKind.plain(
      'VXX:HLGS1=',
      decimals: 2,
      min: 100,
      max: 162,
      start: 120,
    ),
  ),
  LibraryEntry(
    id: 'color-correction-6axis',
    name: 'Color correction (6 axis)',
    description: 'Turns the stored 6 axis color correction on or off.',
    category: LibraryCategory.advanced,
    query: 'QMC',
    series: _t('rq7 req rez mz rcq rz970 rz570 DZ780 DZ870 RZ990 fr'),
    maySeries: _t('HTQ20'),
    kind: ChoiceKind([_o('off', 'Off', 'VCM:0'), _o('user', 'User', 'VCM:1')]),
  ),
  LibraryEntry(
    id: 'gradation-smoother',
    name: 'Gradation smoother',
    description: 'Reduces banding on gradients.',
    category: LibraryCategory.advanced,
    query: 'QVX:GRSI1',
    series: _t('rq7 req rez HTQ20 RDQ11 RQ25K RQ35K RQ45K RQ50K'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:GRSI1=+00000'),
      for (var i = 1; i <= 6; i++)
        _o(
          'level-$i',
          '$i',
          'VXX:GRSI1=+0000$i',
          i <= 3 ? null : _t('HTQ20 RQ45K'),
        ),
    ]),
  ),
  LibraryEntry(
    id: 'film-detection',
    name: 'Film detection',
    description: 'Switches the cadence detection for interlaced film.',
    category: LibraryCategory.advanced,
    query: 'QVX:FDTI1',
    series: _t('rq45k rq35k rq25k rq32k rq22k HTQ20 RQ13K RQ50K RZ14K frq'),
    kind: const ToggleKind(on: 'VXX:FDTI1=+00001', off: 'VXX:FDTI1=+00000'),
  ),
  LibraryEntry(
    id: 'frame-creation',
    name: 'Frame creation',
    description: 'Sets the level of the motion interpolation.',
    category: LibraryCategory.advanced,
    query: 'QVX:FRCI1',
    series: _t('rq32k rq22k rq13k DZ21K2'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:FRCI1=+00000'),
      _o('min', 'Min', 'VXX:FRCI1=+00001'),
      _o('mid', 'Mid', 'VXX:FRCI1=+00002'),
      _o('max', 'Max', 'VXX:FRCI1=+00003'),
    ]),
  ),
  LibraryEntry(
    id: 'frame-lock',
    name: 'Frame lock',
    description: 'Locks the output to the frame rate of the input.',
    category: LibraryCategory.advanced,
    query: 'QFL',
    series: _t('rcq rz970 rz570 DZ13K DZ780 DZ870 MZ10K'),
    kind: const ToggleKind(on: 'VFL:1', off: 'VFL:0'),
  ),
  LibraryEntry(
    id: 'smooth-pixel-drive',
    name: 'Smooth pixel drive',
    description: 'Turns the sharpness mode of these models on or off.',
    category: LibraryCategory.advanced,
    query: 'QVX:SPDI1',
    series: _t('RCQ10 RCQ80 RDQ11'),
    kind: const ToggleKind(on: 'VXX:SPDI1=+00001', off: 'VXX:SPDI1=+00000'),
  ),
  LibraryEntry(
    id: 'uniformity-correction',
    name: 'Uniformity correction',
    description:
        'Compares the screen with and without the flatness correction.',
    category: LibraryCategory.advanced,
    query: 'QVX:UFMI1',
    series: _not('MZ670', add: 'RZ990 frz'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:UFMI1=+00000'),
      _o(
        'pc',
        'PC',
        'VXX:UFMI1=+00001',
        _t('rq32k rq13k mz rz970 dz RCQ10 RCQ80 RZ120 RZ570 RZ990 frz'),
        _t('RQ22K'),
      ),
      _o(
        'pre',
        'Pre',
        'VXX:UFMI1=+00011',
        _t('rq45k rq35k rq25k rq22k req rez HTQ20 RDQ11 RQ50K RZ14K'),
      ),
      _o(
        'post',
        'Post',
        'VXX:UFMI1=+00021',
        _not('MZ670 rq32k rq13k mz rz970 dz RCQ10 RCQ80 RZ120 RZ570'),
      ),
      _o('user', 'User', 'VXX:UFMI1=+00101', _t('mz')),
    ]),
  ),
  LibraryEntry(
    id: 'uniformity-mode',
    name: 'Uniformity mode',
    description: 'Chooses which part the uniformity correction fixes.',
    category: LibraryCategory.advanced,
    query: 'QVX:UFMI3',
    series: _t(
      'rq45k rq35k rq25k req rez HTQ20 RDQ11 RQ22K RQ50K RS20K RZ14K RZ21K',
    ),
    kind: ChoiceKind([
      _o('chroma', 'Chroma only', 'VXX:UFMI3=+00001'),
      _o('luminance-chroma', 'Luminance and chroma', 'VXX:UFMI3=+00011'),
    ]),
  ),
  LibraryEntry(
    id: 'convergence-correction',
    name: 'Convergence correction',
    description: 'Switches a stored color convergence correction on or off.',
    category: LibraryCategory.advanced,
    query: 'QVX:CNVI1',
    series: _t('rq45k rq35k rq25k HTQ20 RQ22K RQ50K RZ14K frq'),
    kind: const ToggleKind(on: 'VXX:CNVI1=+00001', off: 'VXX:CNVI1=+00000'),
  ),
  LibraryEntry(
    id: 'digital-zoom-mode',
    name: 'Digital zoom mode',
    description: 'Chooses which panel area the digital zoom uses.',
    category: LibraryCategory.advanced,
    query: 'QZT',
    kind: ChoiceKind([
      _o('internal', 'Internal', 'OZT:0'),
      _o('full', 'Full', 'OZT:1'),
    ]),
  ),
  LibraryEntry(
    id: 'digital-zoom',
    name: 'Digital zoom',
    description: 'Enlarges or shrinks the image without moving the lens.',
    category: LibraryCategory.advanced,
    query: 'QZO',
    kind: const ValueKind.padded(
      'OZO:',
      width: 3,
      min: 50,
      max: 999,
      start: 100,
    ),
  ),

  // ---- Display and OSD ----
  LibraryEntry(
    id: 'freeze',
    name: 'Freeze',
    description: 'Holds the image while a source is switched.',
    category: LibraryCategory.displayAndOsd,
    query: 'QFZ',
    kind: const ToggleKind(on: 'OFZ:1', off: 'OFZ:0'),
  ),
  LibraryEntry(
    id: 'back-color',
    name: 'Back color',
    description: 'Sets what the screen shows between sources.',
    category: LibraryCategory.displayAndOsd,
    query: 'QBC',
    kind: ChoiceKind([
      _o('blue', 'Blue', 'OBC:0'),
      _o('black', 'Black', 'OBC:1'),
      _o('user-logo', 'User logo', 'OBC:2', _userLogoSeries, _t('rq45k REZ12')),
      _o('default-logo', 'Default logo', 'OBC:3'),
      for (var i = 1; i <= 4; i++)
        _o('user-image-$i', 'User image $i', 'OBC:1$i', _userImageSeries),
    ]),
  ),
  LibraryEntry(
    id: 'startup-logo',
    name: 'Startup logo',
    description: 'Sets the logo shown at power on.',
    category: LibraryCategory.displayAndOsd,
    query: 'QLO',
    kind: ChoiceKind([
      _o('off', 'Off', 'MLO:0'),
      _o(
        'user-logo',
        'User logo',
        'MLO:1',
        _startupUserLogoSeries,
        _t('rq45k'),
      ),
      _o('default-logo', 'Default logo', 'MLO:2'),
      for (var i = 1; i <= 4; i++)
        _o('user-image-$i', 'User image $i', 'MLO:1$i', _userImageSeries),
    ]),
  ),
  LibraryEntry(
    id: 'warning-message',
    name: 'Warning message',
    description: 'Keeps the on-screen warnings off the picture.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:WMDI0',
    kind: const ToggleKind(on: 'VXX:WMDI0=+00001', off: 'VXX:WMDI0=+00000'),
  ),
  LibraryEntry(
    id: 'aspect',
    name: 'Aspect',
    description: 'Fixes a wrong source aspect without touching the source.',
    category: LibraryCategory.displayAndOsd,
    query: 'QSE',
    kind: ChoiceKind([
      _o('default', 'Default', 'VSE:0'),
      _o('4-3', '4:3', 'VSE:1'),
      _o('16-9', '16:9', 'VSE:2'),
      _o('through', 'Through', 'VSE:5'),
      _o('hv-fit', 'H/V fit', 'VSE:6'),
      _o('h-fit', 'H fit', 'VSE:9'),
      _o('v-fit', 'V fit', 'VSE:10'),
    ]),
  ),
  LibraryEntry(
    id: 'status-key',
    name: 'Status screen',
    description: 'Shows the status screen on the image for an on-site check.',
    category: LibraryCategory.displayAndOsd,
    kind: const ActionKind('STS'),
  ),
  LibraryEntry(
    id: 'screen-marker',
    name: 'Screen marker',
    description: 'Shows a frame or crosshair for alignment and focus.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:SSMI1',
    series: _t('rq45k rq35k rq25k rq7 HTQ20 REQ15 REZ15 RZ14K'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:SSMI1=+00000'),
      _o('line', 'Line marker', 'VXX:SSMI1=+00001'),
      _o(
        'crosshair',
        'Crosshair marker',
        'VXX:SSMI1=+00002',
        _t('rq45k rq7 HTQ20 REQ15 REZ15'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'custom-masking',
    name: 'Custom masking',
    description: 'Switches a stored mask on or off.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:MSKI1',
    series: _not('MZ670', add: 'RZ990 FRQ60 frz'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:MSKI1=+00000'),
      _o('pc-1', 'PC-1', 'VXX:MSKI1=+00001'),
      _o('pc-2', 'PC-2', 'VXX:MSKI1=+00002'),
      _o('pc-3', 'PC-3', 'VXX:MSKI1=+00003'),
    ]),
  ),
  LibraryEntry(
    id: 'input-guide',
    name: 'Input guide',
    description: 'Hides the input name banner when the input is switched.',
    category: LibraryCategory.displayAndOsd,
    query: 'QDI',
    kind: ChoiceKind([
      _o('off', 'Off', 'OID:0'),
      _o('simple', 'On (simple)', 'OID:1'),
    ]),
  ),
  LibraryEntry(
    id: 'osd-position',
    name: 'OSD position',
    description:
        'Moves the menu and banners out of the picture area of a blend.',
    category: LibraryCategory.displayAndOsd,
    query: 'QDP',
    kind: ChoiceKind([
      _o('upper-left', 'Upper left', 'ODP:1'),
      _o('center-left', 'Center left', 'ODP:2'),
      _o('lower-left', 'Lower left', 'ODP:3'),
      _o('top-center', 'Top center', 'ODP:4'),
      _o('center', 'Center', 'ODP:5'),
      _o('lower-center', 'Lower center', 'ODP:6'),
      _o('upper-right', 'Upper right', 'ODP:7'),
      _o('center-right', 'Center right', 'ODP:8'),
      _o('lower-right', 'Lower right', 'ODP:9'),
    ]),
  ),
  LibraryEntry(
    id: 'osd-design',
    name: 'OSD design',
    description: 'Tells units apart on site by the color of the menu.',
    category: LibraryCategory.displayAndOsd,
    query: 'QOD',
    kind: ChoiceKind([
      _o('yellow', 'Yellow', 'MOD:0'),
      _o('blue', 'Blue', 'MOD:1'),
      _o('white', 'White', 'MOD:2'),
      _o('green', 'Green', 'MOD:3'),
      _o('peach', 'Peach', 'MOD:4'),
      _o('brown', 'Brown', 'MOD:5'),
    ]),
  ),
  LibraryEntry(
    id: 'osd-memory',
    name: 'OSD memory',
    description: 'Makes the menu return to the last item it showed.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:OMYI0',
    kind: const ToggleKind(on: 'VXX:OMYI0=+00001', off: 'VXX:OMYI0=+00000'),
  ),
  LibraryEntry(
    id: 'osd-rotation',
    name: 'OSD rotation',
    description: 'Makes the menu readable on a portrait-mounted unit.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:OSRI1',
    series: _not('DZ13K DZ780 DZ870', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:OSRI1=+00000'),
      _o('clockwise', 'Clockwise', 'VXX:OSRI1=+00001'),
      _o('counterclockwise', 'Counterclockwise', 'VXX:OSRI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'osd-size',
    name: 'OSD size',
    description: 'Makes the menu larger for an operator who stands far away.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:OSZI1',
    series: _t('MZ670 RDQ11 RQ13K RQ22K RQ32K'),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:OSZI1=+00100'),
      _o('double', 'Double', 'VXX:OSZI1=+00200'),
    ]),
  ),
  LibraryEntry(
    id: 'menu-mode',
    name: 'Menu mode',
    description: 'Hides the advanced menu pages from site staff.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:MMDI1',
    series: _not('rq13k rz970 rz570 dz RQ32K', add: 'RZ990 frq'),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:MMDI1=+00000'),
      _o('simple', 'Simple', 'VXX:MMDI1=+00001'),
      // The series added to the entry by name have no Custom.
      _o(
        'custom',
        'Custom',
        'VXX:MMDI1=+10000',
        _not('rq13k rz970 rz570 dz RQ32K'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'osd-language',
    name: 'OSD language',
    description: 'Sets the menu language of a unit on a foreign site.',
    category: LibraryCategory.displayAndOsd,
    query: 'QLG',
    kind: ChoiceKind([
      _o('english', 'English', 'OLG:ENG'),
      _o('german', 'German', 'OLG:DEU'),
      _o('french', 'French', 'OLG:FRA'),
      _o('spanish', 'Spanish', 'OLG:ESP'),
      _o('portuguese', 'Portuguese', 'OLG:POR'),
      _o('italian', 'Italian', 'OLG:ITL'),
      _o('japanese', 'Japanese', 'OLG:JPN'),
      _o('chinese', 'Chinese', 'OLG:CHI'),
      _o('russian', 'Russian', 'OLG:RUS'),
      _o('korean', 'Korean', 'OLG:KOR'),
    ]),
  ),
  LibraryEntry(
    id: 'closed-caption',
    name: 'Closed caption',
    description: 'Shows the captions of an NTSC source.',
    category: LibraryCategory.displayAndOsd,
    query: 'QCC',
    series: _t('rz970 rz570 DZ780 DZ870 frz'),
    kind: ChoiceKind([
      _o('off', 'Off', 'OCC:0'),
      _o('cc1', 'CC1', 'OCC:1'),
      _o('cc2', 'CC2', 'OCC:2'),
      _o('cc3', 'CC3', 'OCC:3'),
      _o('cc4', 'CC4', 'OCC:4'),
    ]),
  ),
  LibraryEntry(
    id: 'waveform-monitor',
    name: 'Waveform monitor',
    description: 'Checks the levels of a source on the projector.',
    category: LibraryCategory.displayAndOsd,
    query: 'QWM',
    series: _not('MZ670', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('off', 'Off', 'OWM:0'),
      _o('luminance', 'Luminance', 'OWM:5'),
      _o('red', 'Red', 'OWM:6', _not('MZ670 RQ13K', add: 'RZ990 fr')),
      _o('green', 'Green', 'OWM:7', _not('MZ670 RQ13K', add: 'RZ990 fr')),
      _o('blue', 'Blue', 'OWM:8', _not('MZ670 RQ13K', add: 'RZ990 fr')),
    ]),
  ),
  LibraryEntry(
    id: 'waveform-line',
    name: 'Waveform line',
    description: 'Picks the line of the picture the waveform monitor reads.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:WMLI0',
    series: _not('MZ670', add: 'RZ990 fr'),
    kind: const ValueKind.signedFive('VXX:WMLI0=', min: 0, max: 2399, start: 0),
  ),
  LibraryEntry(
    id: 'large-screen-correction',
    name: 'Large screen correction',
    description: 'Evens out the brightness on a very large screen.',
    category: LibraryCategory.displayAndOsd,
    query: 'QVX:LSCI0',
    series: _t('rq32k rq22k rq13k DZ13K DZ21K2'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:LSCI0=+00000'),
      _o('level-1', '1', 'VXX:LSCI0=+00001'),
      _o('level-2', '2', 'VXX:LSCI0=+00002'),
    ]),
  ),

  // ---- Shutter ----
  LibraryEntry(
    id: 'shutter-fade-in',
    name: 'Shutter fade in',
    description: 'Sets the fade of every shutter open.',
    category: LibraryCategory.shutter,
    query: 'QVX:SEFS1',
    kind: ChoiceKind(_fades(1)),
  ),
  LibraryEntry(
    id: 'shutter-fade-out',
    name: 'Shutter fade out',
    description: 'Sets the fade of every shutter close.',
    category: LibraryCategory.shutter,
    query: 'QVX:SEFS2',
    kind: ChoiceKind(_fades(2)),
  ),
  LibraryEntry(
    id: 'shutter-startup',
    name: 'Shutter at startup',
    description: 'Lets a unit power up with the shutter closed.',
    category: LibraryCategory.shutter,
    query: 'QVX:SEFI3',
    kind: ChoiceKind([
      _o('open', 'Open', 'VXX:SEFI3=+00000'),
      _o('close', 'Close', 'VXX:SEFI3=+00001'),
    ]),
  ),
  LibraryEntry(
    id: 'shutter-shutoff',
    name: 'Shutter at shut-off',
    description: 'Sets what the shutter does when the unit powers off.',
    category: LibraryCategory.shutter,
    query: 'QVX:SEFI4',
    series: _not('rq7 req rez mz rcq rz970 rz570 DZ13K'),
    kind: ChoiceKind([
      _o('open', 'Open', 'VXX:SEFI4=+00000'),
      _o('close', 'Close', 'VXX:SEFI4=+00001'),
      _o('keep', 'Keep', 'VXX:SEFI4=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'shutter-sync',
    name: 'Shutter sync',
    description: 'Lets one shutter drive the others in a blended array.',
    category: LibraryCategory.shutter,
    query: 'QVX:SSYI1',
    series: _not('rz570 dz RQ13K RZ670', add: 'RZ990'),
    kind: const ToggleKind(on: 'VXX:SSYI1=+00001', off: 'VXX:SSYI1=+00000'),
  ),

  // ---- Input and Signal ----
  LibraryEntry(
    id: 'backup-input',
    name: 'Backup input',
    description:
        'Switches between redundant sources by hand; the unit needs its '
        'backup input mode set up first.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:BACI1',
    series: _not('DZ870 MZ670', add: 'RZ990 FRZ55'),
    kind: ChoiceKind([
      _o('primary', 'Primary', 'VXX:BACI1=+00001'),
      _o('secondary', 'Secondary', 'VXX:BACI1=+00002'),
      _o('toggle', 'Toggle', 'VXX:BACI1=+00010'),
    ]),
  ),
  LibraryEntry(
    id: 'backup-auto-switch',
    name: 'Backup automatic switching',
    description:
        'Turns automatic failover between redundant sources on or off.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:BACI3',
    series: _not('DZ870 MZ670'),
    // The RZ990 command list numbers Off and On as 1 and 2. It is sent 0 and 1
    // like the others, which is not confirmed on an RZ990.
    maySeries: _t('RZ990'),
    kind: const ToggleKind(on: 'VXX:BACI3=+00001', off: 'VXX:BACI3=+00000'),
  ),
  LibraryEntry(
    id: 'no-signal-shutoff',
    name: 'No signal shut-off',
    description:
        'Sets how long a lost signal may last before the unit powers down; '
        'Disabled keeps it on.',
    category: LibraryCategory.inputAndSignal,
    query: 'QAF',
    series: _not('MZ670', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('disabled', 'Disabled', 'OAF:00'),
      for (var m = 10; m <= 90; m += 10) _o('$m-min', '$m min', 'OAF:$m'),
    ]),
  ),
  LibraryEntry(
    id: 'no-signal-lights-out',
    name: 'No signal lights-out',
    description: 'Turns the light off a set time after the signal is lost.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:SLOI1',
    series: _not('dz MZ670 RZ670', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('disabled', 'Disabled', 'VXX:SLOI1=+00000'),
      for (final s in const [10, 20, 30, 60, 120, 180, 300])
        _o('$s-s', '$s s', 'VXX:SLOI1=+${s.toString().padLeft(5, '0')}'),
    ]),
  ),
  LibraryEntry(
    id: 'no-signal-secondary-input',
    name: 'No signal secondary input',
    description: 'Sets the input the unit falls back to when the main one has no signal.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:SINS1',
    series: _t(
      'rq45k rq35k rq25k rq7 req rez mz HTQ20 RCQ10 RCQ80 RDQ11 RQ50K RZ14K '
      'RZ990 frq',
    ),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:SINS1=OFF'),
      _o(
        'hdmi-1',
        'HDMI 1',
        'VXX:SINS1=HD1',
        _t(
          'rq45k rq35k rq25k rq7 req rez mz HTQ20 RCQ10 RCQ80 RDQ11 RZ14K '
          'RZ990',
        ),
      ),
      _o(
        'hdmi-2',
        'HDMI 2',
        'VXX:SINS1=HD2',
        _t('rq45k rq25k rq7 req rez MZ20K HTQ20 RDQ11 RZ14K'),
      ),
      _o('sdi', 'SDI', 'VXX:SINS1=SDI', _t('rq45k mz HTQ20 RCQ10 RCQ80 RZ34K')),
      _o(
        'sdi-1',
        'SDI 1',
        'VXX:SINS1=SD1',
        _t('rq45k mz HTQ20 RCQ10 RCQ80 RZ34K RZ990'),
      ),
      _o('pc-1', 'PC 1', 'VXX:SINS1=PC1', _t('MZ10K')),
      _o('computer-1', 'Computer 1', 'VXX:SINS1=RG1', _t('MZ10K RZ990')),
      _o(
        'dvi-d',
        'DVI-D',
        'VXX:SINS1=DVI',
        _t('MZ10K RCQ10 RCQ80 RZ34K RZ990'),
      ),
      _o(
        'digital-link',
        'Digital Link',
        'VXX:SINS1=DL1',
        _t('rq35k mz RCQ10 RCQ80 RDQ11 RQ50K RZ990'),
      ),
      _o(
        'displayport',
        'DisplayPort',
        'VXX:SINS1=DP1',
        _t('rq25k req rez RZ14K'),
        _t('rq45k rq7'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'startup-input',
    name: 'Startup input',
    description: 'Sets which input a unit comes up on.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:SISS1',
    kind: ChoiceKind([
      _o(
        'computer-1',
        'Computer 1',
        'VXX:SISS1=RG1',
        _t(
          'rz970 rz570 dz MZ10K RS11K RS20K RS30K RZ120 RZ12K RZ16K RZ21K '
          'RZ31K RZ990 fr',
        ),
      ),
      _o(
        'computer-2',
        'Computer 2',
        'VXX:SISS1=RG2',
        _t(
          'rz970 rz570 dz RS11K RS20K RS30K RZ120 RZ12K RZ16K RZ21K RZ31K '
          'RZ990 frz',
        ),
      ),
      _o('video', 'Video', 'VXX:SISS1=VID', _t('DZ13K DZ870')),
      _o(
        'dvi-d',
        'DVI-D',
        'VXX:SISS1=DVI',
        _t(
          'rz970 dz MZ10K RCQ10 RCQ80 RS11K RS20K RS30K RZ120 RZ12K RZ16K '
          'RZ21K RZ31K RZ34K RZ570 RZ990 frz',
        ),
      ),
      _o(
        'hdmi-1',
        'HDMI 1',
        'VXX:SISS1=HD1',
        _not('RQ13K RQ22K RQ32K RQ50K', add: 'RZ990 fr'),
      ),
      _o(
        'hdmi-2',
        'HDMI 2',
        'VXX:SISS1=HD2',
        _t('rq45k rq25k rq7 req rez rz570 HTQ20 MZ20K RDQ11 RZ14K fr'),
      ),
      _o(
        'sdi',
        'SDI',
        'VXX:SISS1=SDI',
        _not('rq25k rq7 req rez MZ670 RDQ11 RQ35K RQ50K RZ14K'),
      ),
      _o(
        'sdi-1',
        'SDI 1',
        'VXX:SISS1=SD1',
        _not(
          'rq45k rq25k rq7 req rez rz570 HTQ20 RDQ11 RQ35K RQ50K RZ14K',
          add: 'RZ990 frz',
        ),
        _t('rq45k HTQ20 RZ570'),
      ),
      _o(
        'sdi-2',
        'SDI 2',
        'VXX:SISS1=SD2',
        _t('rq32k rq22k rq13k DZ13K DZ21K2'),
      ),
      _o(
        'last-used',
        'Last used',
        'VXX:SISS1=LSU',
        _not('rq7 req rez', add: 'RZ990 fr'),
        _t('rq7 req rez'),
      ),
      _o(
        'digital-link',
        'Digital Link',
        'VXX:SISS1=DL1',
        _not('rq45k rq25k rq7 req rez DZ13K HTQ20 RZ14K', add: 'RZ990 fr'),
      ),
      _o(
        'displayport',
        'DisplayPort',
        'VXX:SISS1=DP1',
        _t('rq25k req rez RZ14K'),
        _t('rq7'),
      ),
      _o('application', 'Application', 'VXX:SISS1=PA1', _t('MZ670')),
      _o('mirroring', 'Mirroring', 'VXX:SISS1=MC1', _t('MZ670')),
      _o('memory-viewer', 'Memory viewer', 'VXX:SISS1=MV1', _t('MZ670')),
    ]),
  ),
  LibraryEntry(
    id: 'hdmi-signal-level',
    name: 'HDMI signal level',
    description: 'Fixes washed-out or crushed blacks from a source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:HSLI0',
    series: _t(
      'rq35k rz970 dz MZ10K RCQ10 RCQ80 RS11K RS20K RS30K RZ120 RZ12K RZ16K '
      'RZ21K RZ31K RZ990',
    ),
    kind: ChoiceKind([
      _o('range-0-1023', '0-1023', 'VXX:HSLI0=+00000'),
      _o('range-64-940', '64-940', 'VXX:HSLI0=+00001'),
      _o('auto', 'Auto', 'VXX:HSLI0=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'dvi-signal-level',
    name: 'DVI-D signal level',
    description: 'Fixes washed-out or crushed blacks from a DVI-D source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:DVII0',
    series: _t(
      'rz970 dz MZ10K RCQ10 RCQ80 RS11K RS20K RS30K RZ120 RZ12K RZ16K RZ21K '
      'RZ31K RZ34K RZ570 RZ990',
    ),
    kind: ChoiceKind([
      _o('range-0-255', '0-255 (PC)', 'VXX:DVII0=+00000'),
      _o('range-16-235', '16-235', 'VXX:DVII0=+00001'),
      _o('auto', 'Auto', 'VXX:DVII0=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'displayport-signal-level',
    name: 'DisplayPort signal level',
    description:
        'Fixes washed-out or crushed blacks from a DisplayPort source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:DPLI1',
    series: _t('rq25k req rez RZ14K'),
    maySeries: _t('rq45k'),
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VXX:DPLI1=+00000'),
      _o('enhanced', 'Enhanced (0-1023)', 'VXX:DPLI1=+00001'),
      _o('normal', 'Normal (64-940)', 'VXX:DPLI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'digital-link-signal-level',
    name: 'Digital Link signal level',
    description: 'Fixes washed-out or crushed blacks from a Digital Link box.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:DKLI1',
    series: _not('rq45k rq25k req rez DZ13K HTQ20 RZ14K', add: 'RZ990 fr'),
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VXX:DKLI1=+00000'),
      _o('enhanced', 'Enhanced (0-1023)', 'VXX:DKLI1=+00001'),
      _o('normal', 'Normal (64-940)', 'VXX:DKLI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'sdi-signal-level',
    name: 'SDI signal level',
    description: 'Fixes washed-out or crushed blacks from an SDI source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:SSLI1',
    series: _not(
      'rq45k rq25k rq7 req rez rz570 HTQ20 RDQ11 RQ35K RQ50K RZ14K',
      add: 'RZ990',
    ),
    maySeries: _t('rq45k HTQ20'),
    kind: ChoiceKind([
      _o('range-64-940', '64-940', 'VXX:SSLI1=+00000'),
      _o('range-4-1019', '4-1019', 'VXX:SSLI1=+00001'),
    ]),
  ),
  LibraryEntry(
    id: 'hdmi-equalizer',
    name: 'HDMI equalizer',
    description: 'Cures sparkle on a long HDMI run.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:HEQI1',
    series: _t('rq45k rq25k rq7 req rez rz570 HTQ20 MZ20K RDQ11 RZ14K'),
    kind: ChoiceKind([
      for (var i = 0; i <= 7; i++) _o('level-$i', '$i', 'VXX:HEQI1=+0000$i'),
    ]),
  ),
  LibraryEntry(
    id: 'hdmi-auto-color-space',
    name: 'HDMI auto color space',
    description: 'Lets the unit follow the color space flag of the source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:HACI1',
    series: _t('rq45k rq25k rq7 req rez HTQ20 RDQ11 RZ14K'),
    maySeries: _t('rq35k'),
    kind: const ToggleKind(on: 'VXX:HACI1=+00001', off: 'VXX:HACI1=+00000'),
  ),
  LibraryEntry(
    id: 'hdmi-auto-gamma',
    name: 'HDMI auto gamma',
    description: 'Lets the unit follow the gamma (HDR) flag of the source.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:HAGI1',
    series: _t('rq45k rq25k rq7 req rez HTQ20 RDQ11 RZ14K'),
    maySeries: _t('rq35k'),
    kind: const ToggleKind(on: 'VXX:HAGI1=+00001', off: 'VXX:HAGI1=+00000'),
  ),
  LibraryEntry(
    id: 'rgb-input-setting',
    name: 'RGB 1 input setting',
    description: 'Sets the type of the older analog input.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:RYCI1',
    series: _t('rz970 dz RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K RZ570 frz'),
    kind: ChoiceKind([
      _o('rgb', 'Default (RGB)', 'VXX:RYCI1=+00000'),
      _o('y-c', 'Y/C', 'VXX:RYCI1=+00001'),
      _o(
        'video',
        'Video',
        'VXX:RYCI1=+00002',
        _t('rz970 DZ21K2 DZ780 RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'tv-system',
    name: 'TV system',
    description: 'Forces the video standard of an analog input.',
    category: LibraryCategory.inputAndSignal,
    query: 'QSG',
    series: _t('rz970 rz570 dz RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K fr'),
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VSG:AT1'),
      _o('ntsc', 'NTSC', 'VSG:NTS'),
      _o('ntsc-4-43', 'NTSC 4.43', 'VSG:N44'),
      _o('pal', 'PAL', 'VSG:PAL'),
      _o('pal-n', 'PAL-N', 'VSG:PAN'),
      _o('pal-m', 'PAL-M', 'VSG:PAM'),
      _o('secam', 'SECAM', 'VSG:SEC'),
      _o('pal-60', 'PAL 60', 'VSG:P60'),
    ]),
  ),
  LibraryEntry(
    id: 'color-format',
    name: 'Color format',
    description: 'Corrects a source that is decoded as the wrong color format.',
    category: LibraryCategory.inputAndSignal,
    query: 'QRF',
    kind: ChoiceKind([
      _o('rgb', 'RGB', 'ORF:0'),
      _o('ypbpr', 'YPbPr', 'ORF:1'),
      _o('auto', 'Auto', 'ORF:2'),
    ]),
  ),
  LibraryEntry(
    id: 'auto-signal',
    name: 'Auto signal',
    description: 'Turns the automatic signal search on or off.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:AASI0',
    series: _not('rq45k rq25k rq7 req rez HTQ20 MZ20K RZ14K', add: 'RZ990 fr'),
    kind: const ToggleKind(on: 'VXX:AASI0=+00001', off: 'VXX:AASI0=+00000'),
  ),
  LibraryEntry(
    id: 'auto-setup',
    name: 'Auto setup',
    description: 'Fits a computer signal (position, clock).',
    category: LibraryCategory.inputAndSignal,
    series: _not('rq45k rq25k rq7 req rez HTQ20 MZ20K RZ14K', add: 'RZ990 fr'),
    kind: const ActionKind('OAS'),
  ),
  LibraryEntry(
    id: 'auto-setup-position',
    name: 'Auto setup: position adjust',
    description: 'Sets whether auto setup moves the image.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:APAI0',
    series: _not('rq45k rq25k rq7 req rez HTQ20 MZ20K RZ14K', add: 'RZ990 fr'),
    kind: const ToggleKind(on: 'VXX:APAI0=+00001', off: 'VXX:APAI0=+00000'),
  ),
  LibraryEntry(
    id: 'auto-setup-signal-level',
    name: 'Auto setup: signal level adjust',
    description: 'Sets whether auto setup trims the signal level.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:ASLI0',
    series: _not(
      'rq45k rq25k rq7 req rez HTQ20 MZ20K MZ670 RZ14K',
      add: 'RZ990 fr',
    ),
    kind: const ToggleKind(on: 'VXX:ASLI0=+00001', off: 'VXX:ASLI0=+00000'),
  ),
  LibraryEntry(
    id: 'sub-memory-changeover',
    name: 'Sub memory changeover',
    description:
        'Switches to a sub memory of the input; the memory has to exist.',
    category: LibraryCategory.inputAndSignal,
    kind: const ValueKind.padded('OCS:', width: 2, min: 1, max: 96, start: 1),
  ),
  LibraryEntry(
    id: 'digital-link-mode',
    name: 'Digital Link mode',
    description:
        'Matches the link type of the box; a wrong mode drops the picture.',
    category: LibraryCategory.inputAndSignal,
    query: 'QVX:DKMI1',
    series: _not('rq45k rq25k rq7 req rez DZ13K HTQ20 RZ14K', add: 'RZ990 fr'),
    maySeries: _t('rq7'),
    dangerous: true,
    risk: 'A wrong mode drops the picture from the Digital Link input.',
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VXX:DKMI1=+00001'),
      _o('digital-link', 'Digital Link', 'VXX:DKMI1=+00002'),
      _o('ethernet', 'Ethernet', 'VXX:DKMI1=+00003'),
      _o(
        'long-reach',
        'Long reach',
        'VXX:DKMI1=+00004',
        _not(
          'rq45k rq25k rq7 req rez DZ13K HTQ20 RZ14K DZ870 RZ670',
          add: 'RZ990 fr',
        ),
        _t('rq7 RZ670'),
      ),
    ]),
  ),

  // ---- Lens ----
  LibraryEntry(
    id: 'lens-memory-load',
    name: 'Lens memory load',
    description: 'Recalls a stored lens position, for example one per scene.',
    category: LibraryCategory.lens,
    series: _not('rcq rz970 rz570 DZ780 DZ870'),
    kind: ChoiceKind(_memories('VXX:LNMI1'), sendLabel: 'Load'),
  ),
  LibraryEntry(
    id: 'lens-memory-save',
    name: 'Lens memory save',
    description: 'Stores the current lens position, overwriting the old one.',
    category: LibraryCategory.lens,
    series: _not('rcq rz970 rz570 DZ780 DZ870'),
    dangerous: true,
    risk: 'Overwrites the lens position stored in {option}.',
    kind: ChoiceKind(_memories('VXX:LNMI2'), sendLabel: 'Save'),
  ),
  LibraryEntry(
    id: 'active-focus-optimizer',
    name: 'Active focus optimizer',
    description: 'Keeps the focus steady as the unit warms up.',
    category: LibraryCategory.lens,
    query: 'QVX:AFOI1',
    series: _t('rq45k rq35k rq25k rq32k rq22k mz HTQ20 RQ13K RQ50K RZ14K'),
    kind: const ToggleKind(on: 'VXX:AFOI1=+00001', off: 'VXX:AFOI1=+00000'),
  ),
  LibraryEntry(
    id: 'lens-end-focus',
    name: 'Lens end focus',
    description: 'Drives the focus to an end for a quick check.',
    category: LibraryCategory.lens,
    series: _t('rq7 req rez mz RCQ10 RCQ80 RDQ11'),
    kind: ChoiceKind([
      _o('far-end', 'Far end', 'VXX:LFEI1=+00001'),
      _o('near-end', 'Near end', 'VXX:LFEI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'periphery-focus',
    name: 'Periphery focus',
    description: 'Focuses the edges on a curved or angled screen.',
    category: LibraryCategory.lens,
    series: _t('rq7 req rez mz'),
    kind: const StepKind(
      minus: LibraryStep('Near', 'LPN'),
      plus: LibraryStep('Far', 'LPF'),
    ),
  ),
  LibraryEntry(
    id: 'lens-type',
    name: 'Lens type',
    description: 'Which ET-D75LE lens is mounted.',
    hint: 'For ET-D75LE lenses. ET-D3LE lenses are detected automatically.',
    category: LibraryCategory.lens,
    query: 'QVX:LNEI1',
    series: _t('rq45k rq35k rq25k RQ50K RZ14K rq32k rq22k HTQ20'),
    kind: ChoiceKind([
      _o('et-d75le6', 'ET-D75LE6', 'VXX:LNEI1=+00001', _manyLensSeries),
      _o('et-d75le8', 'ET-D75LE8', 'VXX:LNEI1=+00006', _manyLensSeries),
      _o('et-d75le10', 'ET-D75LE10', 'VXX:LNEI1=+00002', _manyLensSeries),
      _o('et-d75le20', 'ET-D75LE20', 'VXX:LNEI1=+00003', _manyLensSeries),
      _o('et-d75le30', 'ET-D75LE30', 'VXX:LNEI1=+00004', _manyLensSeries),
      _o('et-d75le40', 'ET-D75LE40', 'VXX:LNEI1=+00005', _manyLensSeries),
      _o('et-d75le50', 'ET-D75LE50', 'VXX:LNEI1=+00009', _manyLensSeries),
      _o(
        'et-d75le90',
        'ET-D75LE90',
        'VXX:LNEI1=+00008',
        _less(_manyLensSeries, 'rq25k RZ14K'),
      ),
      _o('et-d75le95', 'ET-D75LE95', 'VXX:LNEI1=+00007'),
    ]),
  ),
  LibraryEntry(
    id: 'lens-throw-type',
    name: 'Lens throw type',
    description: 'Normal or ultra short throw lens.',
    category: LibraryCategory.lens,
    query: 'QVX:LNSI6',
    series: _t('rcq RZ770 RZ970 DZ21K2 DZ780 rq13k RZ990'),
    maySeries: _t('rq7'),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:LNSI6=+00000'),
      _o(
        'ultra-short-throw',
        'Ultra short throw',
        'VXX:LNSI6=+00001',
        _t('RCQ10 RCQ80 RZ120 RZ770 RZ970 DZ21K2 DZ780 rq13k RZ990'),
        _t('rq7'),
      ),
      _o(
        'ultra-short-throw-zoom',
        'Ultra short throw zoom',
        'VXX:LNSI6=+00002',
        _t('rcq RZ770 RZ970 RZ990'),
        _t('rq7'),
      ),
    ]),
  ),

  // ---- Light output and sync ----
  LibraryEntry(
    id: 'contrast-sync',
    name: 'Contrast sync',
    description: 'Syncs the contrast of a multi projector array.',
    category: LibraryCategory.lightOutputAndSync,
    query: 'QVX:CSYI1',
    series: _not('rz570 dz RZ670', add: 'RZ990'),
    kind: const ToggleKind(on: 'VXX:CSYI1=+00001', off: 'VXX:CSYI1=+00000'),
  ),
  LibraryEntry(
    id: 'mps-mode',
    name: 'Multi projector sync mode',
    description: 'Sets the role of a unit in a synced array; a wrong tap breaks the sync.',
    category: LibraryCategory.lightOutputAndSync,
    query: 'QVX:MPSI1',
    series: _not('rz570 dz RQ13K RZ670', add: 'RZ990'),
    dangerous: true,
    risk: 'A wrong role breaks the sync of the projector array.',
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:MPSI1=+00000'),
      _o('master', 'Master', 'VXX:MPSI1=+00001'),
      _o('slave', 'Slave', 'VXX:MPSI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'lamp-select',
    name: 'Lamp select',
    description: 'Runs the unit on fewer lamps, which changes the brightness.',
    category: LibraryCategory.lightOutputAndSync,
    query: 'QSL',
    series: _t('dz'),
    dangerous: true,
    risk: 'Fewer lamps make the picture darker.',
    kind: ChoiceKind([
      _o('dual', 'Dual', 'LPM:0', _lampSetsA),
      _o('single', 'Single', 'LPM:1', _lampSetsA),
      _o('lamp-1', 'Lamp 1', 'LPM:2', _lampSetsA),
      _o('lamp-2', 'Lamp 2', 'LPM:3', _lampSetsA),
      _o('quad', 'Quad', 'LPM:0', _t('DZ21K2')),
      _o('lamps-1-4', 'Lamp 1/4', 'LPM:1', _t('DZ21K2')),
      _o('lamps-2-3', 'Lamp 2/3', 'LPM:2', _t('DZ21K2')),
      _o('dual-lamps', 'Dual', 'LPM:3', _t('DZ21K2')),
      _o('lamps-1-2-3', 'Lamp 1/2/3', 'LPM:4', _t('DZ21K2')),
      _o('lamps-1-2-4', 'Lamp 1/2/4', 'LPM:5', _t('DZ21K2')),
      _o('lamps-1-3-4', 'Lamp 1/3/4', 'LPM:6', _t('DZ21K2')),
      _o('lamps-2-3-4', 'Lamp 2/3/4', 'LPM:7', _t('DZ21K2')),
      _o('triple', 'Triple', 'LPM:8', _t('DZ21K2')),
      _o('only-lamp-1', 'Lamp 1', 'LPM:9', _t('DZ21K2')),
      _o('only-lamp-2', 'Lamp 2', 'LPM:10', _t('DZ21K2')),
      _o('only-lamp-3', 'Lamp 3', 'LPM:11', _t('DZ21K2')),
      _o('only-lamp-4', 'Lamp 4', 'LPM:12', _t('DZ21K2')),
      _o('single-lamp', 'Single', 'LPM:13', _t('DZ21K2')),
    ]),
  ),

  // ---- Installation and system ----
  LibraryEntry(
    id: 'projection-method',
    name: 'Projection method',
    description: 'Flips the picture for the way the unit is installed.',
    category: LibraryCategory.installationAndSystem,
    query: 'QSP',
    dangerous: true,
    risk: 'The picture flips on {targets} until it is set back.',
    kind: ChoiceKind([
      _o('front-desk', 'Front, desk', 'OIL:0'),
      _o('rear-desk', 'Rear, desk', 'OIL:1'),
      _o('front-ceiling', 'Front, ceiling', 'OIL:2'),
      _o('rear-ceiling', 'Rear, ceiling', 'OIL:3'),
      _o(
        'front-auto',
        'Front, auto',
        'OIL:4',
        _not('rq13k dz RZ670', add: 'RZ990 fr'),
      ),
      _o(
        'rear-auto',
        'Rear, auto',
        'OIL:5',
        _not('rq13k dz RZ670', add: 'RZ990 fr'),
      ),
    ]),
  ),
  LibraryEntry(
    id: 'screen-setting',
    name: 'Screen setting',
    description: 'Sets the screen format of the installation, which changes the image area.',
    category: LibraryCategory.installationAndSystem,
    query: 'QSF',
    dangerous: true,
    risk: 'The image area changes on {targets}.',
    kind: ChoiceKind([
      _o('16-10', '16:10', 'VSF:0'),
      _o('16-9', '16:9', 'VSF:1'),
      _o('4-3', '4:3', 'VSF:2'),
      _o('17-9', '17:9', 'VSF:3', _t('RQ50K frq')),
      _o('21-9', '21:9', 'VSF:4', _t('rq7 REQ15 REZ15'), _t('HTQ20')),
    ]),
  ),
  LibraryEntry(
    id: 'image-rotation',
    name: 'Image rotation',
    description: 'Turns the picture for a portrait-mounted unit.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:IROI1',
    series: _t(
      'mz rz970 DZ21K2 RS11K RS20K RS30K RZ120 RZ12K RZ16K RZ21K RZ31K RZ990 '
      'frz',
    ),
    maySeries: _t('RZ570'),
    dangerous: true,
    risk: 'The picture turns on {targets} until it is set back.',
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:IROI1=+00000'),
      _o('clockwise', 'Clockwise', 'VXX:IROI1=+00001'),
      _o('counterclockwise', 'Counterclockwise', 'VXX:IROI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'schedule',
    name: 'Schedule',
    description: "Switches the unit's own timer off for an event.",
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:SCHI0',
    kind: const ToggleKind(on: 'VXX:SCHI0=+00001', off: 'VXX:SCHI0=+00000'),
  ),
  LibraryEntry(
    id: 'quick-startup',
    name: 'Quick startup',
    description: 'Makes power on faster after standby, at the cost of more standby power.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:QSUI1',
    series: _t('rq7 req rez mz rcq rz570 RZ770 RZ970 RZ990 fr'),
    kind: const ToggleKind(on: 'VXX:QSUI1=+00001', off: 'VXX:QSUI1=+00000'),
  ),
  LibraryEntry(
    id: 'quick-startup-period',
    name: 'Quick startup period',
    description: 'Sets how long the quick start state is kept.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:QSUI2',
    series: _t('rq7 req rez mz rcq rz570 RZ770 RZ970 RZ990 fr'),
    kind: ChoiceKind([
      _o('30-min', '30 min', 'VXX:QSUI2=+00030'),
      _o('60-min', '60 min', 'VXX:QSUI2=+00060'),
      _o('90-min', '90 min', 'VXX:QSUI2=+00090'),
    ]),
  ),
  LibraryEntry(
    id: 'indicator-mode',
    name: 'Indicator mode',
    description:
        'Turns the indicator lights off or lets them time out in dark venues.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:ISMI1',
    series: _t('rq7 req rez RQ35K RS11K RS20K RZ120 RZ12K RZ21K'),
    maySeries: _t('HTQ20'),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:ISMI1=+00000'),
      _o('normal', 'Normal', 'VXX:ISMI1=+00001'),
      _o('timeout', 'Timeout', 'VXX:ISMI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: 'eco-ambient-light',
    name: 'Ambient light detection',
    description: 'Lets the brightness follow the light in the room.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:ECOI1',
    series: _t('rz570 FRZ60 FRZ55'),
    kind: const ToggleKind(on: 'VXX:ECOI1=+00001', off: 'VXX:ECOI1=+00000'),
  ),
  LibraryEntry(
    id: 'eco-auto-power-save',
    name: 'Auto power save',
    description:
        'Turn it off so the unit never dims or sleeps by itself during a show.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:ECOI0',
    series: _t('RZ570 FRZ60 FRZ55'),
    kind: const ToggleKind(on: 'VXX:ECOI0=+00001', off: 'VXX:ECOI0=+00000'),
  ),
  LibraryEntry(
    id: 'eco-signal-detection',
    name: 'Signal detection (eco)',
    description: 'Sets the eco behavior when the signal is lost.',
    category: LibraryCategory.installationAndSystem,
    query: 'QVX:ECOI2',
    series: _t('MZ670'),
    kind: const ToggleKind(on: 'VXX:ECOI2=+00001', off: 'VXX:ECOI2=+00000'),
  ),

  // ---- Audio ----
  LibraryEntry(
    id: 'audio-mute',
    name: 'Audio mute',
    description: 'Mutes the built-in speaker.',
    category: LibraryCategory.audio,
    query: 'QMT',
    series: _speakerSeries,
    kind: const ToggleKind(on: 'AMT:1', off: 'AMT:0'),
  ),
  LibraryEntry(
    id: 'volume-step',
    name: 'Volume up / down',
    description: 'Turns the built-in speaker up or down by one step.',
    category: LibraryCategory.audio,
    series: _speakerSeries,
    kind: const StepKind(
      minus: LibraryStep('Down', 'AUD'),
      plus: LibraryStep('Up', 'AUU'),
    ),
  ),
  LibraryEntry(
    id: 'volume',
    name: 'Volume',
    description: 'Sets the loudness of the built-in speaker.',
    category: LibraryCategory.audio,
    query: 'QAV',
    series: _speakerSeries,
    kind: const ValueKind.padded('AVL:', width: 3, min: 0, max: 63, start: 0),
  ),
  LibraryEntry(
    id: 'balance',
    name: 'Audio balance',
    description: 'Shifts the sound between the left and the right side.',
    category: LibraryCategory.audio,
    query: 'QBL',
    series: _speakerSeries,
    kind: const ValueKind.padded('ABL:', width: 3, min: -16, max: 16, start: 0),
  ),
  LibraryEntry(
    id: 'audio-in-shutter',
    name: 'Audio output with shutter closed',
    description: 'Keeps the sound while the picture is blanked.',
    category: LibraryCategory.audio,
    query: 'QVX:ASHI1',
    series: _speakerSeries,
    kind: const ToggleKind(on: 'VXX:ASHI1=+00001', off: 'VXX:ASHI1=+00000'),
  ),
  LibraryEntry(
    id: 'audio-in-standby',
    name: 'Audio output in standby',
    description: 'Keeps the sound in standby.',
    category: LibraryCategory.audio,
    query: 'QVX:ASBI0',
    series: _speakerSeries,
    kind: const ToggleKind(on: 'VXX:ASBI0=+00001', off: 'VXX:ASBI0=+00000'),
  ),
  LibraryEntry(
    id: 'audio-input-hdmi1',
    name: 'HDMI 1 audio source',
    description: 'Picks the audio jack for the HDMI 1 picture.',
    category: LibraryCategory.audio,
    query: 'QVX:AINI3',
    series: _speakerSeries,
    kind: ChoiceKind([
      _o('audio-in-1', 'Audio in 1', 'VXX:AINI3=+00000'),
      _o('audio-in-2', 'Audio in 2', 'VXX:AINI3=+00001'),
      _o('audio-in-3', 'Audio in 3', 'VXX:AINI3=+00002'),
      _o('hdmi-audio', 'HDMI audio', 'VXX:AINI3=+00003'),
    ]),
  ),

  // ---- 3D ----
  LibraryEntry(
    id: '3d-input-format',
    name: '3D input format',
    description: 'Sets the 3D packing of the source.',
    category: LibraryCategory.threeD,
    query: 'QVX:DIFI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: ChoiceKind([
      _o('auto', 'Auto', 'VXX:DIFI1=+00000'),
      _o('native', 'Native', 'VXX:DIFI1=+00001'),
      _o(
        'simultaneous',
        'Simultaneous',
        'VXX:DIFI1=+00002',
        _t('DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K'),
      ),
      _o('side-by-side', 'Side by side', 'VXX:DIFI1=+00003'),
      _o('top-and-bottom', 'Top and bottom', 'VXX:DIFI1=+00004'),
      _o(
        'line-by-line',
        'Line by line',
        'VXX:DIFI1=+00005',
        _t('DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ16K RZ21K RZ31K'),
      ),
      _o('frame-sequential', 'Frame sequential', 'VXX:DIFI1=+00006'),
    ]),
  ),
  LibraryEntry(
    id: '3d-lr-swap',
    name: '3D left / right swap',
    description: 'Fixes reversed eyes.',
    category: LibraryCategory.threeD,
    query: 'QVX:DSWI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:DSWI1=+00000'),
      _o('swapped', 'Swapped', 'VXX:DSWI1=+00001'),
    ]),
  ),
  LibraryEntry(
    id: '3d-system',
    name: '3D system',
    description: 'Sets single or dual projector 3D.',
    category: LibraryCategory.threeD,
    query: 'QVX:DSYI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: ChoiceKind([
      _o('single', 'Single', 'VXX:DSYI1=+00000'),
      _o('dual-left', 'Dual (left)', 'VXX:DSYI1=+00001'),
      _o('dual-right', 'Dual (right)', 'VXX:DSYI1=+00002'),
    ]),
  ),
  LibraryEntry(
    id: '3d-sync-mode',
    name: '3D sync mode',
    description: 'Sets the sync mode of the glasses emitter.',
    category: LibraryCategory.threeD,
    query: 'QVX:DSNI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: ChoiceKind([
      _o('off', 'Off', 'VXX:DSNI1=+00000'),
      for (var i = 1; i <= 11; i++)
        _o('mode-$i', '$i', 'VXX:DSNI1=+${i.toString().padLeft(5, '0')}'),
    ]),
  ),
  LibraryEntry(
    id: '3d-test-mode',
    name: '3D test mode',
    description: 'Checks each eye on site.',
    category: LibraryCategory.threeD,
    query: 'QVX:DTSI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: ChoiceKind([
      _o('normal', 'Normal', 'VXX:DTSI1=+00000'),
      _o('side-by-side', 'Side by side', 'VXX:DTSI1=+00001'),
      _o('left-left', 'Left/left', 'VXX:DTSI1=+00002'),
      _o('right-right', 'Right/right', 'VXX:DTSI1=+00003'),
      _o('left-black', 'Left/black', 'VXX:DTSI1=+00004'),
      _o('black-right', 'Black/right', 'VXX:DTSI1=+00005'),
    ]),
  ),
  LibraryEntry(
    id: '3d-safety-message',
    name: '3D safety message',
    description: 'Hides the 3D warning screen.',
    category: LibraryCategory.threeD,
    query: 'QVX:DMGI1',
    series: _t(
      'DZ13K DZ21K2 DZ870 RS11K RS20K RS30K RZ12K RZ14K RZ16K RZ21K RZ24K RZ31K RZ34K RZ44K',
    ),
    kind: const ToggleKind(on: 'VXX:DMGI1=+00001', off: 'VXX:DMGI1=+00000'),
  ),

  // ---- P in P ----
  LibraryEntry(
    id: 'pip-mode',
    name: 'P in P mode',
    description: 'Switches the picture in picture window layout on or off.',
    category: LibraryCategory.pictureInPicture,
    query: 'QPP',
    series: _pipSeries,
    kind: ChoiceKind([
      _o('off', 'Off', 'OPP:0'),
      _o('user-1', 'User 1', 'OPP:1'),
      _o('user-2', 'User 2', 'OPP:2'),
      _o('user-3', 'User 3', 'OPP:3'),
    ]),
  ),
  LibraryEntry(
    id: 'pip-type',
    name: 'P in P type',
    description: 'Chooses which window is on top.',
    category: LibraryCategory.pictureInPicture,
    query: 'QPT',
    series: _pipSeries,
    kind: ChoiceKind([
      _o('main-on-sub', 'Main on sub', 'PTP:0'),
      _o('sub-on-main', 'Sub on main', 'PTP:1'),
    ]),
  ),
  LibraryEntry(
    id: 'pip-main-source',
    name: 'P in P main window input',
    description: 'Chooses the source of the main window.',
    category: LibraryCategory.pictureInPicture,
    query: 'QIM',
    series: _pipSeries,
    kind: ChoiceKind([
      _o('computer-1', 'Computer 1', 'MSI:RG1'),
      _o('computer-2', 'Computer 2', 'MSI:RG2'),
      _o('video', 'Video', 'MSI:VID', _t('DZ13K DZ870 RZ570')),
      _o(
        'dvi-d',
        'DVI-D',
        'MSI:DVI',
        _less(_pipSeries, 'RS11K RZ12K'),
        _t('RZ12K'),
      ),
      _o(
        'sdi-1',
        'SDI 1',
        'MSI:SD1',
        _less(_pipSeries, 'DZ780 DZ870 RZ570 RZ670'),
        _t('RZ670'),
      ),
      _o(
        'sdi-2',
        'SDI 2',
        'MSI:SD2',
        _less(_pipSeries, 'rz970 DZ780 DZ870 RZ570'),
      ),
      _o('hdmi-1', 'HDMI 1', 'MSI:HD1'),
      _o('hdmi-2', 'HDMI 2', 'MSI:HD2', _t('RZ570')),
      _o('digital-link', 'Digital Link', 'MSI:DL1', _t('RZ570')),
    ]),
  ),
  LibraryEntry(
    id: 'pip-sub-source',
    name: 'P in P sub window input',
    description: 'Chooses the source of the sub window.',
    category: LibraryCategory.pictureInPicture,
    query: 'QIS',
    series: _pipSeries,
    kind: ChoiceKind([
      _o('computer-1', 'Computer 1', 'SIS:RG1'),
      _o('computer-2', 'Computer 2', 'SIS:RG2'),
      _o('pc-1', 'PC 1', 'SIS:PC1'),
      _o('pc-2', 'PC 2', 'SIS:PC2'),
      _o('video', 'Video', 'SIS:VID', _t('DZ13K DZ870 RZ570')),
      _o('y-c', 'Y/C', 'SIS:SVD'),
      _o('dvi-d', 'DVI-D', 'SIS:DVI'),
      _o('sdi', 'SDI', 'SIS:SDI', _less(_pipSeries, 'RZ570')),
      _o(
        'sdi-1',
        'SDI 1',
        'SIS:SD1',
        _less(_pipSeries, 'DZ780 DZ870 RZ570 RZ670'),
        _t('RZ670'),
      ),
      _o(
        'sdi-2',
        'SDI 2',
        'SIS:SD2',
        _less(_pipSeries, 'rz970 DZ780 DZ870 RZ570'),
      ),
      _o('hdmi-1', 'HDMI 1', 'SIS:HD1'),
      _o('hdmi-2', 'HDMI 2', 'SIS:HD2', _t('RZ570')),
      _o('digital-link', 'Digital Link', 'SIS:DL1', _t('RZ570')),
    ]),
  ),
];
