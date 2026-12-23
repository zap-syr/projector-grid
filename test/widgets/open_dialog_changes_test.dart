import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_read.dart';
import '../helpers/poll.dart';
import '../helpers/press_guard.dart';
import '../helpers/test_config_dir.dart';

/// The Open dialog is a window of its own and does not block the app, so the
/// project can change after the unsaved changes question was answered.
void main() {
  final configDir = useTempConfigDir();
  // The File menu overflows with the wide test font.
  setUpAll(loadAppFonts);

  late ProviderContainer c;

  /// The Open dialog that is up, one per call.
  late List<Completer<String?>> dialogs;
  late List<Object?> menus;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';

  void write(String name) => File(at(name)).writeAsStringSync(
    jsonEncode({
      'version': 2,
      'groups': [
        {'id': name, 'name': name, 'color': 0},
      ],
      'nodes': [],
    }),
  );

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

  /// The open file, its groups and the changed mark.
  String shown() {
    final state = c.read(projectStateProvider);
    final groups = [
      for (final g in c.read(workspaceProvider.notifier).groups) g.id,
    ];
    return '${projectFileName(state.currentFilePath!)}: ${groups.join(' ')}'
        '${state.isDirty ? ', changed' : ''}';
  }

  /// The app with `a.pgrid` open.
  Future<void> pump(WidgetTester tester) async {
    dialogs = [];
    menus = [];
    // The native menu bar the app builds on macOS talks to this channel.
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
      if (call.method == 'Menu.setMenus') {
        menus = (call.arguments as Map)['0'] as List<Object?>;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
    );
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        projectOpenDialogProvider.overrideWithValue(({
          required title,
          required filterLabel,
          required extension,
        }) {
          final dialog = Completer<String?>();
          dialogs.add(dialog);
          return dialog.future;
        }),
        projectSaveDialogProvider.overrideWithValue(
          ({
            required title,
            required defaultName,
            required filterLabel,
            required extension,
            initialDirectory,
          }) => throw StateError('no test here saves to a new file'),
        ),
      ],
    );
    c = appContainer(tester);
    for (final name in ['a.pgrid', 'b.pgrid', 'c.pgrid']) {
      write(name);
    }
    await tester.runAsync(
      () => c.read(projectStateProvider.notifier).openProject(at('a.pgrid')),
    );
    await tester.pumpAndSettle();
  }

  /// Ctrl with [key], without it the one of Open.
  Future<void> shortcut(WidgetTester tester, [LogicalKeyboardKey? key]) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key ?? LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> topMenu(WidgetTester tester) async {
    for (final label in ['File', 'Open Project']) {
      await tester.tap(find.text(label), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }
  }

  Future<void> macMenu(WidgetTester tester, [String? label]) async {
    int? idOf(List<Object?> items) {
      for (final raw in items) {
        final item = raw as Map<Object?, Object?>;
        if (item['label'] == (label ?? 'Open\u2026')) return item['id'] as int;
        final children = item['children'] as List<Object?>?;
        final id = children == null ? null : idOf(children);
        if (id != null) return id;
      }
      return null;
    }

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.menu.name,
      SystemChannels.menu.codec.encodeMethodCall(
        MethodCall('Menu.selectedCallback', idOf(menus)),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  /// Answers the Open dialog and lets what follows read and write its files.
  Future<void> pick(WidgetTester tester, String? name) async {
    dialogs.last.complete(name == null ? null : at(name));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> press(WidgetTester tester, String button) async {
    await passPressGuard(tester);
    await tester.tap(find.text(button), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> waitForFile(WidgetTester tester, String name) => pollUntilPumped(
    tester,
    () => c.read(projectStateProvider).currentFilePath == at(name),
    reason: '$name to be open',
  );

  final question = find.text('Unsaved changes');

  Future<void> waitForQuestion(WidgetTester tester) async {
    await pollUntilPumped(
      tester,
      () => question.evaluate().isNotEmpty,
      reason: 'the question',
    );
    await tester.pumpAndSettle();
  }

  for (final (name, openDialog, platform) in [
    ('the shortcut', shortcut, TargetPlatform.windows),
    ('the top menu', topMenu, TargetPlatform.windows),
    ('the macOS menu', macMenu, TargetPlatform.macOS),
  ]) {
    testWidgets('$name: a change made while the dialog is up is asked about, '
        'Cancel keeps the project', (tester) async {
      await pump(tester);
      File(at('bad.pgrid')).writeAsStringSync('{not json');
      await openDialog(tester);
      expect(dialogs, hasLength(1));
      expect(question, findsNothing);
      addGroup('x');
      await pick(tester, 'bad.pgrid');

      expect(shown(), 'a.pgrid: a.pgrid x, changed');
      expect(question, findsOneWidget);
      await press(tester, 'Cancel');
      expect(shown(), 'a.pgrid: a.pgrid x, changed');
      // It would not read, so a dialog would say so.
      expect(find.byType(Dialog), findsNothing);
      expect(dialogs, hasLength(1));
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('Discard then opens the file', (tester) async {
    await pump(tester);
    await shortcut(tester);
    addGroup('x');
    await pick(tester, 'b.pgrid');
    await press(tester, 'Discard');
    await waitForFile(tester, 'b.pgrid');
    expect(shown(), 'b.pgrid: b.pgrid');
    expect(groupsIn('a.pgrid'), ['a.pgrid']);
  });

  testWidgets('Save then saves the change and opens the file', (tester) async {
    await pump(tester);
    await shortcut(tester);
    addGroup('x');
    await pick(tester, 'b.pgrid');
    await press(tester, 'Save');
    await waitForFile(tester, 'b.pgrid');
    expect(shown(), 'b.pgrid: b.pgrid');
    expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
  });

  testWidgets('changes already discarded are not asked about again', (
    tester,
  ) async {
    await pump(tester);
    addGroup('x');
    await shortcut(tester);
    await press(tester, 'Discard');
    await pick(tester, 'b.pgrid');
    expect(question, findsNothing);
    expect(shown(), 'b.pgrid: b.pgrid');
  });

  testWidgets('a change after the Discard is asked about', (tester) async {
    await pump(tester);
    addGroup('x');
    await shortcut(tester);
    await press(tester, 'Discard');
    addGroup('y');
    await pick(tester, 'b.pgrid');
    expect(shown(), 'a.pgrid: a.pgrid x y, changed');
    expect(question, findsOneWidget);
  });

  testWidgets('without a change nothing is asked', (tester) async {
    await pump(tester);
    await shortcut(tester);
    await pick(tester, 'b.pgrid');
    expect(question, findsNothing);
    expect(shown(), 'b.pgrid: b.pgrid');
  });

  testWidgets('a cancelled dialog asks nothing', (tester) async {
    await pump(tester);
    await shortcut(tester);
    addGroup('x');
    await pick(tester, null);
    expect(question, findsNothing);
    expect(shown(), 'a.pgrid: a.pgrid x, changed');
  });

  testWidgets('a project opened and changed while the dialog is up is asked '
      'about', (tester) async {
    await pump(tester);
    addGroup('x');
    await shortcut(tester);
    await press(tester, 'Discard');
    await tester.runAsync(
      () => c.read(projectStateProvider.notifier).openProject(at('c.pgrid')),
    );
    addGroup('y');
    await pick(tester, 'b.pgrid');
    expect(shown(), 'c.pgrid: c.pgrid y, changed');
    expect(question, findsOneWidget);
  });

  /// Opens the menu item of `b.pgrid` under Open Recent; the read of the file
  /// is held. With [discard] the project is changed before, and that change
  /// discarded.
  Future<HeldProjectRead> startRecent(
    WidgetTester tester, {
    bool discard = false,
  }) async {
    await pump(tester);
    for (final name in ['b.pgrid', 'a.pgrid']) {
      await tester.runAsync(
        () => c.read(projectStateProvider.notifier).openProject(at(name)),
      );
    }
    if (discard) addGroup('x');
    await tester.pumpAndSettle();
    final hold = HeldProjectRead();
    IOOverrides.global = hold;
    addTearDown(() => IOOverrides.global = null);
    if (debugDefaultTargetPlatformOverride == TargetPlatform.macOS) {
      await macMenu(tester, 'b.pgrid');
    } else {
      for (final label in ['File', 'Open Recent', 'b.pgrid']) {
        await tester.tap(find.text(label), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }
    }
    if (discard) await press(tester, 'Discard');
    await pollUntilPumped(
      tester,
      () => hold.read.isCompleted,
      reason: 'the file to be read',
    );
    IOOverrides.global = null;
    return hold;
  }

  for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
    testWidgets('Open Recent: a change made while the file is read is asked '
        'about', (tester) async {
      final hold = await startRecent(tester);
      addGroup('x');
      hold.finish.complete();
      await waitForQuestion(tester);
      expect(shown(), 'a.pgrid: a.pgrid x, changed');

      await press(tester, 'Save');
      await waitForFile(tester, 'b.pgrid');
      expect(shown(), 'b.pgrid: b.pgrid');
      expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('Open Recent: without a change nothing is asked', (tester) async {
    final hold = await startRecent(tester);
    hold.finish.complete();
    await waitForFile(tester, 'b.pgrid');
    expect(question, findsNothing);
  });

  testWidgets('a discarded change that could not be saved while the file is '
      'read is asked about again', (tester) async {
    final hold = await startRecent(tester, discard: true);
    // In the way of the temp file of the save.
    final blocked = Directory(at('a.pgrid.tmp'))..createSync();
    await shortcut(tester, LogicalKeyboardKey.keyS);
    final failure = find.text('Project not saved');
    await pollUntilPumped(
      tester,
      () => failure.evaluate().isNotEmpty,
      reason: 'the failure',
    );
    await tester.pumpAndSettle();
    await press(tester, 'Cancel');
    expect(failure, findsNothing);

    hold.finish.complete();
    await waitForQuestion(tester);
    expect(shown(), 'a.pgrid: a.pgrid x, changed');
    blocked.deleteSync();
    await press(tester, 'Save');
    await waitForFile(tester, 'b.pgrid');
    expect(groupsIn('a.pgrid'), ['a.pgrid', 'x']);
  });
}
