import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Kinds',
          icon: 'tune',
          items: [
            PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(id: 'd', entry: 'picture-mode', pick: 'user', osc: 'm'),
            PanelItem(id: 'z', entry: 'projection-method', osc: 'method'),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late ProviderContainer container;

  /// The app with an RZ570 ('1') and an RQ35K ('2'), the Panel tab open. The
  /// RZ570 has neither Quad Pixel Drive nor the `user` picture mode.
  Future<void> open(WidgetTester tester, {required Set<String> select}) async {
    final fake = FakeProtocolService()
      // Alignment mode reads the shutter before it takes a projector.
      ..rawResponses['QSH'] = '0'
      ..pollResults['10.0.0.1'] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-RZ570'),
      )
      ..pollResults['10.0.0.2'] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-RQ35K'),
      );
    await pumpApp(tester, fake);
    container = appContainer(tester);
    container.read(workspaceProvider.notifier).setNodes([
      node('1').copyWith(name: 'PT-RZ570'),
      node('2').copyWith(name: 'PT-RQ35K'),
    ]);
    container.read(selectionProvider.notifier).set(select);
    container.read(commandPanelProvider.notifier).edit((_) => _panel);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('control-bar-tabs')),
        matching: find.text('Panel'),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  /// The panel control that has the keyboard: its key, with `/send` for the
  /// send button of a dropdown; else the focus node's name.
  String focused() {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    if (context == null) return 'nothing';
    String? found;
    var button = false;
    context.visitAncestorElements((e) {
      if (e.widget is CommandButton) button = true;
      final key = e.widget.key;
      if (key is ValueKey<String> && key.value.startsWith('panel-')) {
        found = key.value;
        return false;
      }
      return true;
    });
    final key = found;
    if (key == null) return node!.debugLabel ?? node.toString();
    return key.startsWith('panel-choice-') && button ? '$key/send' : key;
  }

  Future<void> tabTo(WidgetTester tester, String target) async {
    final seen = <String>[];
    for (var i = 0; i < 120; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      if (focused() == target) return;
      seen.add(focused());
    }
    fail('Tab never reached $target: $seen');
  }

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<String> tabOnce(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    return focused();
  }

  bool isOn(WidgetTester tester, String key) =>
      tester.widget<CommandButton>(find.byKey(ValueKey(key))).onPressed != null;

  /// After the focused control went off: the keyboard is still in its card,
  /// Tab goes on there, the window's shortcuts hear it, and a click on the
  /// canvas gives the canvas its keys.
  Future<void> expectUsable(WidgetTester tester) async {
    expect(focused(), 'panel-chevron-c-1');
    expect(await tabOnce(tester), 'panel-choice-d');

    await chord(tester, LogicalKeyboardKey.digit2);
    expect(container.read(appSettingsProvider).isMonitoringView, isTrue);
    await chord(tester, LogicalKeyboardKey.digit1);

    await tester.tapAt(
      tester.getCenter(find.byType(ProjectorWorkspace)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await chord(tester, LogicalKeyboardKey.keyA);
    expect(container.read(selectionProvider), {'1', '2'});
  }

  testWidgets('a button the selection turns off under the focus', (
    tester,
  ) async {
    await open(tester, select: {'2'});
    await tabTo(tester, 'panel-on-t');

    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();

    expect(isOn(tester, 'panel-on-t'), isFalse);
    await expectUsable(tester);
  });

  testWidgets('Alignment mode started from a button turns it off under the '
      'focus', (tester) async {
    await open(tester, select: {});
    await tabTo(tester, 'panel-on-t');

    // It selects the first projector, the RZ570.
    await chord(tester, LogicalKeyboardKey.keyL);

    expect(container.read(selectionProvider), {'1'});
    expect(isOn(tester, 'panel-on-t'), isFalse);
    expect(focused(), 'panel-chevron-c-1');
    expect(await tabOnce(tester), 'panel-choice-d');
    // Leaving the mode is the same shortcut.
    await chord(tester, LogicalKeyboardKey.keyL);
  });

  testWidgets('a send button whose pick goes dead under the focus', (
    tester,
  ) async {
    await open(tester, select: {'2'});
    await tabTo(tester, 'panel-choice-d/send');

    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<CommandButton>(
            find.descendant(
              of: find.byKey(const ValueKey('panel-choice-d')),
              matching: find.byType(CommandButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await expectUsable(tester);
  });
}
