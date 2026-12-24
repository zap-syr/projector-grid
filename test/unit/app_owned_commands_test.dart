import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/app_owned_commands.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/domain/operating_mode.dart';
import 'package:projector_grid/features/workspace/domain/test_patterns.dart';

/// The files that hold the commands the app's own screens send: the constant
/// files and the dialogs and cards that write through them.
const _sources = [
  'lib/features/workspace/domain/alignment.dart',
  'lib/features/workspace/domain/blend_edge.dart',
  'lib/features/workspace/domain/color_correction.dart',
  'lib/features/workspace/domain/control_options.dart',
  'lib/features/workspace/domain/geometry_modes.dart',
  'lib/features/workspace/domain/lens_commands.dart',
  'lib/features/workspace/domain/multi_brightness.dart',
  'lib/features/workspace/domain/test_patterns.dart',
  'lib/features/workspace/presentation/providers/alignment_provider.dart',
  'lib/features/workspace/presentation/providers/pre_show_provider.dart',
  'lib/features/workspace/presentation/widgets/brightness_control_dialog.dart',
  'lib/features/workspace/presentation/widgets/color_correction_dialog.dart',
  'lib/features/workspace/presentation/widgets/geometry_correction_dialog.dart',
  'lib/features/workspace/presentation/widgets/control_bar/input_card.dart',
  'lib/features/workspace/presentation/widgets/control_bar/lens_card.dart',
  'lib/features/workspace/presentation/widgets/control_bar/power_card.dart',
  'lib/features/workspace/presentation/widgets/control_bar/test_pattern_card.dart',
];

const _sourceFolders = [
  'lib/features/workspace/presentation/widgets/edge_blending',
  'lib/features/workspace/presentation/widgets/brightness',
];

final RegExp _literal = RegExp(r"'([A-Z][A-Za-z0-9:+=.\-]*)");

/// The command keys a source file writes as text: `VPM:`, `OTS:`, `VXX:GMMI0`.
/// A bare key (`EUWI0`) is a `VXX:` key. Queries (`QVX:...`) are not sent
/// to change anything and are left out.
Set<String> _commandKeys(String text) {
  final keys = <String>{};
  for (final m in _literal.allMatches(text)) {
    final s = m.group(1)!;
    final vxx = RegExp(r'^VXX:([A-Z]{3}[SI][0-9A-F]{1,2})').firstMatch(s);
    if (vxx != null) {
      keys.add('VXX:${vxx.group(1)}');
    } else if (RegExp(r'^[A-Z]{3}[SI][0-9A-F]{1,2}$').hasMatch(s)) {
      keys.add('VXX:$s');
    } else if (RegExp(r'^(?:O[A-Z]{2}|V(?!XX)[A-Z]{2}|IIS):').hasMatch(s)) {
      keys.add(s.substring(0, 4));
    } else if (s == 'PON' || s == 'POF') {
      keys.add(s);
    }
  }
  return keys;
}

List<File> _files() => [
  for (final p in _sources) File(p),
  for (final dir in _sourceFolders)
    ...Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart')),
];

bool _covered(String key) =>
    isAppOwnedCommand(key) || isPanelReplacedCommand(key);

void main() {
  group('the Library and the commands the app sends itself', () {
    test('no entry sends a command of the app screens', () {
      for (final e in kLibraryCatalog) {
        for (final c in e.commands) {
          if (isPanelReplacedCommand(c)) continue;
          expect(isAppOwnedCommand(c), isFalse, reason: '${e.id}: $c');
        }
      }
    });

    test(
      'only the panel replaced items and the lens drives are exceptions',
      () {
        final exceptions = {
          for (final e in kLibraryCatalog)
            for (final c in e.commands)
              if (isPanelReplacedCommand(c)) e.id,
        };
        expect(exceptions, {
          'picture-mode',
          'back-color',
          'startup-logo',
          'projection-method',
          'shutter-fade-in',
          'shutter-fade-out',
          'quad-pixel-drive',
          'lens-memory-load',
          'lens-memory-save',
          'lens-end-focus',
        });
      },
    );

    test('every named exception is in the Library', () {
      final sent = {for (final e in kLibraryCatalog) ...e.commands};
      for (final prefix in kPanelReplacedCommandPrefixes) {
        expect(sent.any((c) => c.startsWith(prefix)), isTrue, reason: prefix);
      }
    });

    test('every command key the app screens write is in the list', () {
      var keys = 0;
      for (final f in _files()) {
        for (final key in _commandKeys(f.readAsStringSync())) {
          keys++;
          expect(_covered(key), isTrue, reason: '$key in ${f.path}');
        }
      }
      // The scan must have found the keys: a renamed folder would pass it
      // without looking at anything.
      expect(keys, greaterThan(60));
    });

    test('the commands of the General tab are in the list', () {
      final sent = <String>[
        'PON',
        'POF',
        'OSH:0',
        'OSH:1',
        'OOS:0',
        'OOS:1',
        'IIS:HD1',
        kLensHomeCommand,
        kTestPatternOff,
        ...kTestPatternLabels.keys,
        for (final axis in LensAxis.values)
          for (final speed in LensSpeed.values)
            for (final plus in [true, false])
              lensStepCommand(axis, plus: plus, speed: speed),
        for (final m in OperatingMode.values) 'VXX:OPEI1=${m.protocolValue}',
        'VXX:LOPI2=+00500',
        'VXX:LOPI3=+00500',
        'VXX:BCMI0=+00001',
        'VXX:BCLI0=+00001',
      ];
      for (final c in sent) {
        expect(isAppOwnedCommand(c), isTrue, reason: c);
      }
    });

    test('the shutter toggle of the P key is in the list, whole only', () {
      expect(isAppOwnedCommand('OSH'), isTrue);
      expect(isAppOwnedCommand('OSHX'), isFalse);
    });

    test('the list does not cover a Library only command', () {
      for (final c in [
        'VXX:FDTI1=+00001',
        'OFZ:1',
        'VGA:2.2',
        'OAS',
        'VXX:LNMI1=+00000',
        'VXX:LNEI1=+00001',
        'VXX:LNSI6=+00000',
        'LPM:0',
      ]) {
        expect(isAppOwnedCommand(c), isFalse, reason: c);
      }
    });

    test('the lens memory moves the lens and is the Library\'s', () {
      expect(isLensMotionCommand('VXX:LNMI1=+00003'), isTrue);
      expect(isAppOwnedCommand('VXX:LNMI1=+00003'), isFalse);
      expect(isAppOwnedCommand('VXX:LNMI2=+00003'), isFalse);
    });

    test('every LNSI but the sixth stays with the app screens', () {
      for (final code in ['0', '1', '2', '3', '4', '5', '7', '8', '9', 'A']) {
        expect(isAppOwnedCommand('VXX:LNSI$code=+00001'), isTrue, reason: code);
      }
      expect(isAppOwnedCommand('VXX:LNSI6=+00001'), isFalse);
    });
  });
}
