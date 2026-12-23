import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/screens/main_workspace_screen.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _quitChannel = MethodChannel('projector_grid/quit');

/// Unsaved changes opened by the native close button or the macOS quit: those
/// clicks are not Flutter pointer presses, so the ring must still be hidden.
void main() {
  useTempConfigDir();

  /// A dirty project, after a key press somewhere in the app.
  Future<List<String>> pumpDirtyAfterKey(WidgetTester tester) async {
    // The native menu bar the app builds on macOS talks to this channel.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter/menu'),
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter/menu'),
        null,
      ),
    );
    final calls = await pumpApp(tester, FakeProtocolService());
    appContainer(tester).read(workspaceProvider.notifier).setNodes([node('1')]);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    return calls;
  }

  // Scoped to the Unsaved changes dialog: Preferences has buttons of its own.
  Finder unsaved() => find.ancestor(
    of: find.text('Unsaved changes'),
    matching: find.byType(Dialog),
  );

  Finder save() => find.descendant(
    of: unsaved(),
    matching: find.widgetWithText(FilledButton, 'Save'),
  );

  Finder cancel() => find.descendant(
    of: unsaved(),
    matching: find.widgetWithText(TextButton, 'Cancel'),
  );

  /// How many rings paint right now, anywhere in the tree.
  int shownRings(WidgetTester tester) {
    var n = 0;
    for (final e in find.byType(FocusRing).evaluate()) {
      final paint = find
          .descendant(
            of: find.byWidget(e.widget),
            matching: find.byType(CustomPaint),
          )
          .first;
      if (tester.widget<CustomPaint>(paint).foregroundPainter != null) n++;
    }
    return n;
  }

  bool saveRing(WidgetTester tester) => shownFocusRing(tester, save()) != null;

  // This question has no Escape answer (a modal barrier that does not
  // dismiss): Cancel is how it closes.
  Future<void> cancelClosesDialog(WidgetTester tester) async {
    await passPressGuard(tester);
    await tester.tap(cancel());
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsNothing);
  }

  group('window close', () {
    testWidgets('opens Unsaved changes with Save focused and no ring', (
      tester,
    ) async {
      final calls = await pumpDirtyAfterKey(tester);
      await sendWindowEvent(tester, 'close');

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(hasFocusInside(tester, save()), isTrue);
      expect(saveRing(tester), isFalse);

      // A key that does not move the focus: the ring comes back on Save.
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(saveRing(tester), isTrue, reason: 'a key shows the ring again');
      await cancelClosesDialog(tester);
      expect(calls, isNot(contains('destroy')));
    });

    testWidgets('Tab after the hidden close moves one ring Save to Cancel', (
      tester,
    ) async {
      await pumpDirtyAfterKey(tester);
      await sendWindowEvent(tester, 'close');
      expect(shownRings(tester), 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(hasFocusInside(tester, cancel()), isTrue);
      expect(shownFocusRing(tester, cancel()), isNotNull);
      expect(shownRings(tester), 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(shownRings(tester), 1, reason: 'one ring at a time');
    });

    testWidgets('closing over Preferences hides every ring until a key', (
      tester,
    ) async {
      await pumpDirtyAfterKey(tester);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(MainWorkspaceScreen)),
          builder: (_) => const PreferencesDialog(),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 40 && shownRings(tester) == 0; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(shownRings(tester), greaterThan(0), reason: 'a ring was shown');

      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(shownRings(tester), 0);
      expect(hasFocusInside(tester, save()), isTrue);

      await passPressGuard(tester);
      await tester.tap(cancel());
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsNothing);
      expect(find.byType(PreferencesDialog), findsOneWidget);
      expect(shownRings(tester), 0, reason: 'hidden until the next key');

      for (var i = 0; i < 40 && shownRings(tester) == 0; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(shownRings(tester), greaterThan(0));
    });

    testWidgets('after Cancel one Tab shows a ring in the workspace', (
      tester,
    ) async {
      await pumpDirtyAfterKey(tester);
      await sendWindowEvent(tester, 'close');
      await passPressGuard(tester);
      await tester.tap(cancel());
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsNothing);
      expect(FocusRing.keyboardDriven, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusRing.keyboardDriven, isTrue);
      expect(shownRings(tester), greaterThan(0));
    });

    testWidgets('with Alt held (Alt+F4) the ring shows on Save', (
      tester,
    ) async {
      await pumpDirtyAfterKey(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft));
      await sendWindowEvent(tester, 'close');

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(hasFocusInside(tester, save()), isTrue);
      expect(saveRing(tester), isTrue);
    });
  });

  group('macOS quit channel', () {
    Future<void> quit(WidgetTester tester) async {
      // The reply comes after the question is answered: do not await it.
      unawaited(
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          _quitChannel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('confirmQuit'),
          ),
          (_) {},
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('opens Unsaved changes with no ring', (tester) async {
      await pumpDirtyAfterKey(tester);
      await quit(tester);

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(hasFocusInside(tester, save()), isTrue);
      expect(saveRing(tester), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(saveRing(tester), isTrue);
      await cancelClosesDialog(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('with Cmd held (Cmd+Q) the ring shows on Save', (tester) async {
      await pumpDirtyAfterKey(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft));
      await quit(tester);

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(saveRing(tester), isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
