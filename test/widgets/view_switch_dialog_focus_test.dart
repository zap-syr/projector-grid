import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/screens/main_workspace_screen.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  late ProviderContainer c;

  const title = 'Test question';

  /// The app with two cards.
  Future<void> pumpDirty(WidgetTester tester) async {
    await pumpApp(tester, FakeProtocolService());
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await tester.pumpAndSettle();
  }

  /// A question as the app asks them: a [ConfirmDialog] that answers Escape.
  Future<void> openDialog(WidgetTester tester) async {
    unawaited(
      showDialog<String>(
        context: tester.element(find.byType(MainWorkspaceScreen)),
        barrierDismissible: false,
        builder: (_) => const ConfirmDialog<String>(
          icon: Icons.help_outline,
          title: title,
          guardPresses: true,
          actions: [
            ConfirmAction(label: 'Cancel', value: 'cancel'),
            ConfirmAction(
              label: 'Go',
              value: 'go',
              kind: ConfirmActionKind.filled,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
  }

  Future<void> switchView(WidgetTester tester, bool monitoring) async {
    c.read(appSettingsProvider.notifier).setMonitoringView(monitoring);
    await tester.pumpAndSettle();
  }

  bool inDialog() {
    final focus = FocusManager.instance.primaryFocus;
    final route = focus?.context == null
        ? null
        : ModalRoute.of(focus!.context!);
    return route != null && !route.isFirst;
  }

  bool inScope(String label) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    return [focus, ...focus.ancestors].any((n) => n.debugLabel == label);
  }

  Future<void> ctrlA(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  group('a view switch under an open dialog', () {
    testWidgets('keeps the focus in the dialog; Escape still closes it', (
      tester,
    ) async {
      await pumpDirty(tester);
      await openDialog(tester);
      expect(inDialog(), isTrue, reason: 'dialog focused on open');

      await switchView(tester, true);
      expect(inDialog(), isTrue, reason: 'focus stayed in the dialog');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
    });

    testWidgets('Monitoring as the new view takes shortcuts after the pop', (
      tester,
    ) async {
      await pumpDirty(tester);
      await openDialog(tester);
      await switchView(tester, true);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(inScope('workspace-monitoring'), isTrue);

      // Ctrl+1 is a workspace shortcut: it only arrives if the focus is live.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(c.read(appSettingsProvider).isMonitoringView, isFalse);
    });

    testWidgets('Controls back as the new view takes Ctrl+A after the pop', (
      tester,
    ) async {
      await pumpDirty(tester);
      await openDialog(tester);
      await switchView(tester, true);
      await switchView(tester, false);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(inScope('workspace-controls'), isTrue);
      c.read(workspaceProvider.notifier).deselectAll();
      await ctrlA(tester);
      expect(c.read(selectionProvider), {'1', '2'});
    });

    testWidgets('one switch focuses the new view after the pop', (
      tester,
    ) async {
      await pumpDirty(tester);
      await openDialog(tester);
      await switchView(tester, true);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(inScope('workspace-monitoring'), isTrue);
      expect(inScope('workspace-controls'), isFalse);
    });

    testWidgets('three switches leave the focus in the last view', (
      tester,
    ) async {
      await pumpDirty(tester);
      await openDialog(tester);
      await switchView(tester, true);
      await switchView(tester, false);
      await switchView(tester, true);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(inScope('workspace-monitoring'), isTrue);
    });
  });

  group('without a dialog', () {
    testWidgets('both view scopes sit directly under the route scope', (
      tester,
    ) async {
      await pumpDirty(tester);
      final routeScope = FocusScope.of(
        tester.element(find.byType(MainWorkspaceScreen)),
      );
      await switchView(tester, true);
      final monitoring = FocusManager.instance.primaryFocus!;
      final scopes = [monitoring, ...monitoring.ancestors];
      final monitoringScope = scopes.firstWhere(
        (n) => n.debugLabel == 'workspace-monitoring',
      );
      expect(monitoringScope.enclosingScope, routeScope);
      await switchView(tester, false);
      final focus = FocusManager.instance.primaryFocus!;
      final controlsScope = [
        focus,
        ...focus.ancestors,
      ].firstWhere((n) => n.debugLabel == 'workspace-controls');
      expect(controlsScope.enclosingScope, routeScope);
    });

    testWidgets('a switch focuses the new view at once', (tester) async {
      await pumpDirty(tester);
      await switchView(tester, true);
      expect(inScope('workspace-monitoring'), isTrue);
      await switchView(tester, false);
      expect(inScope('workspace-controls'), isTrue);
    });
  });

  group('a dialog closed without a switch', () {
    testWidgets('gives the focus back to the same view', (tester) async {
      await pumpDirty(tester);
      await switchView(tester, true);
      expect(inScope('workspace-monitoring'), isTrue);

      await openDialog(tester);
      expect(inDialog(), isTrue, reason: 'dialog focused on open');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
      expect(inScope('workspace-monitoring'), isTrue);
      expect(inScope('workspace-controls'), isFalse);
    });
  });
}
