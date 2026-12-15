import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/remote_preview_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_filter_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/remote_preview_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_actions.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_no_matches.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/projector_panel.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// Never opens the projector's WebSocket.
class _IdlePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewConnecting();
}

ProjectorNode _node(String id) => ProjectorNode(
  id: id,
  name: 'RZ34K',
  ipAddress: '10.0.0.$id',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  polled: true,
  powerStatus: PowerStatus.on,
  signal: '1920x1080/60p',
  input: 'HDMI 1',
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  Future<ProviderContainer> showMonitoring(WidgetTester tester) async {
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [remotePreviewProvider.overrideWith2((_) => _IdlePreview())],
    );
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([_node('1'), _node('2')]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    return c;
  }

  group('the bar', () {
    testWidgets('the Columns button wears a circle ring', (tester) async {
      await showMonitoring(tester);
      await expectRingedButton(
        tester,
        buttonsIn(find.byType(MonitoringBar)).last,
        radius: 20,
        face: const Size(40, 40),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the search clear button wears the ring and keeps its slot', (
      tester,
    ) async {
      await showMonitoring(tester);
      final field = find.byKey(const ValueKey('monitoring-search'));
      await tester.enterText(field, 'rz');
      await tester.pumpAndSettle();
      final clear = find.descendant(
        of: field,
        matching: find.byType(IconButton),
      );
      expect(clear, findsOneWidget);
      final count = find.byKey(const ValueKey('monitoring-shown-count'));
      final countRect = tester.getRect(count);
      final fieldRect = tester.getRect(field);
      // A 24 px circle, as the event log's: its ring is 32 px, in the field.
      await expectRingedButton(
        tester,
        clear,
        radius: 12,
        face: const Size(24, 24),
      );
      final ring = tester.getRect(clear).inflate(4);
      expect(ring.top - fieldRect.top, greaterThanOrEqualTo(2));
      expect(fieldRect.bottom - ring.bottom, greaterThanOrEqualTo(2));
      expect(fieldRect.right - ring.right, greaterThanOrEqualTo(2));
      // 4 px of air between the count text and the ring.
      expect(
        ring.left - countRect.right,
        greaterThanOrEqualTo(4 - 0.01),
        reason: 'the ring keeps clear of the count',
      );
      expect(ring.overlaps(countRect), isFalse);
      // The ring moves nothing: the count and the field stay put.
      expect(tester.getRect(count), countRect);
      expect(tester.getRect(field), fieldRect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('a row\'s actions', () {
    testWidgets('Remote Preview and the menu wear a circle ring', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 400);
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
              body: Center(
                child: MonitoringRowActions(
                  node: _node('1'),
                  onMenuOpenChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final buttons = buttonsIn(find.byType(MonitoringRowActions));
      expect(buttons, findsNWidgets(2));
      final rects = [for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i))];
      for (var i = 0; i < 2; i++) {
        await expectRingedButton(
          tester,
          buttons.at(i),
          radius: 16,
          face: const Size(32, 32),
        );
      }
      expect(
        [for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i))],
        rects,
        reason: 'the two buttons keep their places',
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('in a table row the actions\' ring is not cut', (tester) async {
    await showMonitoring(tester);
    final row = find.text('10.0.0.1').first;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(row));
    await tester.pumpAndSettle();
    final buttons = buttonsIn(find.byType(MonitoringRowActions));
    expect(buttons, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      await expectRingedButton(
        tester,
        buttons.at(i),
        radius: 16,
        face: const Size(32, 32),
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  group('the projector panel', () {
    testWidgets('its close button and the three actions wear the ring', (
      tester,
    ) async {
      final c = await showMonitoring(tester);
      c.read(monitoringPanelProvider.notifier).open('1');
      await tester.pumpAndSettle();
      final buttons = buttonsIn(find.byType(ProjectorPanel));
      final count = buttons.evaluate().length;
      expect(count, 4, reason: 'close and three actions');
      for (var i = 0; i < count; i++) {
        final button = buttons.at(i);
        final size = tester.getSize(button);
        await expectRingedButton(
          tester,
          button,
          // The close button is a 40 px circle, the tonal actions 32 px pills.
          radius: size.width == 40 ? 20 : RingFocus.buttonRadius,
          face: size.width == 40 ? const Size(40, 40) : Size(size.width, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the actions keep their equal thirds with the ring on', (
      tester,
    ) async {
      final c = await showMonitoring(tester);
      c.read(monitoringPanelProvider.notifier).open('1');
      await tester.pumpAndSettle();
      final buttons = buttonsIn(find.byType(ProjectorPanel));
      final before = [
        for (var i = 1; i < 4; i++) tester.getRect(buttons.at(i)),
      ];
      expect(before[0].width, closeTo(before[1].width, 0.01));
      expect(before[1].width, closeTo(before[2].width, 0.01));
      for (var i = 1; i < 4; i++) {
        await tabOnto(tester, buttons.at(i));
      }
      expect([
        for (var i = 1; i < 4; i++) tester.getRect(buttons.at(i)),
      ], before);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('Show all of an empty result wears the pill ring and clears', (
    tester,
  ) async {
    final c = await showMonitoring(tester);
    c.read(monitoringFilterProvider.notifier).setQuery('zzz-no-such');
    await tester.pumpAndSettle();
    final showAll = find.descendant(
      of: find.byType(MonitoringNoMatches),
      matching: find.byType(OutlinedButton),
    );
    await expectRingedButton(
      tester,
      showAll,
      radius: RingFocus.buttonRadius,
      face: Size(tester.getSize(showAll).width, 32),
    );
    // Enter presses it once: the filter is cleared.
    await tabOnto(tester, showAll);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(c.read(monitoringFilterProvider).query, '');
    expect(find.byType(MonitoringNoMatches), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
