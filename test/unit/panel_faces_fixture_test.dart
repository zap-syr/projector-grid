import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_api.dart' show Json;
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/web_panel_dto.dart';
import 'package:projector_grid/features/workspace/domain/web_panel_values.dart';

/// Writes what [panelItemFace] and [panelButtonMark] say of every pair of a
/// projector's value and a pick to `test/fixtures/panel_faces.json`. The web
/// page has a function of its own for it, and its tests check that one against
/// this file. Regenerate with
/// `flutter test --update-goldens test/unit/panel_faces_fixture_test.dart`.
void main() {
  test('the faces and marks the web page is checked against', () {
    const items = [
      PanelItem(id: 'mode', entry: 'picture-mode'),
      PanelItem(id: 'contrast', entry: 'contrast'),
      PanelItem(id: 'gamma', entry: 'hlg-system-gamma'),
      PanelItem(id: 'qpd', entry: 'quad-pixel-drive'),
    ];
    LibraryKind kindOf(String id) =>
        libraryEntryById(items.singleWhere((i) => i.id == id).entry!)!.kind;
    OptionReading option(String id) =>
        OptionReading((kindOf('mode') as ChoiceKind).optionById(id)!);

    const emptied = UnknownReading('');
    const unsaid = [null, NotReadable(), UnknownReading('XYZ')];
    // Of each item the values it can have, and the picks made for it.
    final cases = <String, (List<PanelReading>, List<PanelReading>)>{
      'mode': (
        [option('cinema'), option('standard')],
        [option('cinema'), option('standard')],
      ),
      'contrast': (
        const [NumberReading(40), NumberReading(45)],
        const [NumberReading(40), NumberReading(45), emptied],
      ),
      'gamma': (const [NumberReading(125)], const [NumberReading(130)]),
      'qpd': (const [SwitchReading(on: true), SwitchReading(on: false)], []),
    };

    Json? valueJson(String id, PanelValue? value) {
      final item = items.singleWhere((i) => i.id == id);
      final json = panelValuesJson(
        projector: 'n1',
        items: [item],
        readings: PanelReadings(
          projectorId: 'n1',
          values: {item.entry!: ?value},
        ),
      );
      return (json['values']! as Json)[id] as Json?;
    }

    Object? plain(PanelReading? reading, LibraryKind kind) => switch (reading) {
      OptionReading(:final option) => option.id,
      SwitchReading(:final on) => on ? 'on' : 'off',
      NumberReading(:final steps) => (kind as ValueKind).toNumber(steps),
      UnknownReading(:final text) => text,
      NotReadable() || null => null,
    };

    final faces = <Json>[];
    final marks = <Json>[];
    for (final MapEntry(key: id, value: (readings, picks)) in cases.entries) {
      final kind = kindOf(id);
      final values = [
        null,
        for (final reading in [...unsaid, ...readings]) ...[
          PanelValue(reading: reading),
          for (final sent in readings)
            for (final outcome in SentOutcome.values)
              PanelValue(reading: reading, sent: SentValue(sent, outcome)),
        ],
      ];
      for (final value in values) {
        final json = valueJson(id, value);
        for (final slow in [false, if (value?.reading == null) true]) {
          for (final pick in [null, ...picks]) {
            final face = panelItemFace(
              kind,
              value,
              pick == null ? null : PanelPick(pick),
              slow: slow,
            );
            faces.add({
              'item': id,
              'value': json,
              if (slow) 'slow': true,
              'pick': plain(pick, kind),
              'face': {
                'state': face.state.name,
                'shown': plain(face.shown, kind),
                'words': face.words,
                'dot': face.state.dot.name,
                'sendLooksOn': face.sendLooksOn,
              },
            });
          }
          if (kind is ValueKind) continue;
          for (final option in readings) {
            final mark = panelButtonMark(value?.reading, option, slow: slow);
            marks.add({
              'value': json,
              if (slow) 'slow': true,
              'option': plain(option, kind),
              'mark': mark.name,
              'words': mark.words,
            });
          }
        }
      }
    }

    final panel = panelJson(
      const CommandPanel(
        page: 'p',
        pages: [
          PanelPage(
            id: 'p',
            name: 'P',
            cards: [PanelCard(id: 'c', title: 'C', items: items)],
          ),
        ],
      ),
      const [],
    );
    String lines(Iterable<Object?> all) => all.map(jsonEncode).join(',\n');
    final page = (panel['pages']! as List).single as Json;
    final card = (page['cards']! as List).single as Json;
    final text =
        '{"items":[\n${lines(card['items']! as List)}\n],\n'
        '"faces":[\n${lines(faces)}\n],\n'
        '"marks":[\n${lines(marks)}\n]}\n';

    final file = File('test/fixtures/panel_faces.json');
    if (autoUpdateGoldenFiles) {
      file.writeAsStringSync(text);
      return;
    }
    expect(file.readAsStringSync().replaceAll('\r\n', '\n'), text);
  });
}
