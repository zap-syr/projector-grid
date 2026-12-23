import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The keys on the Value row, in the whole app window: Tab reaches its - and
/// + from the canvas, and the focus must never be passed to another control
/// while the key that pressed one is still in use.

/// A Toggle above the Value row, so a focus that jumps has something to send.
CommandPanel _panel(int value) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Levels',
          icon: 'tune',
          items: [
            const PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(
              id: 'v',
              entry: 'contrast',
              osc: 'contrast',
              value: value,
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  Finder byKey(String key) => find.byKey(ValueKey(key));
  TextField field(WidgetTester tester) =>
      tester.widget<TextField>(byKey('panel-value-field-v'));
  String text(WidgetTester tester) => field(tester).controller!.text;
  bool inField(WidgetTester tester) => field(tester).focusNode!.hasPrimaryFocus;
  int? stored() =>
      findPanelItem(container.read(commandPanelProvider), 'v')!.value;
  List<String> sent() => [
    for (final (_, command) in fake.sentCommands) command,
  ];

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// The app with the Panel tab open, two projectors selected and the number
  /// [value] on the Value row, as the panel remembers it.
  Future<void> open(WidgetTester tester, int value) async {
    fake = FakeProtocolService();
    await pumpApp(tester, fake);
    container = appContainer(tester);
    container.read(commandPanelProvider.notifier).edit((_) => _panel(value));
    container.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    container.read(selectionProvider.notifier).set({'1', '2'});
    await tester.pumpAndSettle();
    await tap(tester, find.text('Panel'));
  }

  String? focusedKey() => FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<CommandButton>()
      ?.key
      ?.toString();

  Future<void> tabTo(WidgetTester tester, String key) async {
    for (var i = 0; i < 80; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      if (focusedKey()?.contains(key) ?? false) return;
    }
    fail('Tab never reached $key');
  }

  Future<void> shiftTab(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  /// Holds [key] through several repeats. Returns whether the app took each of
  /// them, so none was left for the text input.
  Future<List<bool>> hold(WidgetTester tester, LogicalKeyboardKey key) async {
    final taken = <bool>[];
    await tester.sendKeyDownEvent(key);
    await tester.pumpAndSettle();
    for (var i = 0; i < 8; i++) {
      taken.add(await tester.sendKeyRepeatEvent(key));
      await tester.pump(const Duration(milliseconds: 33));
    }
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
    return taken;
  }

  /// Ways to a - or + whose next press is its last: the number to start at,
  /// the button, and how the keyboard gets there.
  final limits = <String, (int, int, Future<void> Function(WidgetTester))>{
    'the lower limit, a Toggle above': (
      4,
      1,
      (tester) => tabTo(tester, 'panel-value-minus-v'),
    ),
    'the upper limit, back from Set': (
      60,
      63,
      (tester) async {
        await tap(tester, byKey('panel-value-field-v'));
        await tabTo(tester, 'panel-value-set-v');
        await shiftTab(tester);
        expect(focusedKey(), contains('panel-value-plus-v'));
      },
    ),
  };

  for (final MapEntry(key: name, value: (start, limit, reach))
      in limits.entries) {
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('a held ${key.keyLabel} that reaches $name moves the focus '
          'to the field and sends nothing', (tester) async {
        await open(tester, start);
        await reach(tester);
        await hold(tester, key);

        expect(inField(tester), isTrue);
        expect((text(tester), stored()), ('$limit', limit));
        expect(sent(), isEmpty);
      });
    }

    testWidgets('presses of Enter past $name stay in the field', (
      tester,
    ) async {
      await open(tester, start);
      await reach(tester);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      expect(inField(tester), isTrue);
      expect((text(tester), stored()), ('$limit', limit));
      expect(sent(), isEmpty);
    });
  }

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    testWidgets('the repeats of the ${key.keyLabel} that took the focus to the '
        'field are dropped until it is let go', (tester) async {
      await open(tester, 62);
      await tabTo(tester, 'panel-value-plus-v');

      expect(await hold(tester, key), everyElement(isTrue));
      expect(text(tester), '63');
      // A new press is an ordinary key of the field again.
      expect(await tester.sendKeyDownEvent(key), isFalse);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect((text(tester), stored()), ('63', 63));
      expect(sent(), isEmpty);
    });
  }

  testWidgets('after the limit, Escape brings back the number the field got '
      'the focus with', (tester) async {
    await open(tester, 62);
    await tabTo(tester, 'panel-value-plus-v');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect((text(tester), stored()), ('63', 63));
  });
}
