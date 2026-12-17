import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  late ProviderContainer container;

  Future<void> pumpCanvas(WidgetTester tester, TargetPlatform platform) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: ProjectorWorkspace()),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectorWorkspace)),
    );
    container.read(workspaceProvider.notifier).setNodes([
      node('1', x: 40, y: 40),
    ]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  int nodeCount() => container.read(workspaceProvider).length;

  testWidgets('macOS: backspace deletes the selected card', (tester) async {
    await pumpCanvas(tester, TargetPlatform.macOS);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 projector?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(nodeCount(), 0);
  });

  testWidgets('macOS: forward delete still deletes the selected card', (
    tester,
  ) async {
    await pumpCanvas(tester, TargetPlatform.macOS);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 projector?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(nodeCount(), 0);
  });

  testWidgets('Windows: backspace does not delete the selected card', (
    tester,
  ) async {
    await pumpCanvas(tester, TargetPlatform.windows);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 projector?'), findsNothing);
    expect(nodeCount(), 1);
  });

  testWidgets('macOS: backspace in a text field does not delete the card', (
    tester,
  ) async {
    await pumpCanvas(tester, TargetPlatform.macOS);
    final controller = TextEditingController(text: 'abc');
    addTearDown(controller.dispose);
    // No text field lives inside the workspace; the nearest realistic one is
    // a field in a dialog, which sits on its own route above the canvas.
    showDialog<void>(
      context: tester.element(find.byType(ProjectorWorkspace)),
      builder: (_) => AlertDialog(
        content: TextField(controller: controller, autofocus: true),
      ),
    );
    await tester.pumpAndSettle();
    controller.selection = const TextSelection.collapsed(offset: 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(controller.text, 'ab');
    expect(find.text('Delete 1 projector?'), findsNothing);
    expect(nodeCount(), 1);
  });
}
