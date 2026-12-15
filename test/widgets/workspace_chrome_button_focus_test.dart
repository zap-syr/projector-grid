import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/services/remote_preview_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/remote_preview_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preview_viewport.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

class _UnavailablePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewUnavailable();
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  group('the main window', () {
    testWidgets('Add projectors wears the ring around its 36 px stadium', (
      tester,
    ) async {
      await pumpApp(tester, FakeProtocolService());
      final add = find.byKey(const ValueKey('toolbar-add'));
      // The toolbar is outside the Tab scope of the body, so the focus is
      // handed to it directly.
      await expectRingedButton(
        tester,
        add,
        radius: 18,
        face: Size(tester.getSize(add).width, 36),
        viaTab: false,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the toolbar keeps its rects with the ring on', (tester) async {
      await pumpApp(tester, FakeProtocolService());
      final add = find.byKey(const ValueKey('toolbar-add'));
      final rect = tester.getRect(add);
      focusInside(tester, add);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.getRect(add), rect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the zoom buttons wear a circle ring', (tester) async {
      await pumpApp(tester, FakeProtocolService());
      for (final icon in [Icons.zoom_out, Icons.zoom_in]) {
        final button = find
            .ancestor(of: find.byIcon(icon), matching: find.byType(IconButton))
            .first;
        await expectRingedButton(
          tester,
          button,
          radius: 20,
          face: const Size(40, 40),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Enter on a zoom button zooms once, Space once more', (
      tester,
    ) async {
      await pumpApp(tester, FakeProtocolService());
      final zoomIn = find
          .ancestor(
            of: find.byIcon(Icons.zoom_in),
            matching: find.byType(IconButton),
          )
          .first;
      final label = find.descendant(
        of: find.byType(ProjectorWorkspace),
        matching: find.textContaining('%'),
      );
      final before = tester.widget<Text>(label.first).data;
      await tabOnto(tester, zoomIn);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final once = tester.widget<Text>(label.first).data;
      expect(once, isNot(before));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(label.first).data, isNot(once));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('the quick status popover', () {
    testWidgets('its two actions wear the ring in equal halves', (
      tester,
    ) async {
      final fake = FakeProtocolService()
        ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: ProjectorWorkspace()),
          ),
        ),
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(ProjectorWorkspace)),
      );
      c.read(workspaceProvider.notifier).setNodes([node('1', x: 40, y: 40)]);
      c.read(selectionProvider.notifier).set({'1'});
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      final popover = find.byKey(const ValueKey('quick-status'));
      expect(popover, findsOneWidget);
      final buttons = buttonsIn(popover);
      expect(buttons, findsNWidgets(2));
      final rects = [for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i))];
      expect(rects[0].width, closeTo(rects[1].width, 0.01));
      for (var i = 0; i < 2; i++) {
        await expectRingedButton(
          tester,
          buttons.at(i),
          radius: RingFocus.buttonRadius,
          face: Size(rects[i].width, 32),
        );
      }
      expect([
        for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i)),
      ], rects);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('Remote Preview', () {
    for (final inGrid in [false, true]) {
      testWidgets(
        'Retry on the black plane wears the pill ring, ${inGrid ? 'grid' : 'single'}',
        (tester) async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                protocolServiceProvider.overrideWithValue(
                  FakeProtocolService(),
                ),
                remotePreviewProvider.overrideWith2(
                  (_) => _UnavailablePreview(),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.darkTheme,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: inGrid ? 240 : 640,
                      child: PreviewViewport(
                        node: node('1'),
                        showCaption: inGrid,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final retry = find.widgetWithText(OutlinedButton, 'Retry');
          expect(retry, findsOneWidget);
          await expectRingedButton(
            tester,
            retry,
            radius: RingFocus.buttonRadius,
            face: Size(tester.getSize(retry).width, 32),
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );
    }
  });

  group('the canvas card', () {
    testWidgets('Reset wears the pill ring inside the card', (tester) async {
      var resets = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 600,
                height: 400,
                child: CanvasCard(
                  title: 'Canvas',
                  resetLabel: 'Reset',
                  onReset: () => resets++,
                  body: const SizedBox.expand(),
                  legend: const SizedBox(height: 16),
                ),
              ),
            ),
          ),
        ),
      );
      final reset = find.widgetWithText(TextButton, 'Reset');
      final headerRect = tester.getRect(
        find.byType(Row).evaluate().isEmpty ? reset : reset,
      );
      await expectRingedButton(
        tester,
        reset,
        radius: RingFocus.buttonRadius,
        face: Size(headerRect.width, 32),
      );
      expect(tester.getRect(reset), headerRect);
      await tabOnto(tester, reset);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(resets, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(resets, 2);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  // The helper's own clip check must see a clip that cuts the ring.
  testWidgets('a tight clip around a button is reported as cutting the ring', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Center(
            child: ClipRect(
              child: RingFocus(
                radius: RingFocus.buttonRadius,
                child: TextButton(
                  onPressed: () {},
                  style: RingFocus.style(),
                  child: const Text('Tight'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final button = find.byType(TextButton);
    expect(clipCuttingRing(tester, button), isNotNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
