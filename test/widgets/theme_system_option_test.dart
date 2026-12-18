import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/settings_rows.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// Rects measured on the base (`b5fbe43`, a two tab Theme strip in a 240 px
/// slot) with the app fonts, per window size.
class _Base {
  const _Base({
    required this.group1,
    required this.row1,
    required this.intervalLabel,
    required this.intervalField,
    required this.group2,
    required this.row2,
    required this.themeLabel,
    required this.stripRight,
    required this.stripTop,
    required this.stripWidth,
    required this.save,
    required this.cancel,
  });

  final Rect group1;
  final Rect row1;
  final Rect intervalLabel;
  final Rect intervalField;
  final Rect group2;
  final Rect row2;
  final Rect themeLabel;
  final double stripRight;
  final double stripTop;
  final double stripWidth;
  final Rect save;
  final Rect cancel;
}

const _base800 = _Base(
  group1: Rect.fromLTWH(260, 153, 476, 77),
  row1: Rect.fromLTWH(261, 176, 474, 53),
  intervalLabel: Rect.fromLTWH(277, 184, 105.82421875, 20),
  intervalField: Rect.fromLTWH(653.2660155296326, 192.5, 44, 20),
  group2: Rect.fromLTWH(260, 250, 476, 80),
  row2: Rect.fromLTWH(261, 273, 474, 56),
  themeLabel: Rect.fromLTWH(277, 291, 47.693359375, 20),
  stripRight: 544.9919509887695 + 174.00804901123047,
  stripTop: 281,
  stripWidth: 174.00804901123047,
  save: Rect.fromLTWH(686.8216781616211, 538, 33.178321838378906, 20),
  cancel: Rect.fromLTWH(595.7509765625, 538, 47.070701599121094, 20),
);

