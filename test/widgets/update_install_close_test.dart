import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/held_project_write.dart';
import '../helpers/poll.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/slow_release.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

/// The update install runs through the app's one close sequence: the unsaved
/// changes question first, then the installer, then the window goes. The
/// window channel is mocked, so `destroy` shows up in the recorded calls.
void main() {
  final configDir = useTempConfigDir();

  late FakeUpdateService service;
  late FakeUpdateInstaller installer;
  late List<String> windowCalls;

  /// The whole app with the update found and downloaded (state `ready`), and,
  /// when [dirty], a project with unsaved changes. Opens the update dialog
  /// from the status bar entry, as a user does.
  Future<void> pumpReady(WidgetTester tester, {required bool dirty}) async {
    service = FakeUpdateService()..existing = '/updates/2.2.0/Setup.exe';
    installer = FakeUpdateInstaller();
    windowCalls = await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        ...updateBaseOverrides(service, installer: installer),
        updateStartupDelayProvider.overrideWithValue(Duration.zero),
      ],
    );
    final c = appContainer(tester);
    if (dirty) c.read(workspaceProvider.notifier).setNodes([node('1')]);
    await tester.pumpAndSettle();
    expect(c.read(updateProvider).phase, UpdatePhase.ready);

    await tester.tap(
      find.byKey(const ValueKey('status-update')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
    // The footer ignores presses for the double-click interval.
    await tester.pump(const Duration(milliseconds: 600));
  }

  Finder installButton() => find
      .descendant(
        of: find.byType(UpdateDialog),
        matching: find.widgetWithText(FilledButton, 'Install and Restart'),
      )
      .hitTestable();

  Finder unsaved(String label) => find.descendant(
    of: find.ancestor(
      of: find.text('Unsaved changes'),
      matching: find.byType(Dialog),
    ),
    matching: find.text(label),
  );

  Future<void> pressInstall(WidgetTester tester) async {
    await tester.tap(installButton(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  UpdatePhase phase(WidgetTester tester) =>
      appContainer(tester).read(updateProvider).phase;

  testWidgets('Cancel on the unsaved changes question starts nothing, closes '
      'nothing and puts the update back to ready', (tester) async {
    await pumpReady(tester, dirty: true);
    await pressInstall(tester);

    // The question stacks over the update dialog.
    expect(find.text('Unsaved changes'), findsOneWidget);
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(phase(tester), UpdatePhase.installing);

    await passPressGuard(tester);
    await tester.tap(unsaved('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsNothing);
    expect(phase(tester), UpdatePhase.ready);
    expect(installer.starts, isEmpty);
    expect(windowCalls, isNot(contains('destroy')));
    // The update dialog is back in Ready and can start again.
    expect(find.byType(UpdateDialog), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<FilledButton>(installButton()).onPressed, isNotNull);
    expect(hasFocusInside(tester, installButton()), isTrue);
  });

  testWidgets('a start the user refused keeps the app open and shows the '
      'error', (tester) async {
    await pumpReady(tester, dirty: true);
    installer.result = const InstallDeclined();
    await pressInstall(tester);

    await passPressGuard(tester);
    await tester.tap(unsaved('Discard'));
    await tester.pumpAndSettle();
    expect(installer.starts, hasLength(1));
    expect(windowCalls, isNot(contains('destroy')));
    final state = appContainer(tester).read(updateProvider);
    expect(state.phase, UpdatePhase.error);
    expect(state.failure!.reason, UpdateFailureReason.installDeclined);
    expect(find.text('Windows did not allow the installer to run.'), findsOne);
    expect(find.text('Could not install 2.2.0'), findsOneWidget);
  });

  testWidgets('a started installer comes before the window goes', (
    tester,
  ) async {
    await pumpReady(tester, dirty: false);
    var destroyedAtStart = true;
    installer.onStart = () =>
        destroyedAtStart = windowCalls.contains('destroy');
    await pressInstall(tester);

    // No unsaved changes: no question.
    expect(find.text('Unsaved changes'), findsNothing);
    expect(installer.starts, [
      (filePath: '/updates/2.2.0/Setup.exe', version: '2.2.0'),
    ]);
    expect(destroyedAtStart, isFalse);
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
  });

  testWidgets('Discard on the question starts the installer and closes', (
    tester,
  ) async {
    await pumpReady(tester, dirty: true);
    await pressInstall(tester);
    await passPressGuard(tester);
    await tester.tap(unsaved('Discard'));
    await tester.pumpAndSettle();
    expect(installer.starts, hasLength(1));
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
  });

  /// A save of the open project that is held before it lands. It leaves the
  /// project without unsaved changes.
  Future<HeldProjectWrite> holdSave(WidgetTester tester, String path) async {
    File(
      path,
    ).writeAsStringSync(jsonEncode({'version': 2, 'groups': [], 'nodes': []}));
    final project = appContainer(tester).read(projectStateProvider.notifier);
    await tester.runAsync(() => project.openProject(path));
    await tester.pumpAndSettle();
    final hold = HeldProjectWrite();
    unawaited(hold.run(project.saveProject));
    await pollUntilPumped(
      tester,
      () => hold.written.isCompleted,
      reason: 'the save to be written',
    );
    return hold;
  }

  Future<void> finish(WidgetTester tester, HeldProjectWrite hold) async {
    hold.finish.complete();
    await pollUntilPumped(
      tester,
      () => windowCalls.contains('destroy'),
      reason: 'the window to be destroyed',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the close button does nothing while the install waits for a '
      'save: the update is installed', (tester) async {
    await pumpReady(tester, dirty: false);
    final hold = await holdSave(tester, '${configDir().path}/a.pgrid');
    await pressInstall(tester);
    await sendWindowEvent(tester, 'close');
    expect(phase(tester), UpdatePhase.installing);
    expect(installer.starts, isEmpty);

    await finish(tester, hold);
    expect(installer.starts, hasLength(1));
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
  });

  testWidgets('an install pressed while a close waits for a save: back to '
      'ready, the app closes without it', (tester) async {
    await pumpReady(tester, dirty: false);
    final hold = await holdSave(tester, '${configDir().path}/a.pgrid');
    await sendWindowEvent(tester, 'close');
    await pressInstall(tester);
    expect(phase(tester), UpdatePhase.ready);

    await finish(tester, hold);
    expect(installer.starts, isEmpty);
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
  });

  void addGroup(WidgetTester tester, String id) =>
      appContainer(tester)
          .read(workspaceProvider.notifier)
          .addGroup(ProjectorGroup(id: id, name: id, color: 0));

  /// Something the close waits for once the projectors are put back.
  SlowRelease slowRelease(WidgetTester tester) {
    final slow = SlowRelease();
    appContainer(tester).read(warpWindowCloseGuardProvider).register(slow);
    addTearDown(() {
      if (!slow.gate.isCompleted) slow.gate.complete();
    });
    return slow;
  }

  testWidgets('a change made while the projectors are put back is asked about '
      'before the installer starts, and Cancel puts the update back to '
      'ready', (tester) async {
    await pumpReady(tester, dirty: false);
    final slow = slowRelease(tester);
    await pressInstall(tester);
    expect(slow.waits, isTrue);
    expect(installer.starts, isEmpty);

    addGroup(tester, 'x');
    slow.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);
    expect(installer.starts, isEmpty);
    await passPressGuard(tester);
    await tester.tap(unsaved('Cancel'));
    await tester.pumpAndSettle();
    expect(phase(tester), UpdatePhase.ready);
    expect(installer.starts, isEmpty);
    expect(windowCalls, isNot(contains('destroy')));

    // And it can be installed later.
    await tester.pump(const Duration(milliseconds: 600));
    await pressInstall(tester);
    await passPressGuard(tester);
    await tester.tap(unsaved('Discard'));
    await tester.pumpAndSettle();
    expect(installer.starts, hasLength(1));
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
  });

  group('once the installer runs', () {
    late String path;

    List<Object?> saved() => [
      for (final g
          in (jsonDecode(File(path).readAsStringSync()) as Map)['groups']
              as List)
        (g as Map)['id'],
    ];

    /// The install with a project open; its installer waits for the user.
    Future<void> startInstaller(WidgetTester tester) async {
      await pumpReady(tester, dirty: false);
      path = '${configDir().path}${Platform.pathSeparator}a.pgrid';
      File(path).writeAsStringSync(
        jsonEncode({'version': 2, 'groups': [], 'nodes': []}),
      );
      final project = appContainer(tester).read(projectStateProvider.notifier);
      await tester.runAsync(() => project.openProject(path));
      await tester.pumpAndSettle();
      installer.gate = Completer<void>();
      await pressInstall(tester);
      expect(installer.starts, hasLength(1));
    }

    /// The user lets the installer run.
    Future<void> allow(WidgetTester tester) async {
      installer.gate!.complete();
      await tester.pumpAndSettle();
    }

    Future<void> waitForClose(WidgetTester tester) async {
      await pollUntilPumped(
        tester,
        () => windowCalls.contains('destroy'),
        reason: 'the window to be destroyed',
      );
      await tester.pumpAndSettle();
      expect(installer.starts, hasLength(1));
      expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
    }

    for (final (answer, groups) in [
      ('Save', ['x']),
      ('Discard', <String>[]),
    ]) {
      testWidgets('a change made meanwhile is asked about without a Cancel, '
          '$answer ends the app', (tester) async {
        await startInstaller(tester);
        addGroup(tester, 'x');
        await allow(tester);
        expect(find.text('Unsaved changes'), findsOneWidget);
        expect(unsaved('Cancel'), findsNothing);
        expect(windowCalls, isNot(contains('destroy')));

        await passPressGuard(tester);
        await tester.tap(unsaved(answer), kind: PointerDeviceKind.mouse);
        await waitForClose(tester);
        expect(saved(), groups);
      });
    }

    testWidgets('Esc does not answer the question', (tester) async {
      await startInstaller(tester);
      addGroup(tester, 'x');
      await allow(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(windowCalls, isNot(contains('destroy')));

      await passPressGuard(tester);
      await tester.tap(unsaved('Save'), kind: PointerDeviceKind.mouse);
      await waitForClose(tester);
      expect(saved(), ['x']);
    });

    testWidgets('a save that fails is asked about again', (tester) async {
      await startInstaller(tester);
      addGroup(tester, 'x');
      await allow(tester);
      // In the way of the temp file of the save.
      final blocked = Directory('$path.tmp')..createSync();
      await passPressGuard(tester);
      await tester.tap(unsaved('Save'), kind: PointerDeviceKind.mouse);
      await pollUntilPumped(
        tester,
        () => find.text('Project not saved').evaluate().isNotEmpty,
        reason: 'the failure',
      );
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(windowCalls, isNot(contains('destroy')));

      blocked.deleteSync();
      await passPressGuard(tester);
      await tester.tap(unsaved('Save'), kind: PointerDeviceKind.mouse);
      await waitForClose(tester);
      expect(saved(), ['x']);
    });

    testWidgets('a projector used meanwhile is put back', (tester) async {
      await startInstaller(tester);
      final slow = slowRelease(tester);
      await allow(tester);
      expect(slow.waits, isTrue);
      expect(windowCalls, isNot(contains('destroy')));
      slow.gate.complete();
      await waitForClose(tester);
    });

    testWidgets('refused, a change made meanwhile stays unsaved in the open '
        'app', (tester) async {
      await startInstaller(tester);
      installer.result = const InstallDeclined();
      addGroup(tester, 'x');
      await allow(tester);
      expect(find.text('Unsaved changes'), findsNothing);
      expect(windowCalls, isNot(contains('destroy')));
      expect(phase(tester), UpdatePhase.error);
      expect(appContainer(tester).read(projectStateProvider).isDirty, isTrue);
    });
  });

  testWidgets('the window close button still closes through the same '
      'sequence', (tester) async {
    await pumpReady(tester, dirty: true);
    await sendWindowEvent(tester, 'close');
    expect(find.text('Unsaved changes'), findsOneWidget);
    await passPressGuard(tester);
    await tester.tap(unsaved('Cancel'));
    await tester.pumpAndSettle();
    expect(windowCalls, isNot(contains('destroy')));
    expect(installer.starts, isEmpty);

    await sendWindowEvent(tester, 'close');
    await passPressGuard(tester);
    await tester.tap(unsaved('Discard'));
    await tester.pumpAndSettle();
    expect(windowCalls.where((c) => c == 'destroy'), hasLength(1));
    expect(installer.starts, isEmpty, reason: 'a plain close installs nothing');
  });
}
