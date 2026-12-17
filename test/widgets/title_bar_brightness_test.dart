import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/app/app.dart';
import 'package:projector_grid/core/window/title_bar_appearance.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/screens/main_workspace_screen.dart';

import '../helpers/app_harness.dart' show windowManagerChannel;
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// Pumps the app with the window channel mocked; returns the brightness
/// values (`light` / `dark`) sent through `setBrightness`, in order.
Future<List<String>> _pump(
  WidgetTester tester, {
  required TargetPlatform platform,
  required Brightness system,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.platformDispatcher.platformBrightnessTestValue = system;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    windowManagerChannel,
    (call) async {
      if (call.method == 'setBrightness') {
        calls.add((call.arguments as Map)['brightness'] as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowManagerChannel,
      null,
    ),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: const MyApp(),
    ),
  );
  await tester.pumpAndSettle();
  return calls;
}

AppSettingsNotifier _settings(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MainWorkspaceScreen)))
        .read(appSettingsProvider.notifier);

void main() {
  useTempConfigDir();

  test('title bar brightness follows the app theme', () {
    for (final platform in Brightness.values) {
      expect(
        titleBarBrightness(ThemeMode.light, platform),
        Brightness.light,
        reason: 'Light with system $platform',
      );
      expect(
        titleBarBrightness(ThemeMode.dark, platform),
        Brightness.dark,
        reason: 'Dark with system $platform',
      );
      expect(
        titleBarBrightness(ThemeMode.system, platform),
        platform,
        reason: 'System with system $platform',
      );
    }
  });

  testWidgets('macOS: switching the theme sets the title bar brightness', (
    tester,
  ) async {
    final calls = await _pump(
      tester,
      platform: TargetPlatform.macOS,
      system: Brightness.light,
    );
    // The default theme is Dark, over a light system.
    expect(calls, ['dark']);

    _settings(tester).setThemeMode(ThemeMode.light);
    await tester.pumpAndSettle();
    expect(calls, ['dark', 'light']);
  });

  testWidgets('macOS: system theme follows the platform brightness change', (
    tester,
  ) async {
    final calls = await _pump(
      tester,
      platform: TargetPlatform.macOS,
      system: Brightness.light,
    );
    _settings(tester).setThemeMode(ThemeMode.system);
    await tester.pumpAndSettle();
    expect(calls, ['dark', 'light']);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(calls, ['dark', 'light', 'dark']);
  });

  testWidgets('Windows: the title bar brightness is never set', (tester) async {
    final calls = await _pump(
      tester,
      platform: TargetPlatform.windows,
      system: Brightness.light,
    );
    _settings(tester).setThemeMode(ThemeMode.light);
    await tester.pumpAndSettle();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });

  testWidgets('no repeat call when the brightness does not change', (
    tester,
  ) async {
    final calls = await _pump(
      tester,
      platform: TargetPlatform.macOS,
      system: Brightness.light,
    );
    _settings(tester).setThemeMode(ThemeMode.light);
    await tester.pumpAndSettle();
    expect(calls, ['dark', 'light']);

    // Light -> System over a light system, then a platform change that
    // leaves it light: still the same effective brightness.
    _settings(tester).setThemeMode(ThemeMode.system);
    await tester.pumpAndSettle();
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(calls, ['dark', 'light']);
  });
}