const _base1280 = _Base(
  group1: Rect.fromLTWH(480, 249, 516, 77),
  row1: Rect.fromLTWH(481, 272, 514, 53),
  intervalLabel: Rect.fromLTWH(497, 280, 105.82421875, 20),
  intervalField: Rect.fromLTWH(913.2660155296326, 288.5, 44, 20),
  group2: Rect.fromLTWH(480, 346, 516, 80),
  row2: Rect.fromLTWH(481, 369, 514, 56),
  themeLabel: Rect.fromLTWH(497, 387, 47.693359375, 20),
  stripRight: 804.9919509887695 + 174.00804901123047,
  stripTop: 377,
  stripWidth: 174.00804901123047,
  save: Rect.fromLTWH(946.8216781616211, 642, 33.178321838378906, 20),
  cancel: Rect.fromLTWH(855.7509765625, 642, 47.070701599121094, 20),
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);

  Finder themeStrip() => find.byType(SegmentedTabs<ThemeMode>);
  Finder themeRow() =>
      find.ancestor(of: themeStrip(), matching: find.byType(SettingsRow));

  Future<void> pumpPreferences(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const PreferencesDialog(),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> tapSystem(WidgetTester tester) async {
    await tester.tap(
      find.descendant(of: themeStrip(), matching: find.text('System')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  void expectRect(Rect actual, Rect expected, String what) {
    for (final (name, a, e) in [
      ('left', actual.left, expected.left),
      ('top', actual.top, expected.top),
      ('width', actual.width, expected.width),
      ('height', actual.height, expected.height),
    ]) {
      expect(a, closeTo(e, 0.01), reason: '$what $name');
    }
  }

  group('Theme strip', () {
    testWidgets('offers Light, Dark, System with the monitor icon', (
      tester,
    ) async {
      await pumpPreferences(tester, const Size(800, 600));

      final strip = tester.widget<SegmentedTabs<ThemeMode>>(themeStrip());
      expect(
        [for (final t in strip.tabs) t.value],
        [ThemeMode.light, ThemeMode.dark, ThemeMode.system],
      );
      expect(
        [for (final t in strip.tabs) t.label],
        ['Light', 'Dark', 'System'],
      );
      expect(strip.tabs.last.icon, Icons.monitor);
      expect(
        find.descendant(of: themeStrip(), matching: find.byIcon(Icons.monitor)),
        findsOneWidget,
      );
      // Order on screen follows the list.
      final xs = [
        for (final l in const ['Light', 'Dark', 'System'])
          tester
              .getTopLeft(
                find.descendant(of: themeStrip(), matching: find.text(l)),
              )
              .dx,
      ];
      expect(xs[0], lessThan(xs[1]));
      expect(xs[1], lessThan(xs[2]));
    });

    testWidgets('has no hint under Theme and no tooltip', (tester) async {
      await pumpPreferences(tester, const Size(800, 600));

      expect(tester.widget<SettingsRow>(themeRow()).hint, isNull);
      expect(
        find.descendant(of: themeRow(), matching: find.byType(Tooltip)),
        findsNothing,
      );
      expect(
        find.descendant(of: themeRow(), matching: find.byType(CustomTooltip)),
        findsNothing,
      );
      // The row is the label and the strip only: the 56 px of the base.
      expect(tester.getSize(themeRow()).height, closeTo(56, 0.01));
    });

    for (final (size, base) in [
      (const Size(800, 600), _base800),
      (const Size(1280, 800), _base1280),
    ]) {
      testWidgets('only the strip grows, to the left: nothing else moves at '
          '${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
        await pumpPreferences(tester, size);
        Rect rect(Finder f) => tester.getRect(f.first);

        final groups = find.byType(SettingsGroup);
        // Monitoring, Appearance, then Updates under them.
        expect(groups, findsNWidgets(3));
        expectRect(rect(groups.at(0)), base.group1, 'monitoring group');
        expectRect(rect(groups.at(1)), base.group2, 'appearance group');
        final rows = find.byType(SettingsRow);
        expectRect(rect(rows.at(0)), base.row1, 'interval row');
        expectRect(rect(rows.at(1)), base.row2, 'theme row');
        expectRect(
          rect(find.text('Update interval')),
          base.intervalLabel,
          'interval label',
        );
        expectRect(
          rect(find.byType(TextField)),
          base.intervalField,
          'interval field',
        );
        expectRect(rect(find.text('Theme')), base.themeLabel, 'theme label');
        expectRect(rect(find.text('Save')), base.save, 'Save');
        expectRect(rect(find.text('Cancel')), base.cancel, 'Cancel');

        // The strip keeps its right edge and top, gains the System tab's
        // width on the left, and stays clear of the label.
        final strip = rect(themeStrip());
        expect(strip.right, closeTo(base.stripRight, 0.01));
        expect(strip.top, closeTo(base.stripTop, 0.01));
        expect(strip.width - base.stripWidth, closeTo(102.56, 0.1));
        expect(strip.width, lessThanOrEqualTo(280));
        expect(strip.left, greaterThan(rect(find.text('Theme')).right));
      });
    }

    testWidgets('selecting a tab moves no tab', (tester) async {
      await pumpPreferences(tester, const Size(800, 600));
      // The tab faces, not their labels: a label is centred in its face and
      // changes weight on selection.
      List<Rect> faces() => [
        for (final ink
            in find
                .descendant(of: themeStrip(), matching: find.byType(InkWell))
                .evaluate())
          tester.getRect(find.byWidget(ink.widget)),
      ];
      final before = faces();
      expect(before, hasLength(3));
      await tapSystem(tester);
      final after = faces();
      for (var i = 0; i < 3; i++) {
        expectRect(after[i], before[i], 'tab $i');
      }
    });
  });

  group('Theme strip at a large text scale', () {
    // Windows hands the app its Text size setting (100 to 225 %) unclamped.
    // The labelled strip is 276.6 px at 1.0 and needs the 340 px slot to
    // about 1.5; beyond that it steps down to icons with a tooltip each.
    const slot = 340.0;
    for (final (scale, labelled) in const [
      (1.0, true),
      (1.1, true),
      (1.25, true),
      (1.5, true),
      (1.75, false),
      (2.0, false),
      (2.25, false),
    ]) {
      testWidgets('scale $scale shows ${labelled ? 'labels' : 'icons'}', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpPreferences(tester, const Size(800, 600));

        // Nothing overflows: a RenderFlex overflow is a framework error.
        expect(tester.takeException(), isNull);

        final strip = tester.getRect(themeStrip());
        final row = tester.getRect(find.byType(SettingsRow).at(1));
        // The strip sits at the slot's right edge, inside the slot, clear of
        // the label.
        expect(strip.right, closeTo(row.right - 16, 0.01));
        expect(strip.width, lessThanOrEqualTo(slot));
        expect(strip.height, 40);
        expect(
          strip.left,
          greaterThanOrEqualTo(tester.getRect(find.text('Theme')).right),
        );

        // The step follows the measured labelled width, and says so.
        final measured = SegmentedTabs.widthOf(
          tester.element(themeStrip()),
          const ['Light', 'Dark', 'System'],
          icons: true,
        );
        expect(measured <= slot, labelled, reason: 'measured $measured');

        final inStrip = find.descendant(
          of: themeStrip(),
          matching: find.byType(Text),
        );
        final tips = find.descendant(
          of: themeStrip(),
          matching: find.byType(CustomTooltip),
        );
        if (labelled) {
          expect(strip.width, closeTo(measured, 0.5));
          for (final l in const ['Light', 'Dark', 'System']) {
            expect(
              find.descendant(of: themeStrip(), matching: find.text(l)),
              findsOneWidget,
            );
          }
          expect(tips, findsNothing);
        } else {
          expect(inStrip, findsNothing);
          expect(
            [
              for (final e in tips.evaluate())
                (e.widget as CustomTooltip).message,
            ],
            ['Light', 'Dark', 'System'],
          );
          for (final i in const [
            Icons.light_mode,
            Icons.dark_mode,
            Icons.monitor,
          ]) {
            expect(
              find.descendant(of: themeStrip(), matching: find.byIcon(i)),
              findsOneWidget,
            );
          }
          // Each tab is its icon in the same padding as a labelled tab.
          expect(strip.width, closeTo(140, 0.01));
        }
        // The label stays one line in its room (it never breaks mid-word),
        // so the row is its 56 px, or the label's own height plus padding
        // once the label's line is taller than the strip.
        final label = tester.getRect(find.text('Theme'));
        expect(
          label.height,
          lessThanOrEqualTo(20 * scale + 0.5),
          reason: 'one line',
        );
        expect(
          tester.getSize(find.byType(SettingsRow).at(1)).height,
          closeTo(label.height + 16 > 56 ? label.height + 16 : 56, 0.5),
        );
      });
    }

    testWidgets('a tooltip tab still selects and saves System', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPreferences(tester, const Size(800, 600));
      await tester.tap(
        find.descendant(of: themeStrip(), matching: find.byIcon(Icons.monitor)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<SegmentedTabs<ThemeMode>>(themeStrip()).selected,
        ThemeMode.system,
      );
    });
  });

  group('System theme is stored', () {
    testWidgets('tap System, Save: ThemeMode.system is stored and reloads', (
      tester,
    ) async {
      await pumpPreferences(tester, const Size(800, 600));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PreferencesDialog)),
      );
      expect(container.read(appSettingsProvider).themeMode, ThemeMode.dark);

      await tapSystem(tester);
      // Nothing is stored before Save.
      expect(container.read(appSettingsProvider).themeMode, ThemeMode.dark);

      await tester.tap(find.text('Save'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(PreferencesDialog), findsNothing);

      expect(container.read(appSettingsProvider).themeMode, ThemeMode.system);
      final saved = jsonDecode(
        File('${configDir().path}/app_settings.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(saved['themeMode'], 'system');

      final fresh = ProviderContainer();
      addTearDown(fresh.dispose);
      expect(fresh.read(appSettingsProvider).themeMode, ThemeMode.system);
    });

    test('a new install defaults to Dark', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(appSettingsProvider).themeMode, ThemeMode.dark);
      expect(const AppSettings().themeMode, ThemeMode.dark);
    });
  });

  group('the app follows the platform brightness', () {
    ThemeData appTheme(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Scaffold).first));

    testWidgets('System tracks light, dark and a live switch', (tester) async {
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await pumpApp(tester, FakeProtocolService());

      // Dark is the default and ignores the platform.
      expect(appTheme(tester).brightness, Brightness.dark);

      appContainer(tester)
          .read(appSettingsProvider.notifier)
          .setThemeMode(ThemeMode.system);
      await tester.pumpAndSettle();
      expect(appTheme(tester).brightness, Brightness.light);
      expect(
        appTheme(tester).colorScheme.surface,
        AppTheme.lightTheme.colorScheme.surface,
      );

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(appTheme(tester).brightness, Brightness.dark);
      expect(
        appTheme(tester).colorScheme.surface,
        AppTheme.darkTheme.colorScheme.surface,
      );

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(appTheme(tester).brightness, Brightness.light);
    });

    testWidgets('Light and Dark ignore the platform', (tester) async {
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await pumpApp(tester, FakeProtocolService());
      final notifier = appContainer(tester).read(appSettingsProvider.notifier);

      notifier.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();
      expect(appTheme(tester).brightness, Brightness.light);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      notifier.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(appTheme(tester).brightness, Brightness.dark);
    });
  });
}
