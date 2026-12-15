import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/remote_preview_service.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_view_settings.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/remote_preview_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

class _IdlePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewConnecting();
}

ProjectorNode _node(int i) => ProjectorNode(
  id: '$i',
  name: 'RZ34K',
  ipAddress: '10.0.0.$i',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  polled: true,
  powerStatus: PowerStatus.on,
  signal: '1920x1080/60p',
  input: 'HDMI 1',
);

/// Opens the Monitoring view over 60 projectors and returns the thumb colours
/// the first bar painted on each of the first frames after the switch, with
/// no settling in between.
Future<Set<int>> _show(WidgetTester tester, MonitoringViewMode mode) async {
  await pumpApp(
    tester,
    FakeProtocolService(),
    overrides: [remotePreviewProvider.overrideWith2((_) => _IdlePreview())],
  );
  // A small logical window (the test view's default scale is 3), so the table
  // is wider than it and both bars show.
  tester.view.physicalSize = const Size(1000, 600);
  addTearDown(tester.view.reset);
  await tester.pumpAndSettle();
  final c = appContainer(tester);
  c.read(workspaceProvider.notifier).setNodes([
    for (var i = 1; i <= 60; i++) _node(i),
  ]);
  c.read(monitoringViewProvider.notifier).setMode(mode);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  final seen = <int>{};
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final bars = find.byType(AppScrollbar);
    if (bars.evaluate().isEmpty) continue;
    final thumb = paintedThumb(tester, bars.first);
    if (thumb != null) seen.add(argbOf(thumb.color));
  }
  await tester.pumpAndSettle();
  return seen;
}

int _idle(WidgetTester tester, Finder bar) => argbOf(
  AppScrollbar.thumbColors(Theme.of(tester.element(bar)).colorScheme).idle,
);

void main() {
  useTempConfigDir();

  testWidgets('the table view: a nested pair, each thumb on its own axis', (
    tester,
  ) async {
    final seen = await _show(tester, MonitoringViewMode.table);
    final bars = find.byType(AppScrollbar);
    expect(bars, findsNWidgets(2));
    final idle = _idle(tester, bars.first);
    // Every frame the thumb is drawn on, it is already at its resting colour.
    expect(seen, isNotEmpty);
    expect(seen, {idle});

    final vertical = paintedThumb(tester, bars.first)!;
    final horizontal = paintedThumb(tester, bars.last)!;
    expect(vertical.rrect.height, greaterThan(vertical.rrect.width));
    expect(horizontal.rrect.width, greaterThan(horizontal.rrect.height));

    // Hovering the vertical thumb lights it and leaves the other one alone.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 300));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(paintedThumbRect(tester, bars.first)!.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(argbOf(paintedThumb(tester, bars.first)!.color), isNot(idle));
    expect(argbOf(paintedThumb(tester, bars.last)!.color), idle);
    await mouse.moveTo(const Offset(500, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(argbOf(paintedThumb(tester, bars.first)!.color), idle);
  });

  testWidgets('the cards view: the thumb at once, and it follows the wheel', (
    tester,
  ) async {
    final seen = await _show(tester, MonitoringViewMode.cards);
    final bar = find.byType(AppScrollbar);
    expect(bar, findsOneWidget);
    expect(seen, isNotEmpty);
    expect(seen, {_idle(tester, bar)});

    final before = paintedThumb(tester, bar)!.rrect.top;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(500, 300)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
    await tester.pumpAndSettle();
    expect(paintedThumb(tester, bar)!.rrect.top, greaterThan(before));
  });
}
