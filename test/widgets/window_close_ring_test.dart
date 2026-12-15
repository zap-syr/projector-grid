import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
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

  Finder save() => find.widgetWithText(FilledButton, 'Save');

  bool saveRing(WidgetTester tester) => shownFocusRing(tester, save()) != null;

  // This question has no Escape answer (a modal barrier that does not
  // dismiss): Cancel is how it closes.
  Future<void> cancelClosesDialog(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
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
