import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_label.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';

void main() {
  group('libraryCommandLabel', () {
    test('names a toggle by entry and state', () {
      expect(libraryCommandLabel('VXX:FDTI1=+00001'), 'Film detection: On');
      expect(libraryCommandLabel('VXX:FDTI1=+00000'), 'Film detection: Off');
      expect(libraryCommandLabel('OFZ:1'), 'Freeze: On');
    });

    test('names a choice by entry and option', () {
      expect(libraryCommandLabel('VGA:2.2'), 'Gamma: 2.2');
      expect(
        libraryCommandLabel('VXX:LNMI1=+00002'),
        'Lens memory load: Memory 3',
      );
      expect(
        libraryCommandLabel('VXX:LNMI2=+00009'),
        'Lens memory save: Memory 10',
      );
      expect(libraryCommandLabel('OLG:DEU'), 'OSD language: German');
    });

    test('reads the number of a Value back from the command', () {
      expect(libraryCommandLabel('VCN:040'), 'Contrast: 40');
      expect(
        libraryCommandLabel('VXX:HLGS1=1.20'),
        'HDR HLG system gamma: 1.20',
      );
      expect(libraryCommandLabel('VXX:WMLI0=+00012'), 'Waveform line: 12');
      expect(libraryCommandLabel('ABL:-05'), 'Audio balance: -5');
      expect(libraryCommandLabel('OCS:07'), 'Sub memory changeover: 7');
      expect(libraryCommandLabel('OAI:A128'), 'Auto iris contrast level: 128');
      expect(libraryCommandLabel('OAI:M000'), 'Manual iris intensity: 0');
    });

    test('keeps the other commands of the same key', () {
      expect(libraryCommandLabel('OAI:0'), startsWith('Dynamic contrast: '));
      expect(libraryCommandLabel('OAI:D1'), 'Dynamic gamma: 1');
      expect(libraryCommandLabel('VCN:064'), isNull);
      expect(libraryCommandLabel('VCN:40'), isNull);
    });

    test('names a step by entry and word', () {
      expect(libraryCommandLabel('LPN'), 'Periphery focus: Near');
      expect(libraryCommandLabel('LPF'), 'Periphery focus: Far');
      expect(libraryCommandLabel('AUD'), 'Volume up / down: Down');
      expect(libraryCommandLabel('AUU'), 'Volume up / down: Up');
    });

    test('names an action by its entry', () {
      expect(libraryCommandLabel('OAS'), 'Auto setup');
      expect(libraryCommandLabel('STS'), 'Status screen');
    });

    test('a command the Library does not send has no label', () {
      expect(libraryCommandLabel('PON'), isNull);
      expect(libraryCommandLabel('VXX:FDTI1=+00007'), isNull);
      expect(libraryCommandLabel('OAS:1'), isNull);
      expect(libraryCommandLabel(''), isNull);
    });

    test('gives every command of the catalog a label with its entry name', () {
      for (final e in kLibraryCatalog) {
        for (final c in e.commands) {
          final label = libraryCommandLabel(c);
          expect(label, isNotNull, reason: c);
          if (e.kind is! ActionKind) {
            expect(label, startsWith('${e.name}: '), reason: c);
          }
        }
      }
    });
  });

  group('commandLabel with the Library', () {
    test('falls back to the Library after the rules it already has', () {
      expect(commandLabel('VXX:FDTI1=+00001'), 'Film detection: On');
      expect(commandLabel('OLG:FRA'), 'OSD language: French');
    });

    test('keeps the labels of the General tab and names a panel pick', () {
      expect(commandLabel('PON'), 'Power On');
      expect(commandLabel('VPM:CIN'), 'Picture mode: Cinema');
      expect(commandLabel('VXX:QPDI1=+00001'), 'Quad Pixel On');
      expect(commandLabel('OBC:0'), 'Back color: Blue');
    });

    test('an unknown command is shown as it is', () {
      expect(commandLabel('XYZ:1'), 'XYZ:1');
    });
  });
}
