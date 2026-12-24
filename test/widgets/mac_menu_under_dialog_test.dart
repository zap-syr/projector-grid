import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/features/workspace/domain/arrange_rules.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/screens/main_workspace_screen.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

void main() {
  useTempConfigDir();

  const title = 'Test question';

  /// Items the native menu must grey while a dialog is open.
  const disabledUnderDialog = [
    'About Projector Grid',
    'Check for Updates…',
    'Settings…',
    'New Project',
    'Open…',
    'Save',
    'Save As…',
    'Undo',
    'Redo',
    'Add Projectors',
    'Projector Network Setup',
    'Manage Groups',
    'Scheduled Tasks',
    'Alignment Mode',
    'Refresh',
    'Keyboard Shortcuts',
  ];

  /// Items that stay usable under a dialog.
  const activeUnderDialog = [
    '✓ Controls',
    'Monitoring',
    'Show Logs',
    'Show all columns',
    'Documentation',
    'OSC Reference',
    'Open Logs Folder',
  ];

  late ProviderContainer c;
  late List<Map<Object?, Object?>> menuCalls;
  var saveCalls = 0;
  var openCalls = 0;

  Future<void> pumpMac(
    WidgetTester tester, {
    FakeUpdateService? updateService,
  }) async {
    saveCalls = 0;
    openCalls = 0;
    menuCalls = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    // addTearDown runs before the framework checks its debug variables.
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.menu,
      (call) async {
        if (call.method == 'Menu.setMenus') {
          menuCalls.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.menu,
        null,
      ),
    );
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        ...updateBaseOverrides(updateService ?? FakeUpdateService()),
        projectSaveDialogProvider.overrideWithValue(({
          required title,
          required defaultName,
          required filterLabel,
          required extension,
          initialDirectory,
        }) async {
          saveCalls++;
          return null;
        }),
        projectOpenDialogProvider.overrideWithValue(({
          required title,
          required filterLabel,
          required extension,
          initialDirectory,
        }) async {
          openCalls++;
          return null;
        }),
      ],
    );
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await tester.pumpAndSettle();
  }

  /// The newest menu the framework sent, as `label -> enabled` (dividers and
  /// platform-provided items have no label).
  Map<String, bool> lastMenu() {
    final out = <String, bool>{};
    void walk(Object? items) {
      for (final raw in items as List<Object?>) {
        final item = raw as Map<Object?, Object?>;
        final label = item['label'];
        if (label is String) out[label] = item['enabled'] == true;
        final children = item['children'];
        if (children != null) walk(children);
      }
    }

    walk(menuCalls.last['0']);
    return out;
  }

  /// What the native menu does when the user picks the item [label].
  Future<void> selectMenuItem(WidgetTester tester, String label) async {
    int? id;
    void walk(Object? items) {
      for (final raw in items as List<Object?>) {
        final item = raw as Map<Object?, Object?>;
        if (item['label'] == label) id = item['id'] as int;
        final children = item['children'];
        if (children != null) walk(children);
      }
    }

    walk(menuCalls.last['0']);
    expect(id, isNotNull, reason: '$label is in the menu');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.menu.name,
      SystemChannels.menu.codec.encodeMethodCall(
        MethodCall('Menu.selectedCallback', id),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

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

  Future<void> closeDialog(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  }

  Future<void> cmd(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('menu items that open a window are disabled while a dialog is '
      'open', (tester) async {
    await pumpMac(tester);
    // Something to undo, so Undo is on for its own reason before the dialog.
    c.read(workspaceProvider.notifier).setNodes([
      node('1'),
      node('2'),
      node('3'),
    ]);
    c.read(workspaceProvider.notifier).deleteNode('3');
    c.read(workspaceProvider.notifier).selectAll();
    await tester.pumpAndSettle();
    expect(lastMenu()['Undo'], isTrue);
    expect(lastMenu()['New Project'], isTrue);
    final arrangeLabels = [
      for (final group in arrangeMenuGroups)
        for (final command in group) command.label,
    ];
    expect(
      arrangeLabels.any((l) => lastMenu()[l] == true),
      isTrue,
      reason: 'some Arrange command is on before the dialog',
    );

    await openDialog(tester);
    final menu = lastMenu();
    for (final label in arrangeLabels) {
      expect(menu[label], isFalse, reason: '$label is disabled');
    }
    for (final label in disabledUnderDialog) {
      expect(menu[label], isFalse, reason: '$label is disabled');
    }
    for (final label in activeUnderDialog) {
      expect(menu[label], isTrue, reason: '$label stays enabled');
    }
  });

  testWidgets('Check for Updates… sits under About and starts a check', (
    tester,
  ) async {
    final service = FakeUpdateService()
      ..onFetch = () => Completer<ReleaseInfo>().future;
    await pumpMac(tester, updateService: service);
    // In the app menu, right under About Projector Grid, in its group.
    final app = (menuCalls.last['0'] as List<Object?>).first as Map;
    final labels = [
      for (final group in app['children'] as List<Object?>)
        if ((group as Map)['label'] != null) group['label'],
    ];
    expect(
      labels.indexOf('Check for Updates…'),
      labels.indexOf('About Projector Grid') + 1,
    );
    expect(lastMenu()['Check for Updates…'], isTrue);

    await selectMenuItem(tester, 'Check for Updates…');
    expect(service.fetchCalls, 1);
    expect(find.text('Software Update'), findsOneWidget);
    expect(find.text('Checking for updates'), findsOneWidget);
    // Under the update dialog the item is off like the others.
    expect(lastMenu()['Check for Updates…'], isFalse);
  });

  testWidgets('Documentation is the first entry of Help and opens the page, '
      'also under a dialog', (tester) async {
    final opened = <String>[];
    debugOpenInBrowserOverride = opened.add;
    addTearDown(() => debugOpenInBrowserOverride = null);
    await pumpMac(tester);
    final help = (menuCalls.last['0'] as List<Object?>).last as Map;
    expect(help['label'], 'Help');
    expect(
      [for (final item in help['children'] as List) (item as Map)['label']],
      [
        'Documentation',
        'Keyboard Shortcuts',
        'OSC Reference',
        'Open Logs Folder',
      ],
    );

    await selectMenuItem(tester, 'Documentation');
    expect(opened, ['https://projectorgrid.com/docs/']);

    opened.clear();
    await openDialog(tester);
    await selectMenuItem(tester, 'Documentation');
    expect(opened, ['https://projectorgrid.com/docs/']);
    expect(find.text(title), findsOneWidget, reason: 'the dialog stays');
  });

  testWidgets('menu items come back when the dialog closes', (tester) async {
    await pumpMac(tester);
    // Nothing to undo: Undo is off for its own reason, dialog or not.
    expect(lastMenu()['Undo'], isFalse);
    await openDialog(tester);
    expect(lastMenu()['New Project'], isFalse);
    await closeDialog(tester);

    final menu = lastMenu();
    for (final label in disabledUnderDialog) {
      if (label == 'Undo' || label == 'Redo') continue;
      expect(menu[label], isTrue, reason: '$label is back');
    }
    expect(menu['Undo'], isFalse, reason: 'nothing to undo');
    expect(menu['Redo'], isFalse, reason: 'nothing to redo');
  });

  testWidgets('Undo with something to undo comes back after the dialog', (
    tester,
  ) async {
    await pumpMac(tester);
    c.read(workspaceProvider.notifier).deleteNode('2');
    await tester.pumpAndSettle();
    await openDialog(tester);
    expect(lastMenu()['Undo'], isFalse);
    await closeDialog(tester);
    expect(lastMenu()['Undo'], isTrue);
  });

  testWidgets('a dialog on the root navigator disables the menu too', (
    tester,
  ) async {
    await pumpMac(tester);
    final context = tester.element(find.byType(MainWorkspaceScreen));
    unawaited(
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        builder: (_) => const AlertDialog(title: Text(title)),
      ),
    );
    await tester.pumpAndSettle();
    expect(lastMenu()['New Project'], isFalse);
    Navigator.of(context, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    expect(lastMenu()['New Project'], isTrue);
  });

  testWidgets('view switch from the menu still works under a dialog', (
    tester,
  ) async {
    await pumpMac(tester);
    await openDialog(tester);
    expect(lastMenu()['Monitoring'], isTrue);
    expect(lastMenu()['✓ Controls'], isTrue);

    // What the native Monitoring item does.
    c.read(appSettingsProvider.notifier).setMonitoringView(true);
    await tester.pumpAndSettle();

    expect(lastMenu()['✓ Monitoring'], isTrue);
    expect(lastMenu()['Controls'], isTrue);
    expect(lastMenu()['New Project'], isFalse, reason: 'still under a dialog');
    expect(find.text(title), findsOneWidget);
    await closeDialog(tester);
    expect(lastMenu()['New Project'], isTrue);
  });

  testWidgets('Cmd+N, Cmd+O and Cmd+S do not act under a dialog', (
    tester,
  ) async {
    await pumpMac(tester);
    expect(c.read(projectStateProvider).isDirty, isTrue);
    await openDialog(tester);

    await cmd(tester, LogicalKeyboardKey.keyN);
    await cmd(tester, LogicalKeyboardKey.keyO);
    await cmd(tester, LogicalKeyboardKey.keyS);

    expect(find.text('Unsaved changes'), findsNothing);
    expect(find.byType(ConfirmDialog<String>), findsOneWidget);
    expect(saveCalls, 0);
    expect(openCalls, 0);
  });

  testWidgets('Cmd+L, F5 and Cmd+Shift+S do not act under a dialog', (
    tester,
  ) async {
    await pumpMac(tester);
    await openDialog(tester);

    await cmd(tester, LogicalKeyboardKey.keyL);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await cmd(tester, LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(c.read(alignmentProvider).active, isFalse);
    expect(saveCalls, 0);
  });

  testWidgets('the same keys act without a dialog (control)', (tester) async {
    await pumpMac(tester);
    await cmd(tester, LogicalKeyboardKey.keyO);
    expect(find.text('Unsaved changes'), findsOneWidget);
  });
}
