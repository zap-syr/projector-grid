import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/settings_rows.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  const help = 'Check for Updates in the Help menu works with this off.';
  const macHelp =
      'Check for Updates in the Projector Grid menu works with this off.';

  Future<ProviderContainer> pumpDialog(
    WidgetTester tester, {
    Size window = const Size(1000, 800),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const PreferencesDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(PreferencesDialog)),
    );
  }

  bool shown(WidgetTester tester) =>
      tester.widget<AppSwitch>(find.byType(AppSwitch)).value;

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('General has an Updates group under Appearance', (tester) async {
    await pumpDialog(tester);
    expect(find.text('UPDATES'), findsOneWidget);
    expect(find.text('Check for updates at startup'), findsOneWidget);
    expect(
      find.text(
        'Looks for a new version once per start. Nothing downloads until '
        'you ask.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('UPDATES')).dy,
      greaterThan(tester.getTopLeft(find.text('APPEARANCE')).dy),
    );
    // One row in the group, with the 52 px control slot.
    final row = find.ancestor(
      of: find.text('Check for updates at startup'),
      matching: find.byType(SettingsRow),
    );
    expect(tester.widget<SettingsRow>(row).controlWidth, 52);
  });

  testWidgets('the switch is on by default', (tester) async {
    await pumpDialog(tester);
    expect(shown(tester), isTrue);
  });

  testWidgets('Save writes the switch, Cancel drops it', (tester) async {
    final c = await pumpDialog(tester);
    expect(c.read(appSettingsProvider).checkForUpdatesAtStartup, isTrue);

    await tapMouse(tester, find.byType(AppSwitch));
    expect(shown(tester), isFalse);
    // Only the draft changed.
    expect(c.read(appSettingsProvider).checkForUpdatesAtStartup, isTrue);

    await tapMouse(tester, find.text('Cancel'));
    expect(find.byType(PreferencesDialog), findsNothing);
    expect(c.read(appSettingsProvider).checkForUpdatesAtStartup, isTrue);
  });

  testWidgets('Save persists the switch off', (tester) async {
    final c = await pumpDialog(tester);
    await tapMouse(tester, find.byType(AppSwitch));
    await tapMouse(tester, find.text('Save'));
    expect(find.byType(PreferencesDialog), findsNothing);
    expect(c.read(appSettingsProvider).checkForUpdatesAtStartup, isFalse);
  });

  testWidgets('the switch keeps its draft across tabs', (tester) async {
    await pumpDialog(tester);
    await tapMouse(tester, find.byType(AppSwitch));
    await tapMouse(tester, find.text('Alerts').first);
    await tapMouse(tester, find.text('General').first);
    expect(shown(tester), isFalse);
  });

  group('help line', () {
    testWidgets('names the Help menu on Windows', (tester) async {
      await pumpDialog(tester);
      expect(find.text(help), findsOneWidget);
      expect(find.text(macHelp), findsNothing);
    });

    testWidgets('names the Projector Grid menu on macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpDialog(tester);
      expect(find.text(macHelp), findsOneWidget);
      expect(find.text(help), findsNothing);
    });

    testWidgets('sits under the group in the description style', (
      tester,
    ) async {
      await pumpDialog(tester);
      final line = find.text(help);
      expect(
        tester.getTopLeft(line).dy,
        greaterThan(
          tester.getBottomLeft(find.text('Check for updates at startup')).dy,
        ),
      );
      final text = tester.widget<Text>(line);
      expect(
        text.style!.color,
        AppText.of(tester.element(line)).description.color,
      );
    });
  });

  for (final (name, theme) in [
    ('dark', AppTheme.darkTheme),
    ('light', AppTheme.lightTheme),
  ]) {
    testWidgets('General still fits 760 x 560 without scrolling ($name)', (
      tester,
    ) async {
      await pumpDialog(tester, theme: theme);
      // The full 760 x 560 dialog: the title bar spans its width.
      expect(tester.getSize(find.byType(DialogTitleBar)).width, 760);
      final scroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(PreferencesDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scroll.position.maxScrollExtent, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
