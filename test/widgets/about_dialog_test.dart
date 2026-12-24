import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/about_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_icon.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

void main() {
  useTempConfigDir();
  // The rows are checked for their real width.
  setUpAll(loadAppFonts);
  final opened = <String>[];
  var updateService = FakeUpdateService();

  setUp(() {
    opened.clear();
    updateService = FakeUpdateService();
    debugOpenInBrowserOverride = opened.add;
    PackageInfo.setMockInitialValues(
      appName: 'Projector Grid',
      packageName: 'projector_grid',
      version: '1.4.2',
      buildNumber: '11',
      buildSignature: '',
    );
  });
  tearDown(() => debugOpenInBrowserOverride = null);

  /// Opens About from a button, as the menus do, in the minimum window.
  /// [setupAccount] false is a build without the device setup values.
  Future<void> pumpAbout(
    WidgetTester tester, {
    bool setupAccount = true,
    Size window = const Size(800, 600),
    ThemeData? theme,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...updateBaseOverrides(updateService),
          deviceSetupAccountProvider.overrideWithValue(
            setupAccount ? fakeDeviceSetupAccount : null,
          ),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AppAboutDialog(),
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
  }

  testWidgets('shows version and build, lays out at 800x600', (tester) async {
    await pumpAbout(tester);
    expect(find.text('Projector Grid'), findsOneWidget);
    expect(find.text('Version 1.4.2 (build 11)'), findsOneWidget);
    expect(find.text("What's new in 1.4.2"), findsOneWidget);
    expect(find.text('© 2025–2026 Aleksei Vlasov'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('about shows the device setup note only when the account is '
      'missing', (tester) async {
    const note = 'Network setup of new projectors: unavailable in this build';
    await pumpAbout(tester);
    expect(find.byKey(const ValueKey('about-device-setup-note')), findsNothing);
    expect(find.text(note), findsNothing);
    // The rows keep their place without the note.
    final withAccount = tester.getTopLeft(find.text('Project page'));

    await tester.pumpWidget(const SizedBox());
    await pumpAbout(tester, setupAccount: false);
    final noteFinder = find.byKey(const ValueKey('about-device-setup-note'));
    expect(noteFinder, findsOneWidget);
    expect(find.text(note), findsOneWidget);
    expect(tester.widget<Text>(noteFinder).textAlign, TextAlign.center);
    expect(
      tester.widget<Text>(noteFinder).style!.color,
      AppText.of(tester.element(noteFinder)).description.color,
    );
    // One line under Made by, above the links.
    expect(
      tester.getTopLeft(noteFinder).dy,
      greaterThan(tester.getBottomLeft(find.textContaining('Made by')).dy),
    );
    expect(
      tester.getBottomLeft(noteFinder).dy,
      lessThan(tester.getTopLeft(find.text('Project page')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Project page')).dy,
      greaterThan(withAccount.dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('each external link opens its page from the hint', (
    tester,
  ) async {
    await pumpAbout(tester);
    for (final hint in [
      'Release notes',
      'projectorgrid.com',
      'github.com/zap-syr',
      'GitHub issues',
      'gumroad.com',
    ]) {
      // The last rows are under the fold of the 800 x 600 window.
      await tester.ensureVisible(find.text(hint));
      await tester.pump();
      await tester.tap(find.text(hint));
      await tester.pump();
    }
    expect(opened, [
      'https://github.com/zap-syr/projector-grid/releases/tag/v1.4.2',
      'https://projectorgrid.com/docs/',
      'https://github.com/zap-syr/projector-grid',
      'https://github.com/zap-syr/projector-grid/issues/new',
      'https://projectorhub.gumroad.com/l/projectorgrid',
    ]);
  });

  for (final textScale in [1.0, 1.5]) {
    testWidgets('Documentation sits next to Project page at 800 x 600, text '
        'scale $textScale', (tester) async {
      await pumpAbout(tester, textScale: textScale);
      expect(tester.takeException(), isNull);
      final hint = find.text('projectorgrid.com');
      await tester.ensureVisible(hint);
      await tester.pump();
      expect(
        tester.getCenter(find.text('Documentation')).dy,
        tester.getCenter(hint).dy,
      );
      // One row of 44 and its divider.
      expect(
        tester.getCenter(find.text('Project page')).dy -
            tester.getCenter(hint).dy,
        45,
      );
      await tester.tap(hint, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(opened, ['https://projectorgrid.com/docs/']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('row labels are not links', (tester) async {
    await pumpAbout(tester);
    await tester.tap(find.text('Project page'), warnIfMissed: false);
    await tester.pump();
    expect(opened, isEmpty);
  });

  testWidgets('the app icon keeps its shadow', (tester) async {
    await pumpAbout(tester);
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(AppIcon),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((box.decoration as BoxDecoration).boxShadow, hasLength(1));
    expect(tester.getSize(find.byType(AppIcon)), const Size(80, 80));
  });

  testWidgets('Check for Updates is the first row', (tester) async {
    await pumpAbout(tester);
    final check = tester.getTopLeft(find.text('Check for Updates'));
    for (final label in [
      "What's new in 1.4.2",
      'Documentation',
      'Project page',
      'Report a bug',
      'Third-party licenses',
      'Support the project',
    ]) {
      expect(
        check.dy,
        lessThan(tester.getTopLeft(find.text(label)).dy),
        reason: label,
      );
    }
    // An in-app row: a chevron and no hint.
    expect(find.byIcon(Icons.system_update_alt), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(2));
  });

  testWidgets('Check for Updates closes About and opens the update dialog '
      'checking', (tester) async {
    // The check stays under way.
    updateService.onFetch = () => Completer<ReleaseInfo>().future;
    await pumpAbout(tester);
    await tester.tap(
      find.byIcon(Icons.chevron_right).first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AppAboutDialog), findsNothing);
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(find.text('Checking for updates'), findsOneWidget);
    expect(updateService.fetchCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 800 x 600 the body overflows and shows a thumb on its '
      'viewport', (tester) async {
    // The desktop scrollbar: the test default's would not paint a thumb.
    await pumpAbout(tester, theme: windowsTheme(Brightness.dark));
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(AppAboutDialog),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    final bar = find.byType(AppScrollbar);
    expect(bar, findsOneWidget);
    final thumb = paintedThumbRect(tester, bar);
    expect(thumb, isNotNull, reason: 'the thumb rests on the body');
    // Exactly the body's viewport: under the title bar, above the footer
    // line, at the dialog's right edge.
    final viewport = tester.getRect(
      find.descendant(of: bar, matching: find.byType(SingleChildScrollView)),
    );
    expect(thumb!.top, greaterThanOrEqualTo(viewport.top));
    expect(thumb.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(thumb.right, lessThanOrEqualTo(viewport.right));
    expect(thumb.left, greaterThan(viewport.right - 12));
    expect(tester.state<ScrollFadeState>(find.byType(ScrollFade)).faded, (
      top: false,
      bottom: true,
    ));
  });

  testWidgets('the body does not scroll in a tall window', (tester) async {
    await pumpAbout(tester, window: const Size(1200, 900));
    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(AppAboutDialog),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('the chevron opens the license page', (tester) async {
    await pumpAbout(tester);
    // Under the fold of the 800 x 600 window.
    final chevron = find.byIcon(Icons.chevron_right).last;
    await tester.ensureVisible(chevron);
    await tester.pump();
    await tester.tap(chevron);
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.byType(AppAboutDialog), findsNothing);
    expect(opened, isEmpty);
  });
}
