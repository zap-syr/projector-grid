import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/alert_sound_service.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/web_clients.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alert_delivery_providers.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/manage_groups_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_clear_probe.dart' show tabOnce;
import '../helpers/focus_ring_probe.dart';
import '../helpers/poll.dart';
import '../helpers/test_config_dir.dart';

class _RunningWeb extends WebServerNotifier {
  @override
  bool build() => true;
}

class _Sound implements AlertSoundService {
  int played = 0;

  @override
  Future<void> play({required bool critical}) async => played++;

  @override
  Future<void> dispose() async {}
}

/// An icon button found by its tooltip (the tooltip sits inside the button).
Finder _iconButton(String tooltip) => find.ancestor(
  of: find.byTooltip(tooltip),
  matching: find.byType(IconButton),
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('the dialog title bar close button', () {
    Future<void> openGroups(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const ManageGroupsDialog(),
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

    Finder close() => find.descendant(
      of: find.byType(DialogTitleBar),
      matching: find.byType(IconButton),
    );

    testWidgets('wears a 40 px circle ring on Tab, none after a click', (
      tester,
    ) async {
      await openGroups(tester);
      await expectRingedButton(
        tester,
        close(),
        radius: 20,
        face: const Size(40, 40),
      );
    }, variant: windows);

    testWidgets('Tab reaches it from the first control, Enter closes', (
      tester,
    ) async {
      await openGroups(tester);
      final newGroup = find.widgetWithText(FilledButton, 'New group');
      expect(await tabOnto(tester, newGroup), isTrue);
      await tabOnce(tester, shift: true);
      // Shift+Tab goes back to where Tab came from: the cross.
      expect(hasFocusInside(tester, close()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ManageGroupsDialog), findsNothing);
    }, variant: windows);

    testWidgets('a disabled cross takes no focus and shows no ring', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: DialogTitleBar(
                icon: Icons.settings,
                title: 'Busy',
                closeEnabled: false,
              ),
            ),
          ),
        ),
      );
      expect(tester.widget<IconButton>(close()).onPressed, isNull);
      expect(await tabOnto(tester, close(), limit: 3), isFalse);
      expect(shownRingCount(tester), 0);
    }, variant: windows);

    testWidgets('New group in Manage Groups is a 32 px pill ring', (
      tester,
    ) async {
      await openGroups(tester);
      await expectRingedButton(
        tester,
        find.widgetWithText(FilledButton, 'New group'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);
  });

  group('Preferences', () {
    late _Sound sound;

    Future<ProviderContainer> pumpPrefs(
      WidgetTester tester, {
      bool running = false,
    }) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      sound = _Sound();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
            alertSoundServiceProvider.overrideWithValue(sound),
            if (running) webServerProvider.overrideWith(_RunningWeb.new),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: PreferencesDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(PreferencesDialog)),
      );
    }

    Future<void> openSection(WidgetTester tester, String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    testWidgets('Cancel and Save wear the pill ring', (tester) async {
      await pumpPrefs(tester);
      await expectRingedButton(
        tester,
        find.widgetWithText(TextButton, 'Cancel'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await expectRingedButton(
        tester,
        find.widgetWithText(FilledButton, 'Save'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);

    testWidgets('the title bar close button is a 40 px circle', (tester) async {
      await pumpPrefs(tester);
      await expectRingedButton(
        tester,
        find.descendant(
          of: find.byType(DialogTitleBar),
          matching: find.byType(IconButton),
        ),
        radius: 20,
        face: const Size(40, 40),
      );
    }, variant: windows);

    testWidgets('Play sample is a 40 px circle; Enter and Space press once', (
      tester,
    ) async {
      await pumpPrefs(tester);
      await openSection(tester, 'Alerts');
      final play = _iconButton('Play sample');
      await expectRingedButton(
        tester,
        play,
        radius: 20,
        face: const Size(40, 40),
        stationary: false,
      );
      expect(sound.played, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sound.played, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(sound.played, 2);
    }, variant: windows);

    testWidgets('Sign out all is a 28 px pill (compact density)', (
      tester,
    ) async {
      await pumpPrefs(tester, running: true);
      await openSection(tester, 'Web Access');
      final signOutAll = find.widgetWithText(OutlinedButton, 'Sign out all');
      await expectRingedButton(
        tester,
        signOutAll,
        radius: 14,
        height: 28,
        stationary: false,
      );
    }, variant: windows);

    testWidgets('a client row signs out with a 34 x 32 px pill', (
      tester,
    ) async {
      final c = await pumpPrefs(tester, running: true);
      c.read(webClientsProvider.notifier).set([
        WebClient(
          id: 't1',
          ip: '10.0.0.31',
          role: WebRole.viewer,
          pages: 1,
          lastSeen: DateTime(2026),
        ),
      ]);
      await openSection(tester, 'Web Access');
      await expectRingedButton(
        tester,
        _iconButton('Sign out 10.0.0.31'),
        radius: 16,
        face: const Size(34, 32),
        stationary: false,
      );
    }, variant: windows);

    testWidgets('Copy on the link field is a 28 px circle', (tester) async {
      await pumpPrefs(tester, running: true);
      // The machine's own addresses come from the OS, outside the test clock:
      // ask the OS the same question, then wait for the dialog to show it.
      final interfaces = await tester.runAsync(
        () => NetworkInterface.list(
          includeLoopback: false,
          includeLinkLocal: false,
          type: InternetAddressType.IPv4,
        ),
      );
      if (interfaces!.every((i) => i.addresses.isEmpty)) {
        markTestSkipped('this machine has no network address to link to');
        return;
      }
      await openSection(tester, 'Web Access');
      final copy = _iconButton('Copy');
      await pollUntilPumped(
        tester,
        () => copy.evaluate().isNotEmpty,
        reason: 'the Copy button of the link field to show',
      );
      await expectRingedButton(
        tester,
        copy,
        radius: 14,
        face: const Size(28, 28),
        stationary: false,
      );
    }, variant: windows);
  });

  group('StepButton', () {
    Future<List<int>> pumpSteps(WidgetTester tester) async {
      final steps = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 24,
                children: [
                  StepButton.minus(onStep: steps.add),
                  StepButton.plus(onStep: steps.add),
                ],
              ),
            ),
          ),
        ),
      );
      return steps;
    }

    testWidgets('both wear a 32 px circle ring of radius 16', (tester) async {
      await pumpSteps(tester);
      final buttons = find.byType(IconButton);
      expect(buttons, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        await expectRingedButton(
          tester,
          buttons.at(i),
          radius: 16,
          face: const Size(32, 32),
        );
      }
    }, variant: windows);

    testWidgets('Enter and Space step once each', (tester) async {
      final steps = await pumpSteps(tester);
      expect(await tabOnto(tester, find.byType(IconButton).first), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(steps, [1]);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(steps, [1, 1]);
    }, variant: windows);

    testWidgets('a disabled step button takes no focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(child: StepButton.minus(onStep: null)),
          ),
        ),
      );
      expect(await tabOnto(tester, find.byType(IconButton), limit: 3), isFalse);
      expect(shownRingCount(tester), 0);
    }, variant: windows);
  });
}
