import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/about_dialog.dart';

import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  final opened = <String>[];

  setUp(() {
    opened.clear();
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
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          deviceSetupAccountProvider.overrideWithValue(
            setupAccount ? fakeDeviceSetupAccount : null,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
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
      'github.com/zap-syr',
      'GitHub issues',
      'gumroad.com',
    ]) {
      await tester.tap(find.text(hint));
      await tester.pump();
    }
    expect(opened, [
      'https://github.com/zap-syr/projector-grid/releases/tag/v1.4.2',
      'https://github.com/zap-syr/projector-grid',
      'https://github.com/zap-syr/projector-grid/issues/new',
      'https://projectorhub.gumroad.com/l/projectorgrid',
    ]);
  });

  testWidgets('row labels are not links', (tester) async {
    await pumpAbout(tester);
    await tester.tap(find.text('Project page'), warnIfMissed: false);
    await tester.pump();
    expect(opened, isEmpty);
  });

  testWidgets('the chevron opens the license page', (tester) async {
    await pumpAbout(tester);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.byType(AppAboutDialog), findsNothing);
    expect(opened, isEmpty);
  });
}
