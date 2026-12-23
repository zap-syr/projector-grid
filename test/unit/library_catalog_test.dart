import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_confirm.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';

/// The five series that have a table of their own below, `_fiveEntries`.
const _five = {'RZ990', 'FRQ60', 'FRQ50', 'FRZ60', 'FRZ55'};

/// The entries all five have.
const _fiveHave =
    'picture-mode contrast brightness color tint sharpness gamma '
    'dynamic-contrast daylight-view noise-reduction digital-cinema-reality '
    'frame-response color-correction-6axis digital-zoom-mode digital-zoom '
    'freeze back-color startup-logo warning-message aspect status-key '
    'input-guide osd-position osd-design osd-memory osd-rotation osd-language '
    'waveform-monitor waveform-line shutter-fade-in shutter-fade-out '
    'shutter-startup no-signal-shutoff no-signal-lights-out startup-input '
    'digital-link-signal-level color-format auto-signal auto-setup '
    'auto-setup-position auto-setup-signal-level sub-memory-changeover '
    'digital-link-mode projection-method screen-setting schedule '
    'quick-startup quick-startup-period';

/// The entries the FRQ and FRZ series have and the RZ990 has not.
const _frHave =
    'tv-system audio-mute volume-step volume balance audio-in-shutter '
    'audio-in-standby audio-input-hdmi1';

const _frqHave =
    '$_frHave hlg-system-gamma film-detection convergence-correction '
    'menu-mode no-signal-secondary-input';

const _frzHave =
    '$_frHave uniformity-correction custom-masking closed-caption '
    'rgb-input-setting image-rotation eco-ambient-light eco-auto-power-save';

/// Every entry each of the five series has.
const _fiveEntries = {
  'RZ990':
      '$_fiveHave default-picture-mode dynamic-gamma auto-iris-level '
      'manual-iris-intensity uniformity-correction custom-masking menu-mode '
      'shutter-sync backup-input no-signal-secondary-input hdmi-signal-level '
      'dvi-signal-level sdi-signal-level lens-throw-type contrast-sync '
      'mps-mode image-rotation',
  'FRQ60': '$_fiveHave $_frqHave custom-masking',
  'FRQ50': '$_fiveHave $_frqHave',
  'FRZ60': '$_fiveHave $_frzHave',
  'FRZ55': '$_fiveHave $_frzHave backup-input',
};

const _pictureModes =
    'dynamic natural standard cinema graphic dicom-sim rec-709';
const _logo = 'user-logo default-logo';

const _frqOptions = {
  'picture-mode': _pictureModes,
  'dynamic-contrast': 'off mode-1 mode-2',
  'daylight-view': 'off auto level-2 level-3 level-4 level-5 level-6',
  'noise-reduction': 'off level-1 level-2 level-3',
  'frame-response': 'normal fixed fast',
  'back-color': 'blue black $_logo',
  'startup-logo': 'off $_logo',
  'menu-mode': 'normal simple',
  'no-signal-secondary-input': 'off',
  'startup-input': 'computer-1 hdmi-1 hdmi-2 last-used digital-link',
  'screen-setting': '16-10 16-9 4-3 17-9',
};

const _frzOptions = {
  'picture-mode': _pictureModes,
  'gamma': 'default 1-8 2-0 2-2',
  'dynamic-contrast': 'off mode-1 mode-2',
  'daylight-view': 'off auto level-2 level-3 level-4',
  'noise-reduction': 'off level-1 level-2 level-3',
  'frame-response': 'normal fast',
  'uniformity-correction': 'off pc',
  'back-color': 'blue black $_logo',
  'startup-logo': 'off $_logo',
  'startup-input':
      'computer-1 computer-2 dvi-d hdmi-1 hdmi-2 sdi-1 last-used digital-link',
  'rgb-input-setting': 'rgb y-c',
  'screen-setting': '16-10 16-9 4-3',
};

