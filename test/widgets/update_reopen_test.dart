import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/status_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

/// The status bar entry after a failed install: the dialog opens on what the
/// downloaded file allows, never on the error card first.
void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeUpdateService service;
  late FakeUpdateInstaller installer;

  /// The bar with the update found, downloaded, and the install refused.
  Future<ProviderContainer> pumpFailedInstall(WidgetTester tester) async {
    service = FakeUpdateService()..existing = '/updates/2.2.0/Setup.exe';
    installer = FakeUpdateInstaller()..result = const InstallDeclined();
    tester.view.physicalSize = const Size(1600, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ...updateBaseOverrides(service, installer: installer),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Column(
              children: [
                StatusBar(),
                Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.byType(StatusBar)));
    final notifier = c.read(updateProvider.notifier);
    await notifier.checkNow();
    notifier.requestInstall();
    await notifier.startInstaller();
    await tester.pump();
    expect(c.read(updateProvider).phase, UpdatePhase.error);
    return c;
  }

  /// Clicks the entry and pumps frame by frame; the error card must not show
  /// in any of them.
  Future<void> clickEntry(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey('status-update')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Could not install 2.2.0'), findsNothing);
      expect(
        find.text('Windows did not allow the installer to run.'),
        findsNothing,
      );
    }
  }

  testWidgets('a verified file: the dialog opens on Ready, no error frame', (
    tester,
  ) async {
    final c = await pumpFailedInstall(tester);
    await clickEntry(tester);
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(c.read(updateProvider).phase, UpdatePhase.ready);
    expect(find.text('Ready to install 2.2.0'), findsOneWidget);
    final install = find.widgetWithText(FilledButton, 'Install and Restart');
    expect(
      tester.widget<FilledButton>(install.hitTestable()).onPressed,
      isNotNull,
    );
  });

  testWidgets('a file that is gone: the dialog opens on Available', (
    tester,
  ) async {
    final c = await pumpFailedInstall(tester);
    service.existing = null;
    await clickEntry(tester);
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(c.read(updateProvider).phase, UpdatePhase.available);
    expect(find.text('Projector Grid 2.2.0 is available'), findsOneWidget);
    expect(find.text('Download and Install'), findsWidgets);
  });

  testWidgets('a failed download opens the error card, nothing is reopened', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = FakeUpdateNotifier(
      UpdateState(
        phase: UpdatePhase.error,
        currentVersion: fakeAppVersion,
        offer: fakeOffer(),
        failure: const UpdateFailure(
          UpdateStage.download,
          UpdateFailureReason.checksumMismatch,
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ...updateBaseOverrides(FakeUpdateService()),
          updateProvider.overrideWith(() => notifier),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Column(
              children: [
                StatusBar(),
                Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('status-update')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Could not download 2.2.0'), findsOneWidget);
    expect(notifier.calls, isEmpty);
  });
}
