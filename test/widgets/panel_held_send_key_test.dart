import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

/// Every kind of item with a button that sends.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Sends',
          icon: 'tune',
          items: [
            PanelItem(id: 'a', entry: 'status-key', osc: 'status'),
            PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(id: 'c', entry: 'picture-mode', osc: 'mode'),
            PanelItem(
              id: 'o',
              entry: 'picture-mode',
              osc: 'mode-buttons',
              show: PanelShow.buttons,
              options: ['cinema'],
            ),
            PanelItem(id: 'v', entry: 'contrast', osc: 'contrast', value: 40),
            PanelItem(
              id: 'r',
              raw: CustomCommand(id: '1', name: 'Raw near', command: 'lpn'),
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder buttonIn(String key) =>
      find.descendant(of: byKey(key), matching: find.byType(CommandButton));

  final buttons = <String, Finder Function()>{
    'an Action': () => byKey('panel-action-a'),
    'a Toggle': () => byKey('panel-on-t'),
    'a dropdown\'s Set': () => buttonIn('panel-choice-c'),
    'an option button': () => find.byWidgetPredicate((w) {
      final key = w.key;
      return w is CommandButton &&
          key is ValueKey<String> &&
          key.value.startsWith('panel-option-o-');
    }).first,
    'a Value\'s Set': () => byKey('panel-value-set-v'),
    'a raw command\'s Run': () => byKey('run-1'),
  };

  for (final MapEntry(key: name, value: button) in buttons.entries) {
    testWidgets('a held Enter or Space on $name sends once', (tester) async {
      await h.pump(tester, panel: _panel, several: true);
      await tester.ensureVisible(button());
      await tester.pumpAndSettle();
      Focus.of(
        tester.element(
          find.descendant(of: button(), matching: find.byType(Text)).last,
        ),
      ).requestFocus();
      await tester.pumpAndSettle();

      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        h.fake.sentCommands.clear();
        await tester.sendKeyDownEvent(key);
        await tester.pumpAndSettle();
        for (var i = 0; i < 4; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(h.sent(), hasLength(1), reason: key.keyLabel);
      }
    });
  }
}