/// Where one of the five has only some options of an entry; of every other
/// choice it has, it has them all.
const _fiveOptions = {
  'RZ990': {
    'picture-mode': _pictureModes,
    'default-picture-mode':
        'auto standard dynamic natural cinema graphic dicom-sim rec-709',
    'gamma': 'default 1-8 2-0 2-2 user-1',
    'daylight-view': 'off auto level-2 level-3 level-4 level-5 level-6',
    'noise-reduction': 'off level-1 level-2 level-3',
    'frame-response': 'normal fixed fast',
    'uniformity-correction': 'off pc',
    'back-color': 'blue black $_logo',
    'startup-logo': 'off $_logo',
    'menu-mode': 'normal simple',
    'no-signal-secondary-input':
        'off hdmi-1 sdi-1 computer-1 dvi-d digital-link',
    'startup-input':
        'computer-1 computer-2 dvi-d hdmi-1 sdi-1 last-used digital-link',
    'screen-setting': '16-10 16-9 4-3',
  },
  'FRQ60': _frqOptions,
  'FRQ50': _frqOptions,
  'FRZ60': _frzOptions,
  'FRZ55': _frzOptions,
};

/// How many of the other 40 command lists each entry is in; entries with no
/// series are in all 40. A change here is a change of what a model is offered.
const _tables = <String, int>{
  // Picture
  'picture-mode': 40,
  'default-picture-mode': 12,
  'contrast': 40,
  'brightness': 40,
  'color': 40,
  'tint': 40,
  'sharpness': 40,
  'gamma': 37,
  'dynamic-contrast': 38,
  'daylight-view': 40,
  'noise-reduction': 40,
  'digital-cinema-reality': 40,
  'color-space': 23,
  'frame-response': 39,
  'quad-pixel-drive': 10,
  // Advanced
  'dynamic-gamma': 37,
  'auto-iris-level': 37,
  'manual-iris-intensity': 37,
  'hlg-system-gamma': 18,
  'color-correction-6axis': 19,
  'gradation-smoother': 12,
  'film-detection': 17,
  'frame-creation': 11,
  'frame-lock': 13,
  'smooth-pixel-drive': 3,
  'uniformity-correction': 39,
  'uniformity-mode': 17,
  'convergence-correction': 10,
  'digital-zoom-mode': 40,
  'digital-zoom': 40,
  // Display and OSD
  'freeze': 40,
  'back-color': 40,
  'startup-logo': 40,
  'warning-message': 40,
  'aspect': 40,
  'status-key': 40,
  'screen-marker': 12,
  'custom-masking': 39,
  'input-guide': 40,
  'osd-position': 40,
  'osd-design': 40,
  'osd-memory': 40,
  'osd-rotation': 37,
  'osd-size': 5,
  'menu-mode': 27,
  'osd-language': 40,
  'closed-caption': 7,
  'waveform-monitor': 39,
  'waveform-line': 39,
  'large-screen-correction': 12,
  // Shutter
  'shutter-fade-in': 40,
  'shutter-fade-out': 40,
  'shutter-startup': 40,
  'shutter-shutoff': 22,
  'shutter-sync': 32,
  // Input and Signal
  'backup-input': 38,
  'backup-auto-switch': 38,
  'no-signal-shutoff': 39,
  'no-signal-lights-out': 34,
  'no-signal-secondary-input': 20,
  'startup-input': 40,
  // Only the lists that read the level with the general key; the others
  // write it per input and are not offered this entry.
  'hdmi-signal-level': 20,
  'dvi-signal-level': 20,
  'displayport-signal-level': 7,
  'digital-link-signal-level': 29,
  'sdi-signal-level': 23,
  'hdmi-equalizer': 16,
  'hdmi-auto-color-space': 13,
  'hdmi-auto-gamma': 13,
  'rgb-input-setting': 15,
  'tv-system': 16,
  'color-format': 40,
  'auto-signal': 27,
  'auto-setup': 27,
  'auto-setup-position': 27,
  'auto-setup-signal-level': 26,
  'sub-memory-changeover': 40,
  'digital-link-mode': 27,
  // Lens
  'lens-memory-load': 29,
  'lens-memory-save': 29,
  'active-focus-optimizer': 19,
  'lens-end-focus': 11,
  'periphery-focus': 8,
  'lens-type': 16,
  'lens-throw-type': 11,
  // Light output and sync
  'contrast-sync': 33,
  'mps-mode': 32,
  'lamp-select': 4,
  // Audio
  'audio-mute': 2,
  'volume-step': 2,
  'volume': 2,
  'balance': 2,
  'audio-in-shutter': 2,
  'audio-in-standby': 2,
  'audio-input-hdmi1': 2,
  // 3D
  '3d-input-format': 14,
  '3d-lr-swap': 14,
  '3d-system': 14,
  '3d-sync-mode': 14,
  '3d-test-mode': 14,
  '3d-safety-message': 14,
  // P in P
  'pip-mode': 15,
  'pip-type': 15,
  'pip-main-source': 15,
  'pip-sub-source': 15,
  // Installation and system
  'projection-method': 40,
  'screen-setting': 40,
  'image-rotation': 14,
  'schedule': 40,
  'quick-startup': 16,
  'quick-startup-period': 16,
  'indicator-mode': 12,
  'eco-ambient-light': 2,
  'eco-auto-power-save': 1,
  'eco-signal-detection': 1,
};

