import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/desktop_notification_service.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alert_delivery_providers.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_write.dart';
import '../helpers/poll.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Something the close has to put right on a projector, for as long as [gate]
/// is not completed.
class _SlowRelease implements WarpCloseParticipant {
  final gate = Completer<void>();
  bool waits = false;

  @override
  bool needsCloseSettle() => !gate.isCompleted;

  @override
  Future<void> settleForClose() {
    waits = true;
    return gate.future;
  }
}

class _NoNotifications implements DesktopNotificationService {
  @override
  void Function()? onClick;

  @override
  Future<void> show({
    required String title,
    required String body,
    required NoticeIcon icon,
  }) async {}
}

/// The window close, the macOS quit and the unsaved changes question while a
/// save is still being written.
void main() {
  final configDir = useTempConfigDir();

  late List<String> windowCalls;
  late ProviderContainer c;

  /// What the save dialog answers.
  late Future<String?> Function() saveDialog;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);

  void addGroup(String id) => c
      .read(workspaceProvider.notifier)
      .addGroup(ProjectorGroup(id: id, name: id, color: 0));

  /// The groups the file [name] holds.
  List<Object?> groupsIn(String name) => [
    for (final g
        in (jsonDecode(File(at(name)).readAsStringSync()) as Map)['groups']
            as List)
      (g as Map)['id'],
  ];

  Future<void> openFile(WidgetTester tester, String name) async {
    File(at(name)).writeAsStringSync(
      jsonEncode({
        'version': 2,
        'groups': [
          {'id': name, 'name': name, 'color': 0},
        ],
        'nodes': [],
      }),
    );
    await tester.runAsync(() => project().openProject(at(name)));
    await tester.pumpAndSettle();
  }

  /// The app with `a.pgrid` open and one group added to it.
  Future<void> pump(WidgetTester tester) async {
    saveDialog = () => throw StateError('no Save As in this test');
    windowCalls = await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        projectSaveDialogProvider.overrideWithValue(
          ({
            required title,
            required defaultName,
            required filterLabel,
            required extension,
            initialDirectory,
          }) => saveDialog(),
        ),
      ],
    );
    c = appContainer(tester);
    await openFile(tester, 'a.pgrid');
    addGroup('x');
    await tester.pumpAndSettle();
  }

  Future<void> waitWritten(WidgetTester tester, HeldProjectWrite hold) =>
      pollUntilPumped(
        tester,
        () => hold.written.isCompleted,
        reason: 'the save to be written',
      );

  /// A save of the open project that is held before it lands.
  Future<HeldProjectWrite> holdSave(
    WidgetTester tester, {
    FileSystemException? error,
  }) async {
    final hold = HeldProjectWrite(error: error);
    unawaited(hold.run(project().saveProject));
    await waitWritten(tester, hold);
    return hold;
  }

  Future<void> waitForQuestion(WidgetTester tester) async {
    await pollUntilPumped(
      tester,
      () => find.text('Unsaved changes').evaluate().isNotEmpty,
      reason: 'the unsaved changes question',
    );
    await tester.pumpAndSettle();
  }

  Future<void> waitForClose(WidgetTester tester) => pollUntilPumped(
    tester,
    () => windowCalls.contains('destroy'),
    reason: 'the window to be destroyed',
  );

  Future<void> press(WidgetTester tester, String button) async {
    await passPressGuard(tester);
    await tester.tap(find.text(button), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// Presses Save in the question; its write is held.
  Future<HeldProjectWrite> pressSaveAndHold(WidgetTester tester) async {
    final hold = HeldProjectWrite();
    IOOverrides.global = hold;
    addTearDown(() => IOOverrides.global = null);
    await press(tester, 'Save');
    await waitWritten(tester, hold);
    IOOverrides.global = null;
    return hold;
  }

  /// The native menu bar the app builds on macOS talks to this channel.
  void mockNativeMenu(WidgetTester tester) {
    const menu = MethodChannel('flutter/menu');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(menu, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(menu, null));
  }

  /// Asks the app whether macOS may end it. The answer comes only when the
  /// user gave his.
  void quit(WidgetTester tester, void Function(Object? answer) onAnswer) =>
      unawaited(
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'projector_grid/quit',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('confirmQuit'),
          ),
          (reply) =>
              onAnswer(const StandardMethodCodec().decodeEnvelope(reply!)),
        ),
      );

  testWidgets('a close waits for the save and asks nothing', (tester) async {
    await pump(tester);
    final hold = await holdSave(tester);
    await sendWindowEvent(tester, 'close');
    expect(find.text('Unsaved changes'), findsNothing);
    expect(windowCalls, isNot(contains('destroy')));

    hold.finish.complete();
    await waitForClose(tester);
    expect(find.text('Unsaved changes'), findsNothing);
    expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
  });

  testWidgets('a close asks about a change made during the save', (
    tester,
  ) async {
    await pump(tester);
    final hold = await holdSave(tester);
    addGroup('y');
    await sendWindowEvent(tester, 'close');
    hold.finish.complete();
    await waitForQuestion(tester);
    expect(windowCalls, isNot(contains('destroy')));

    await press(tester, 'Save');
    await waitForClose(tester);
    expect(groupsIn('a.pgrid'), ['a.pgrid', 'x', 'y']);
  });

  testWidgets('a save that fails keeps the window open', (tester) async {
    await pump(tester);
    final hold = await holdSave(
      tester,
      error: const FileSystemException('disk is gone'),
    );
    await sendWindowEvent(tester, 'close');
    hold.finish.complete();
    await pollUntilPumped(
      tester,
      () => find.text('Project not saved').evaluate().isNotEmpty,
      reason: 'the failure dialog',
    );
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsNothing);
    expect(windowCalls, isNot(contains('destroy')));
    expect(c.read(projectStateProvider).isDirty, isTrue);
  });

  testWidgets('a close with no save under way is not held up', (tester) async {
    await pump(tester);
    await tester.runAsync(project().saveProject);
    await tester.pumpAndSettle();
    await sendWindowEvent(tester, 'close');
    expect(windowCalls, contains('destroy'));
  });

  testWidgets('the macOS quit waits for the save too', (tester) async {
    mockNativeMenu(tester);
    await pump(tester);
    final hold = await holdSave(tester);
    Object? answer;
    quit(tester, (reply) => answer = reply);
    await tester.pumpAndSettle();
    expect(answer, isNull);

    hold.finish.complete();
    await pollUntilPumped(
      tester,
      () => answer != null,
      reason: 'the answer to the quit',
    );
    expect(answer, isTrue);
    expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  int destroyed() => windowCalls.where((call) => call == 'destroy').length;

  Future<void> pressExit(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  group('a second close', () {
    testWidgets('while the save is waited for closes once', (tester) async {
      await pump(tester);
      final hold = await holdSave(tester);
      await sendWindowEvent(tester, 'close');
      await sendWindowEvent(tester, 'close');
      await pressExit(tester);
      hold.finish.complete();
      await waitForClose(tester);
      await tester.pumpAndSettle();
      expect(destroyed(), 1);
    });

    testWidgets('while the save is waited for asks once', (tester) async {
      await pump(tester);
      final hold = await holdSave(tester);
      addGroup('y');
      await sendWindowEvent(tester, 'close');
      await sendWindowEvent(tester, 'close');
      await pressExit(tester);
      hold.finish.complete();
      await waitForQuestion(tester);
      expect(find.text('Unsaved changes'), findsOneWidget);

      await press(tester, 'Cancel');
      expect(find.text('Unsaved changes'), findsNothing);
      expect(destroyed(), 0);

      // Closing works again.
      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      await press(tester, 'Discard');
      await waitForClose(tester);
      expect(destroyed(), 1);
    });

    testWidgets('while the question is open does not ask again', (
      tester,
    ) async {
      await pump(tester);
      await sendWindowEvent(tester, 'close');
      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      await press(tester, 'Cancel');
      expect(find.text('Unsaved changes'), findsNothing);
    });

    testWidgets('works after a save that failed', (tester) async {
      await pump(tester);
      final hold = await holdSave(
        tester,
        error: const FileSystemException('disk is gone'),
      );
      await sendWindowEvent(tester, 'close');
      await sendWindowEvent(tester, 'close');
      hold.finish.complete();
      await pollUntilPumped(
        tester,
        () => find.text('Project not saved').evaluate().isNotEmpty,
        reason: 'the failure dialog',
      );
      await tester.pumpAndSettle();
      await press(tester, 'Cancel');
      expect(find.byType(Dialog), findsNothing);

      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      await press(tester, 'Save');
      await waitForClose(tester);
      expect(destroyed(), 1);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });

    testWidgets('by the macOS quit gets the answer of the first one', (
      tester,
    ) async {
      mockNativeMenu(tester);
      await pump(tester);
      final hold = await holdSave(tester);
      addGroup('y');
      final answers = <Object?>[];
      quit(tester, answers.add);
      quit(tester, answers.add);
      await sendWindowEvent(tester, 'close');
      hold.finish.complete();
      await waitForQuestion(tester);
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(answers, isEmpty);

      await press(tester, 'Cancel');
      expect(answers, [false, false]);
      quit(tester, answers.add);
      await tester.pumpAndSettle();
      await press(tester, 'Discard');
      await tester.pumpAndSettle();
      expect(answers, [false, false, true]);
      expect(destroyed(), 0, reason: 'macOS ends the app after the answer');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('the question takes no press meant for something else:', () {
    Future<void> newProject(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    Future<void> repeatEnter(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    /// [pressSave] answers the question with Save. The project changes during
    /// the write, so a second question comes.
    Future<void> secondQuestion(
      WidgetTester tester,
      Future<void> Function() pressSave,
    ) async {
      final hold = HeldProjectWrite();
      IOOverrides.global = hold;
      addTearDown(() => IOOverrides.global = null);
      await passPressGuard(tester);
      await pressSave();
      await waitWritten(tester, hold);
      IOOverrides.global = null;
      addGroup('y');
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsNothing);
      hold.finish.complete();
      await pollUntilPumped(
        tester,
        () => find.text('Unsaved changes').evaluate().isNotEmpty,
        reason: 'the second question',
      );
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('an Enter still held when it opens', (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await newProject(tester);
      expect(find.text('Unsaved changes'), findsOneWidget);
      await repeatEnter(tester);
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(groupsIn('a.pgrid'), ['a.pgrid']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    });

    testWidgets('an Enter held on Save does not answer the next one', (
      tester,
    ) async {
      await pump(tester);
      await newProject(tester);
      await secondQuestion(
        tester,
        () => tester.sendKeyDownEvent(LogicalKeyboardKey.enter),
      );
      await repeatEnter(tester);
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      // A press of its own answers.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pollUntilPumped(
        tester,
        () => c.read(projectStateProvider).currentFilePath == null,
        reason: 'the new project',
      );
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x', 'y']);
    });

    testWidgets('a double click on Save does not answer the next one', (
      tester,
    ) async {
      await pump(tester);
      await newProject(tester);
      final spot = tester.getCenter(find.widgetWithText(FilledButton, 'Save'));
      Future<void> click() => tester.tapAt(spot, kind: PointerDeviceKind.mouse);
      await secondQuestion(tester, click);
      expect(tester.getCenter(find.widgetWithText(FilledButton, 'Save')), spot);
      await click();
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });
  });

  /// What a close waits for while the projectors are put back.
  _SlowRelease slowRelease() {
    final slow = _SlowRelease();
    c.read(warpWindowCloseGuardProvider).register(slow);
    return slow;
  }

  /// Real time for whatever would close the window too early.
  Future<void> breathe(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
    }
  }

  group('nothing is left behind when the app ends:', () {
    testWidgets('a save pressed while Save of the question is written', (
      tester,
    ) async {
      await pump(tester);
      await sendWindowEvent(tester, 'close');
      final first = await pressSaveAndHold(tester);
      final second = HeldProjectWrite();
      unawaited(second.run(project().saveProject));
      first.finish.complete();
      await waitWritten(tester, second);
      await breathe(tester);
      expect(destroyed(), 0);

      second.finish.complete();
      await waitForClose(tester);
      expect(find.text('Unsaved changes'), findsNothing);
      expect(destroyed(), 1);
    });

    testWidgets('a Save As that is written while Discard is answered', (
      tester,
    ) async {
      await pump(tester);
      final dialog = Completer<String?>();
      saveDialog = () => dialog.future;
      final hold = HeldProjectWrite();
      unawaited(hold.run(project().saveProjectAs));
      await sendWindowEvent(tester, 'close');
      dialog.complete(at('copy.pgrid'));
      await waitWritten(tester, hold);
      await press(tester, 'Discard');
      await breathe(tester);
      expect(destroyed(), 0);

      hold.finish.complete();
      await waitForClose(tester);
      expect(groupsIn('copy.pgrid'), ['a.pgrid', 'x']);
    });

    testWidgets('a change made while the projectors are put back', (
      tester,
    ) async {
      await pump(tester);
      final slow = slowRelease();
      await sendWindowEvent(tester, 'close');
      await press(tester, 'Discard');
      expect(slow.waits, isTrue);
      addGroup('y');
      slow.gate.complete();
      await waitForQuestion(tester);
      expect(destroyed(), 0);

      await press(tester, 'Cancel');
      expect(destroyed(), 0);
      // Closing works again, and saves the change.
      await sendWindowEvent(tester, 'close');
      await press(tester, 'Save');
      await waitForClose(tester);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x', 'y']);
      expect(destroyed(), 1);
    });

    testWidgets('what was discarded is not asked about again', (tester) async {
      await pump(tester);
      final slow = slowRelease();
      await sendWindowEvent(tester, 'close');
      await press(tester, 'Discard');
      slow.gate.complete();
      await waitForClose(tester);
      expect(find.text('Unsaved changes'), findsNothing);
    });

    testWidgets('a save begun while the projectors are put back', (
      tester,
    ) async {
      await pump(tester);
      final slow = slowRelease();
      await sendWindowEvent(tester, 'close');
      await press(tester, 'Discard');
      final hold = await holdSave(tester);
      slow.gate.complete();
      await breathe(tester);
      expect(destroyed(), 0);

      hold.finish.complete();
      await waitForClose(tester);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });

    testWidgets('a discarded change that could not be saved while the '
        'projectors are put back', (tester) async {
      await pump(tester);
      final slow = slowRelease();
      await sendWindowEvent(tester, 'close');
      await press(tester, 'Discard');
      final hold = await holdSave(
        tester,
        error: const FileSystemException('disk is gone'),
      );
      hold.finish.complete();
      final failure = find.text('Project not saved');
      await pollUntilPumped(
        tester,
        () => failure.evaluate().isNotEmpty,
        reason: 'the failure',
      );
      await tester.pumpAndSettle();
      await press(tester, 'Cancel');
      expect(failure, findsNothing);

      slow.gate.complete();
      await waitForQuestion(tester);
      expect(destroyed(), 0);
      await press(tester, 'Save');
      await waitForClose(tester);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });

    testWidgets('the macOS quit asks about a change made while the projectors '
        'are put back', (tester) async {
      mockNativeMenu(tester);
      await pump(tester);
      final slow = slowRelease();
      final answers = <Object?>[];
      quit(tester, answers.add);
      await tester.pumpAndSettle();
      await press(tester, 'Discard');
      addGroup('y');
      slow.gate.complete();
      await waitForQuestion(tester);
      expect(answers, isEmpty);
      await press(tester, 'Cancel');
      expect(answers, [false]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  testWidgets('asked again after Alignment mode was left: the projectors are '
      'put back once', (tester) async {
    final fake = FakeProtocolService()
      ..rawResponses.addAll({
        'QSH': '0',
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.5',
        'QVX:SEFS2': 'SEFS2=0.5',
      });
    windowCalls = await pumpApp(
      tester,
      fake,
      overrides: [
        desktopNotificationServiceProvider.overrideWithValue(
          _NoNotifications(),
        ),
      ],
    );
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await tester.pumpAndSettle();
    await c.read(alignmentProvider.notifier).enter();
    await tester.pumpAndSettle();
    fake.sentCommands.clear();
    final hold = fake.holdCommands[node('2').ipAddress] = Completer<void>();

    await sendWindowEvent(tester, 'close');
    await passPressGuard(tester);
    await tester.tap(find.text('Discard'), kind: PointerDeviceKind.mouse);
    // Not until it settles: a spinner runs while projectors are put back.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(destroyed(), 0);
    addGroup('y');
    hold.complete();
    await waitForQuestion(tester);
    final restored = [...fake.sentCommands];
    expect(restored, contains((node('2').ipAddress, 'VXX:SEFS1=0.5')));

    await press(tester, 'Discard');
    await waitForClose(tester);
    expect(fake.sentCommands, restored);
    expect(destroyed(), 1);
  });

  group('Save in the question', () {
    testWidgets('a change made during its write is asked about', (
      tester,
    ) async {
      await pump(tester);
      await sendWindowEvent(tester, 'close');
      await waitForQuestion(tester);
      final hold = await pressSaveAndHold(tester);
      addGroup('y');
      hold.finish.complete();
      await waitForQuestion(tester);
      expect(windowCalls, isNot(contains('destroy')));

      await press(tester, 'Discard');
      await waitForClose(tester);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });

    testWidgets('a changed project opened during its write is asked about', (
      tester,
    ) async {
      await pump(tester);
      await sendWindowEvent(tester, 'close');
      await waitForQuestion(tester);
      final hold = await pressSaveAndHold(tester);
      await openFile(tester, 'b.pgrid');
      addGroup('y');
      hold.finish.complete();
      await waitForQuestion(tester);
      expect(windowCalls, isNot(contains('destroy')));

      await press(tester, 'Save');
      await waitForClose(tester);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
      expect(groupsIn('b.pgrid'), ['b.pgrid', 'y']);
    });

    testWidgets('before New Project: a change made during its write is asked '
        'about', (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await waitForQuestion(tester);
      final hold = await pressSaveAndHold(tester);
      addGroup('y');
      hold.finish.complete();
      await waitForQuestion(tester);

      await press(tester, 'Cancel');
      expect(c.read(projectStateProvider).currentFilePath, at('a.pgrid'));
      expect(c.read(projectStateProvider).isDirty, isTrue);
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    });
  });
}