/// Commands of the remote keys, which are not Library entries.
const _remoteKeys = [
  'OMN',
  'OBK',
  'OEN',
  'OCU',
  'OCD',
  'OCL',
  'OCR',
  'OST',
  'FC1',
  'VS1',
  'IPT',
  'DLK',
  'OSL',
  'ONK',
  'OEC',
  'OSA',
  'OFC',
];

void main() {
  group('the catalog', () {
    test('has 115 entries', () {
      expect(kLibraryCatalog, hasLength(115));
    });

    test('has the entries of each category', () {
      final counts = <LibraryCategory, int>{};
      for (final e in kLibraryCatalog) {
        counts[e.category] = (counts[e.category] ?? 0) + 1;
      }
      expect(counts, {
        LibraryCategory.picture: 15,
        LibraryCategory.advanced: 15,
        LibraryCategory.displayAndOsd: 20,
        LibraryCategory.shutter: 5,
        LibraryCategory.inputAndSignal: 23,
        LibraryCategory.lens: 7,
        LibraryCategory.lightOutputAndSync: 3,
        LibraryCategory.audio: 7,
        LibraryCategory.threeD: 6,
        LibraryCategory.pictureInPicture: 4,
        LibraryCategory.installationAndSystem: 10,
      });
    });

    test('lists the categories in the order of the rail', () {
      expect(
        [for (final c in LibraryCategory.values) c.label],
        [
          'Picture',
          'Display and OSD',
          'Shutter',
          'Input and Signal',
          'Lens',
          'Light output and sync',
          'Installation and system',
          'Audio',
          '3D',
          'P in P',
          'Advanced',
        ],
      );
    });

    test('entry ids are unique, kebab-case', () {
      final ids = [for (final e in kLibraryCatalog) e.id];
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, matches(RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')));
      }
    });

    test('option ids are unique within an entry', () {
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is! ChoiceKind) continue;
        final ids = [for (final o in kind.options) o.id];
        expect(ids.toSet(), hasLength(ids.length), reason: e.id);
        for (final id in ids) {
          expect(
            id,
            matches(RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')),
            reason: e.id,
          );
        }
      }
    });

    test('every entry has a name, a sentence and commands that send', () {
      for (final e in kLibraryCatalog) {
        expect(e.name.trim(), isNotEmpty, reason: e.id);
        expect(e.description.trim(), isNotEmpty, reason: e.id);
        expect(e.commands, isNotEmpty, reason: e.id);
        for (final c in e.commands) {
          expect(c.trim(), isNotEmpty, reason: e.id);
          expect(c, isNot(contains(' ')), reason: '${e.id}: $c');
        }
        final kind = e.kind;
        if (kind is ChoiceKind) {
          expect(kind.options, isNotEmpty, reason: e.id);
          for (final o in kind.options) {
            expect(o.label.trim(), isNotEmpty, reason: '${e.id} ${o.id}');
          }
        }
      }
    });

    test('has the number and step entries with their exact commands', () {
      // id: prefix, min, max, start, and the command at min, max and start.
      const values = <String, (int, int, int, String, String, String)>{
        'contrast': (1, 63, 32, 'VCN:001', 'VCN:063', 'VCN:032'),
        'brightness': (1, 63, 32, 'VBR:001', 'VBR:063', 'VBR:032'),
        'color': (1, 63, 32, 'VCO:001', 'VCO:063', 'VCO:032'),
        'tint': (1, 63, 32, 'VTN:001', 'VTN:063', 'VTN:032'),
        'sharpness': (0, 15, 8, 'VSR:000', 'VSR:015', 'VSR:008'),
        'auto-iris-level': (0, 255, 128, 'OAI:A000', 'OAI:A255', 'OAI:A128'),
        'manual-iris-intensity': (
          0,
          255,
          128,
          'OAI:M000',
          'OAI:M255',
          'OAI:M128',
        ),
        'hlg-system-gamma': (
          100,
          162,
          120,
          'VXX:HLGS1=1.00',
          'VXX:HLGS1=1.62',
          'VXX:HLGS1=1.20',
        ),
        'digital-zoom': (50, 999, 100, 'OZO:050', 'OZO:999', 'OZO:100'),
        'waveform-line': (
          0,
          2399,
          0,
          'VXX:WMLI0=+00000',
          'VXX:WMLI0=+02399',
          'VXX:WMLI0=+00000',
        ),
        'sub-memory-changeover': (1, 96, 1, 'OCS:01', 'OCS:96', 'OCS:01'),
        'volume': (0, 63, 0, 'AVL:000', 'AVL:063', 'AVL:000'),
        'balance': (-16, 16, 0, 'ABL:-16', 'ABL:016', 'ABL:000'),
      };
      expect(values.keys.toSet(), {
        for (final e in kLibraryCatalog)
          if (e.kind is ValueKind) e.id,
      });
      for (final MapEntry(key: id, value: v) in values.entries) {
        final (min, max, start, atMin, atMax, atStart) = v;
        final kind = libraryEntryById(id)!.kind as ValueKind;
        expect((kind.min, kind.max, kind.start), (min, max, start), reason: id);
        expect(kind.command(kind.min), atMin, reason: id);
        expect(kind.command(kind.max), atMax, reason: id);
        expect(kind.command(kind.start), atStart, reason: id);
        expect(kind.sendLabel, 'Set', reason: id);
      }

      const steps = {
        'periphery-focus': (('Near', 'LPN'), ('Far', 'LPF')),
        'volume-step': (('Down', 'AUD'), ('Up', 'AUU')),
      };
      expect(steps.keys.toSet(), {
        for (final e in kLibraryCatalog)
          if (e.kind is StepKind) e.id,
      });
      for (final MapEntry(key: id, value: (minus, plus)) in steps.entries) {
        final kind = libraryEntryById(id)!.kind as StepKind;
        expect((kind.minus.word, kind.minus.command), minus, reason: id);
        expect((kind.plus.word, kind.plus.command), plus, reason: id);
      }
    });

    test('reads the current value with the entry\'s query', () {
      expect(
        {
          for (final e in kLibraryCatalog)
            if (e.kind is ValueKind || e.kind is StepKind) e.id: e.query,
        },
        {
          'contrast': 'QVR',
          'brightness': 'QVB',
          'color': 'QVC',
          'tint': 'QVT',
          'sharpness': 'QVS',
          'auto-iris-level': 'QAI:A',
          'manual-iris-intensity': 'QAI:M',
          'hlg-system-gamma': 'QVX:HLGS1',
          'digital-zoom': 'QZO',
          'waveform-line': 'QVX:WMLI0',
          'sub-memory-changeover': null,
          'periphery-focus': null,
          'volume-step': null,
          'volume': 'QAV',
          'balance': 'QBL',
        },
      );
    });

    test('the lens steps and the focus end drive ask as lens motion', () {
      expect(
        libraryEntryById('periphery-focus')!.confirm,
        ConfirmGroup.lensSteps,
      );
      expect(
        libraryEntryById('lens-end-focus')!.confirm,
        ConfirmGroup.lensHome,
      );
      expect(
        libraryEntryById('volume-step')!.confirm,
        ConfirmGroup.customCommands,
      );
      expect(
        libraryEntryById('contrast')!.confirm,
        ConfirmGroup.customCommands,
      );
    });

    test('marks the commands that change the installation as dangerous', () {
      expect(
        {
          for (final e in kLibraryCatalog)
            if (e.dangerous) e.id,
        },
        {
          'digital-link-mode',
          'lens-memory-save',
          'mps-mode',
          'lamp-select',
          'projection-method',
          'screen-setting',
          'image-rotation',
        },
      );
    });

    test('has no remote key', () {
      for (final e in kLibraryCatalog) {
        for (final c in e.commands) {
          final key = c.split(RegExp(r'[:=]')).first;
          expect(_remoteKeys, isNot(contains(key)), reason: '${e.id}: $c');
        }
      }
    });

    test(
      'every command of the catalog is sent by one entry only, per option',
      () {
        // Two options of one entry may share a command when they are for
        // different series; two entries never send the same command.
        final owner = <String, String>{};
        for (final e in kLibraryCatalog) {
          for (final c in e.commands.toSet()) {
            final other = owner[c];
            expect(
              other,
              anyOf(isNull, e.id),
              reason: '$c in $other and ${e.id}',
            );
            owner[c] = e.id;
          }
        }
      },
    );

    test('lens memory load and save have the ten memories', () {
      for (final (id, key, label) in [
        ('lens-memory-load', 'VXX:LNMI1', 'Load'),
        ('lens-memory-save', 'VXX:LNMI2', 'Save'),
      ]) {
        final kind = libraryEntryById(id)!.kind as ChoiceKind;
        expect(kind.sendLabel, label);
        expect(kind.options, hasLength(10));
        for (var n = 1; n <= 10; n++) {
          final o = kind.options[n - 1];
          expect(o.id, 'memory-$n');
          expect(o.label, 'Memory $n');
          expect(o.command, '$key=+0000${n - 1}');
        }
      }
    });

    test('the other choices send with Set', () {
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is ChoiceKind && !e.id.startsWith('lens-memory')) {
          expect(kind.sendLabel, 'Set', reason: e.id);
        }
      }
    });

    test('a lens memory load asks like the lens home does', () {
      expect(
        libraryEntryById('lens-memory-load')!.confirm,
        ConfirmGroup.lensHome,
      );
      expect(
        libraryEntryById('lens-memory-save')!.confirm,
        ConfirmGroup.customCommands,
      );
      expect(
        libraryEntryById('picture-mode')!.confirm,
        ConfirmGroup.customCommands,
      );
    });

    test('carries the options the General tab shows today', () {
      String label(String id, String optionId) =>
          (libraryEntryById(id)!.kind as ChoiceKind)
              .optionById(optionId)!
              .label;
      expect(label('picture-mode', 'dicom-sim'), 'DICOM sim.');
      expect(label('projection-method', 'front-desk'), 'Front, desk');
      expect(label('shutter-fade-in', 'off'), 'Off');
      expect(label('shutter-fade-in', '0-5s'), '0.5 s');
      expect(label('startup-logo', 'default-logo'), 'Default logo');
    });

    test('every entry is in as many command lists as its row says', () {
      expect(_tables.keys.toSet(), {for (final e in kLibraryCatalog) e.id});
      final others = kTableSeries.difference(_five);
      expect(others, hasLength(40));
      for (final e in kLibraryCatalog) {
        final count = e.series.isEmpty
            ? others.length
            : e.series.intersection(others).length;
        expect(count, _tables[e.id], reason: e.id);
      }
    });

    test('an option is offered only where its entry is', () {
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is! ChoiceKind || e.series.isEmpty) continue;
        for (final o in kind.options) {
          if (o.series == null) continue;
          expect(
            o.series!.difference(e.series),
            isEmpty,
            reason: '${e.id} ${o.id}',
          );
        }
      }
    });

    test('an option with a series list is in at least one list', () {
      for (final e in kLibraryCatalog) {
        final kind = e.kind;
        if (kind is! ChoiceKind) continue;
        for (final o in kind.options) {
          if (o.series == null) continue;
          expect(o.series, isNotEmpty, reason: '${e.id} ${o.id}');
        }
      }
    });

    test(
      'a series is listed or may work, never both, and every key is one',
      () {
        void check(Set<String> listed, Set<String> may, String where) {
          expect(listed.intersection(may), isEmpty, reason: where);
          expect(
            // The keys the catalog's `_t` accepts: a series that shares its
            // names with another has no model of its own.
            listed.union(may).difference(kTableSeries),
            isEmpty,
            reason: where,
          );
        }

        for (final e in kLibraryCatalog) {
          check(e.series, e.maySeries, e.id);
          // Without a list every series has it, so none is left that may.
          if (e.series.isEmpty) {
            expect(e.maySeries, isEmpty, reason: e.id);
          }
          final kind = e.kind;
          if (kind is! ChoiceKind) continue;
          for (final o in kind.options) {
            check(o.series ?? const {}, o.maySeries, '${e.id} ${o.id}');
            if (o.series == null) {
              expect(o.maySeries, isEmpty, reason: '${e.id} ${o.id}');
            }
          }
        }
      },
    );

    test('the RZ990, FRQ and FRZ series have exactly these entries', () {
      expect(_fiveEntries.keys.toSet(), _five);
      for (final MapEntry(key: series, value: ids) in _fiveEntries.entries) {
        final expected = ids.split(' ');
        expect(expected.toSet(), hasLength(expected.length), reason: series);
        expect(
          {
            for (final e in kLibraryCatalog)
              if (e.supportsSeries(series)) e.id,
          },
          expected.toSet(),
          reason: series,
        );
      }
      expect(
        [for (final ids in _fiveEntries.values) ids.split(' ').length],
        [65, 62, 61, 63, 64],
      );
    });

    test('the RZ990, FRQ and FRZ series have exactly these options', () {
      for (final MapEntry(key: series, value: ids) in _fiveEntries.entries) {
        final partial = _fiveOptions[series]!;
        expect(ids.split(' '), containsAll(partial.keys), reason: series);
        for (final id in ids.split(' ')) {
          final kind = libraryEntryById(id)!.kind;
          if (kind is! ChoiceKind) continue;
          final all = [for (final o in kind.options) o.id];
          final listed = [
            for (final o in kind.options)
              if (o.supportsSeries(series)) o.id,
          ];
          expect(listed, partial[id]?.split(' ') ?? all, reason: '$series $id');
          if (partial.containsKey(id)) {
            expect(listed, isNot(all), reason: '$series $id');
          }
        }
      }
    });

    test('eco and audio entries keep their other series', () {
      Set<String> series(String id) => libraryEntryById(id)!.series;
      for (final id in [
        'audio-mute',
        'audio-in-shutter',
        'audio-in-standby',
        'audio-input-hdmi1',
        'volume-step',
        'volume',
        'balance',
      ]) {
        expect(
          series(id),
          containsAll(['FRQ60', 'FRQ50', 'FRZ60', 'FRZ55']),
          reason: id,
        );
      }
      expect(series('eco-ambient-light'), containsAll(['FRZ60', 'FRZ55']));
      expect(series('eco-auto-power-save'), containsAll(['FRZ60', 'FRZ55']));
      expect(series('eco-signal-detection'), contains('MZ670'));
      for (final id in ['lens-memory-load', 'lens-memory-save']) {
        expect(series(id), isNotEmpty, reason: id);
        expect(series(id), isNot(contains('RZ970')), reason: id);
      }
    });

    test('libraryEntryById finds an entry and not an unknown id', () {
      expect(libraryEntryById('gamma')!.name, 'Gamma');
      expect(libraryEntryById('no-such-entry'), isNull);
    });
  });

  group('the lens type entries', () {
    ChoiceKind kindOf(String id) => libraryEntryById(id)!.kind as ChoiceKind;

    test('are two Lens choices, the last of the category', () {
      final lens = [
        for (final e in kLibraryCatalog)
          if (e.category == LibraryCategory.lens) e.id,
      ];
      expect(lens.sublist(lens.length - 2), ['lens-type', 'lens-throw-type']);

      final type = libraryEntryById('lens-type')!;
      expect(type.name, 'Lens type');
      expect(type.description, 'Which ET-D75LE lens is mounted.');
      expect(
        type.hint,
        'For ET-D75LE lenses. ET-D3LE lenses are detected automatically.',
      );
      expect(type.query, 'QVX:LNEI1');

      final throwType = libraryEntryById('lens-throw-type')!;
      expect(throwType.name, 'Lens throw type');
      expect(throwType.description, 'Normal or ultra short throw lens.');
      expect(throwType.hint, isNull);
      expect(throwType.query, 'QVX:LNSI6');

      for (final e in [type, throwType]) {
        expect(e.dangerous, isFalse, reason: e.id);
        expect(e.confirm, ConfirmGroup.customCommands, reason: e.id);
        expect((e.kind as ChoiceKind).sendLabel, 'Set', reason: e.id);
      }
    });

    test('send these codes under these names', () {
      List<(String, String, String)> options(String id) => [
        for (final o in kindOf(id).options) (o.id, o.label, o.command),
      ];
      expect(options('lens-type'), [
        ('et-d75le6', 'ET-D75LE6', 'VXX:LNEI1=+00001'),
        ('et-d75le8', 'ET-D75LE8', 'VXX:LNEI1=+00006'),
        ('et-d75le10', 'ET-D75LE10', 'VXX:LNEI1=+00002'),
        ('et-d75le20', 'ET-D75LE20', 'VXX:LNEI1=+00003'),
        ('et-d75le30', 'ET-D75LE30', 'VXX:LNEI1=+00004'),
        ('et-d75le40', 'ET-D75LE40', 'VXX:LNEI1=+00005'),
        ('et-d75le50', 'ET-D75LE50', 'VXX:LNEI1=+00009'),
        ('et-d75le90', 'ET-D75LE90', 'VXX:LNEI1=+00008'),
        ('et-d75le95', 'ET-D75LE95', 'VXX:LNEI1=+00007'),
      ]);
      expect(options('lens-throw-type'), [
        ('normal', 'Normal', 'VXX:LNSI6=+00000'),
        ('ultra-short-throw', 'Ultra short throw', 'VXX:LNSI6=+00001'),
        (
          'ultra-short-throw-zoom',
          'Ultra short throw zoom',
          'VXX:LNSI6=+00002',
        ),
      ]);
    });

    const d75 = [
      'et-d75le6',
      'et-d75le8',
      'et-d75le10',
      'et-d75le20',
      'et-d75le30',
      'et-d75le40',
      'et-d75le50',
      'et-d75le90',
      'et-d75le95',
    ];
    const normal = 'normal';
    const ust = 'ultra-short-throw';
    const zoom = 'ultra-short-throw-zoom';

    // By model: whether each entry is listed for it, and the options it is
    // sent.
    final models = <String, (bool, List<String>, bool, List<String>)>{
      'PT-RQ35K': (true, d75, false, []),
      'PT-RQ25K': (true, [...d75]..remove('et-d75le90'), false, []),
      'PT-RQ45K': (true, ['et-d75le95'], false, []),
      'PT-HTQ20': (true, ['et-d75le95'], false, []),
      'PT-RZ770': (false, [], true, [normal, ust, zoom]),
      'PT-RZ12K': (false, [], true, [normal, ust]),
      'PT-RDQ11': (false, [], true, [normal, zoom]),
      'PT-RQ7': (false, [], false, [normal, ust, zoom]),
      'PT-DZ870': (false, [], false, []),
      'PT-RZ990': (false, [], true, [normal, ust, zoom]),
      'PT-FRQ60': (false, [], false, []),
      // Not in the table: not checked, so it is sent everything.
      'PT-ABC1': (true, d75, true, [normal, ust, zoom]),
    };

    test('reach each model with the options it has', () {
      for (final MapEntry(key: model, value: expected) in models.entries) {
        final (typeListed, typeTaken, throwListed, throwTaken) = expected;
        for (final (id, listed, taken) in [
          ('lens-type', typeListed, typeTaken),
          ('lens-throw-type', throwListed, throwTaken),
        ]) {
          final entry = libraryEntryById(id)!;
          expect(
            entrySupportsModel(entry, model),
            listed,
            reason: '$id on $model',
          );
          expect(
            [
              for (final o in kindOf(id).options)
                if (projectorTakes(entry, model, o)) o.id,
            ],
            taken,
            reason: '$id on $model',
          );
        }
      }
    });
  });

  group('the series a command may work on', () {
    // By entry id, or `entry/option`: the whole of every list.
    const rq45 = 'RQ45K RZ44K';
    const noise =
        'RQ45K RZ44K RQ35K RZ34K RQ25K RZ24K RQ50K RZ14K RQ22K RQ7 RZ7 '
        'REQ12 REQ15 REZ12 REZ15 HTQ20';
    const lists = {
      'displayport-signal-level': rq45,
      'sdi-signal-level': '$rq45 HTQ20',
      'hdmi-auto-color-space': 'RQ35K RZ34K',
      'hdmi-auto-gamma': 'RQ35K RZ34K',
      'backup-auto-switch': 'RZ990',
      'digital-link-mode': 'RQ7 RZ7',
      'digital-link-mode/long-reach': 'RQ7 RZ7 RZ670',
      'default-picture-mode': 'HTQ20',
      'color-correction-6axis': 'HTQ20',
      'indicator-mode': 'HTQ20',
      'image-rotation': 'RZ570',
      'dynamic-contrast': 'RZ570 DZ780',
      'picture-mode/user': 'RZ970 RZ770 RZ670',
      'noise-reduction/level-4': noise,
      'noise-reduction/level-5': noise,
      'noise-reduction/level-6': noise,
      'uniformity-correction/pc': 'RQ22K',
      'back-color/user-logo': '$rq45 REZ12',
      'startup-logo/user-logo': rq45,
      'no-signal-secondary-input/displayport': '$rq45 RQ7 RZ7',
      'startup-input/sdi-1': '$rq45 HTQ20 RZ570',
      'startup-input/last-used': 'RQ7 RZ7 REQ12 REQ15 REZ12 REZ15',
      'startup-input/displayport': 'RQ7 RZ7',
      'pip-main-source/dvi-d': 'RZ12K',
      'pip-main-source/sdi-1': 'RZ670',
      'pip-sub-source/sdi-1': 'RZ670',
      'daylight-view/level-7': 'HTQ20',
      'daylight-view/level-8': 'HTQ20',
      'daylight-view/level-9': 'HTQ20',
      'screen-setting/21-9': 'HTQ20',
      'lens-throw-type': 'RQ7 RZ7',
      'lens-throw-type/ultra-short-throw': 'RQ7 RZ7',
      'lens-throw-type/ultra-short-throw-zoom': 'RQ7 RZ7',
    };
    final expected = {
      for (final MapEntry(:key, :value) in lists.entries)
        key: value.split(' ').toSet(),
    };

    LibraryOption option(String id, String optionId) =>
        (libraryEntryById(id)!.kind as ChoiceKind).optionById(optionId)!;

    test('are these, and no other entry or option has any', () {
      final actual = <String, Set<String>>{};
      for (final e in kLibraryCatalog) {
        if (e.maySeries.isNotEmpty) actual[e.id] = e.maySeries;
        final kind = e.kind;
        if (kind is! ChoiceKind) continue;
        for (final o in kind.options) {
          if (o.maySeries.isNotEmpty) actual['${e.id}/${o.id}'] = o.maySeries;
        }
      }
      expect(actual, expected);
    });

    test('each is sent the command, and an entry\'s badge does not count '
        'it', () {
      for (final MapEntry(:key, :value) in expected.entries) {
        final [id, ...rest] = key.split('/');
        final entry = libraryEntryById(id)!;
        for (final series in value) {
          final model = 'PT-$series';
          expect(seriesOf(model), series, reason: key);
          expect(
            projectorTakes(
              entry,
              model,
              rest.isEmpty ? null : option(id, rest.single),
            ),
            isTrue,
            reason: '$key on $series',
          );
          if (rest.isEmpty) {
            expect(entrySupportsModel(entry, model), isFalse, reason: key);
          }
        }
      }
    });

    test('Dynamic contrast has no mode 2 on the two that may work', () {
      final entry = libraryEntryById('dynamic-contrast')!;
      bool takes(String series, String optionId) => projectorTakes(
        entry,
        'PT-$series',
        option('dynamic-contrast', optionId),
      );
      for (final series in const ['RZ570', 'DZ780']) {
        expect(takes(series, 'off'), isTrue, reason: series);
        expect(takes(series, 'mode-1'), isTrue, reason: series);
        for (final id in const ['mode-2', 'mode-3', 'user']) {
          expect(takes(series, id), isFalse, reason: '$series $id');
        }
      }
      for (final series in kTableSeries.difference({'RZ570', 'DZ780'})) {
        expect(takes(series, 'mode-2'), isTrue, reason: series);
      }
    });

    test('the DZ13K and DZ21K2 have the upper gamma curves', () {
      for (final id in const [
        '2-1',
        '2-3',
        '2-4',
        '2-5',
        '2-6',
        '2-7',
        '2-8',
        'user-2',
        'dicom',
      ]) {
        final curve = option('gamma', id);
        for (final series in const ['DZ13K', 'DZ21K2']) {
          expect(curve.supportsSeries(series), isTrue, reason: '$id $series');
        }
        for (final series in const ['DZ780', 'DZ870']) {
          expect(curve.supportsSeries(series), isFalse, reason: '$id $series');
        }
      }
    });
  });
}
