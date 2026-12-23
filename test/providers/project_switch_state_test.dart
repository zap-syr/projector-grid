import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/edit_history_status_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_write.dart';
import '../helpers/test_config_dir.dart';

/// What replaces the first project.
enum _Next { other, fresh }

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;

  /// What the save dialog answers.
  late Future<String?> Function() saveDialog;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);

  Map<String, Object> content(String letter, String ip) => {
    'version': 2,
    'groups': [
      {'id': 'g$letter', 'name': 'Group $letter', 'color': 0},
    ],
    'nodes': [
      {
        'id': 'n$letter',
        'name': 'Projector $letter',
        'ipAddress': ip,
        'port': 1024,
        'login': 'a',
        'password': 'b',
        'x': 40.0,
        'y': 40.0,
        'groupId': 'g$letter',
      },
    ],
    'scheduledTasks': [
      {
        'id': 't$letter',
        'name': 'Task $letter',
        'command': 'POF',
        'commandLabel': 'Power off',
        'target': 'group',
        'targetGroupIds': ['g$letter'],
        'scheduleType': 'daily',
        'timeOfDay': '22:30',
      },
    ],
  };

  /// What the file [name] holds: projectors / groups / tasks.
  String file(String name) {
    final f = File(at(name));
    if (!f.existsSync()) return 'no file';
    final json = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    String ids(String key) =>
        [for (final e in json[key] as List) (e as Map)['id']].join(' ');
    final tasks = [
      for (final t in json['scheduledTasks'] as List)
        '${(t as Map)['id']} ${t['enabled'] == false ? 'off' : 'on'}',
    ];
    return [ids('nodes'), ids('groups'), tasks.join(' ')].join(' / ');
  }

  /// What the window shows: `<file> <changed> | projectors / groups / tasks`.
  /// The title is made of the file and the changed mark.
  String shown() {
    final state = c.read(projectStateProvider);
    final path = state.currentFilePath;
    final name = path == null ? 'untitled' : projectFileName(path);
    final nodes = [for (final n in c.read(workspaceProvider)) n.id];
    final groups = [for (final g in workspace().groups) g.id];
    final tasks = [
      for (final t in c.read(scheduledTasksProvider))
        '${t.id} ${t.enabled ? 'on' : 'off'}',
    ];
    return '$name${state.isDirty ? ' changed' : ''} | '
        '${nodes.join(' ')} / ${groups.join(' ')} / ${tasks.join(' ')}';
  }

  /// The failure the window would show: `<kind> <file>`.
  String failure() {
    final failure = c.read(projectStateProvider).failure;
    if (failure == null) return 'none';
    return '${failure.kind.name} ${projectFileName(failure.path)}';
  }

  String recent() => [
    for (final p in c.read(projectStateProvider).recentProjects)
      projectFileName(p),
  ].join(' ');

  void addGroup(String id) =>
      workspace().addGroup(ProjectorGroup(id: id, name: id, color: 0));

  Future<void> openFile(String name) async {
    await project().openProject(at(name));
    await pumpEventQueue();
  }

  Future<void> switchTo(_Next next) async {
    switch (next) {
      case _Next.other:
        await openFile('b.pgrid');
      case _Next.fresh:
        project().newProject();
        await pumpEventQueue();
    }
  }

  /// Gives [save] real time to end; one that waits for another save does not.
  Future<void> letRun(Future<void> save) => Future.any([
    save,
    Future<void>.delayed(const Duration(milliseconds: 300)),
  ]);

  setUp(() async {
    File(at('a.pgrid')).writeAsStringSync(jsonEncode(content('A', '10.0.0.1')));
    File(at('b.pgrid')).writeAsStringSync(jsonEncode(content('B', '10.0.9.1')));
    saveDialog = () async => at('new.pgrid');
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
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
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
    await openFile('a.pgrid');
  });

  const a = 'nA / gA / tA on';
  const b = 'nB / gB / tB on';
  const nothing = ' /  / ';

  for (final (next, name, opened, saved) in [
    (_Next.other, 'another project', 'b.pgrid | $b', b),
    (_Next.fresh, 'a new project', 'untitled | $nothing', nothing),
  ]) {
    final target = next == _Next.other ? 'b.pgrid' : 'new.pgrid';

    group('undo and redo after $name', () {
      test('undo brings nothing back from the project before', () async {
        addGroup('x');
        await switchTo(next);
        final can = c.read(editHistoryStatusProvider).canUndo;
        workspace().undo();
        final undone = shown();
        await project().saveProject();
        expect(
          {
            'can undo': can,
            'after undo': undone,
            'a.pgrid': file('a.pgrid'),
            target: file(target),
          },
          {
            'can undo': false,
            'after undo': opened,
            'a.pgrid': a,
            target: saved,
          },
        );
      });

      test('undo, then redo: the project is as it was opened', () async {
        addGroup('x');
        await switchTo(next);
        workspace()
          ..undo()
          ..redo();
        final redone = shown();
        await project().saveProject();
        expect(
          {'after redo': redone, target: file(target)},
          {'after redo': opened, target: saved},
        );
      });

      test('redo brings nothing back from the project before', () async {
        addGroup('x');
        workspace().undo();
        await switchTo(next);
        final can = c.read(editHistoryStatusProvider).canRedo;
        workspace().redo();
        final redone = shown();
        await project().saveProject();
        expect(
          {'can redo': can, 'after redo': redone, target: file(target)},
          {'can redo': false, 'after redo': opened, target: saved},
        );
      });
    });

    // The project after the switch, with one group added.
    final (changed, changedFile) = next == _Next.other
        ? ('b.pgrid changed | nB / gB y / tB on', 'nB / gB y / tB on')
        : ('untitled changed |  / y / ', ' / y / ');

    group('a save that ends after $name', () {
      for (final (kind, save, written) in [
        ('Save', () => project().saveProject(), 'a.pgrid'),
        ('Save As', () => project().saveProjectAs(), 'copy.pgrid'),
      ]) {
        test('$kind: each project stays in its own file', () async {
          addGroup('x');
          saveDialog = () async => at('copy.pgrid');
          final hold = HeldProjectWrite();
          final saving = hold.run(save);
          await hold.written.future;
          await switchTo(next);
          final during = shown();
          hold.finish.complete();
          await saving;
          final after = shown();
          final recentAfter = recent().split(' ').first;
          addGroup('y');
          final edited = shown();
          saveDialog = () async => at('new.pgrid');
          await project().saveProject();
          expect(
            {
              'during': during,
              'after the write': after,
              'first in Recent': recentAfter,
              'after a change': edited,
              written: file(written),
              target: file(target),
            },
            {
              'during': opened,
              'after the write': opened,
              'first in Recent': written,
              'after a change': changed,
              written: 'nA / gA x / tA on',
              target: changedFile,
            },
          );
        });

        test('$kind: a change made in the new one meanwhile stays', () async {
          saveDialog = () async => at('copy.pgrid');
          final hold = HeldProjectWrite();
          final saving = hold.run(save);
          await hold.written.future;
          await switchTo(next);
          addGroup('y');
          hold.finish.complete();
          await saving;
          final after = shown();
          final can = c.read(editHistoryStatusProvider).canUndo;
          workspace().undo();
          expect(
            {
              'after the write': after,
              'can undo': can,
              'after undo': shown().replaceFirst(' changed', ''),
            },
            {
              'after the write': changed,
              'can undo': true,
              'after undo': opened,
            },
          );
        });

        test('$kind that fails: shown as one of the closed project', () async {
          addGroup('x');
          saveDialog = () async => at('copy.pgrid');
          final before = file(written);
          final hold = HeldProjectWrite(
            error: const FileSystemException('disk is gone'),
          );
          final saving = hold.run(save);
          await hold.written.future;
          await switchTo(next);
          hold.finish.complete();
          final result = await saving;
          expect(
            {
              'saved': result,
              'failure': failure(),
              'shown': shown(),
              written: file(written),
            },
            {
              'saved': false,
              'failure': 'saveClosedProject $written',
              'shown': opened,
              written: before,
            },
          );
        });
      }

      for (final chosen in ['a.pgrid', 'copy.pgrid']) {
        test('Save As with its dialog still open, answered with $chosen: '
            'nothing is written', () async {
          addGroup('x');
          final dialog = Completer<String?>();
          saveDialog = () => dialog.future;
          final before = file(chosen);
          final bytes = chosen == 'a.pgrid'
              ? File(at(chosen)).readAsBytesSync()
              : null;
          final saving = project().saveProjectAs();
          await switchTo(next);
          dialog.complete(at(chosen));
          final result = await saving;
          expect(
            {
              'after the dialog': shown(),
              'saved': result,
              'failure': failure(),
              chosen: file(chosen),
            },
            {
              'after the dialog': opened,
              'saved': false,
              'failure': next == _Next.other
                  ? 'saveAsAfterOpen $chosen'
                  : 'saveAsAfterNew $chosen',
              chosen: before,
            },
          );
          if (bytes != null) {
            expect(File(at(chosen)).readAsBytesSync(), bytes);
          }
        });
      }

      test('a Save As dialog that is cancelled then says nothing', () async {
        final dialog = Completer<String?>();
        saveDialog = () => dialog.future;
        final saving = project().saveProjectAs();
        await switchTo(next);
        dialog.complete(null);
        await saving;
        expect((shown(), failure()), (opened, 'none'));
      });
    });
  }

  group('the same file opened again', () {
    test('leaves nothing to undo or redo', () async {
      addGroup('x');
      addGroup('y');
      workspace().undo();
      await openFile('a.pgrid');
      final can = c.read(editHistoryStatusProvider);
      workspace().undo();
      expect(
        {'can': can, 'shown': shown()},
        {'can': (canUndo: false, canRedo: false), 'shown': 'a.pgrid | $a'},
      );
    });

    test('during its save: shows what was saved', () async {
      addGroup('x');
      final hold = HeldProjectWrite();
      final saving = hold.run(() => project().saveProject());
      await hold.written.future;
      final opening = openFile('a.pgrid');
      await letRun(opening);
      hold.finish.complete();
      await saving;
      await opening;
      expect(
        {'shown': shown(), 'a.pgrid': file('a.pgrid')},
        {
          'shown': 'a.pgrid | nA / gA x / tA on',
          'a.pgrid': 'nA / gA x / tA on',
        },
      );
    });

    test('with a Save As dialog open: nothing is written', () async {
      addGroup('x');
      final dialog = Completer<String?>();
      saveDialog = () => dialog.future;
      final saving = project().saveProjectAs();
      await openFile('a.pgrid');
      dialog.complete(at('copy.pgrid'));
      await saving;
      expect(
        {
          'shown': shown(),
          'failure': failure(),
          'copy.pgrid': file('copy.pgrid'),
        },
        {
          'shown': 'a.pgrid | $a',
          'failure': 'saveAsAfterOpen copy.pgrid',
          'copy.pgrid': 'no file',
        },
      );
    });
  });

  group('an open that fails keeps the project and its undo:', () {
    final broken = content('B', '10.0.9.1');
    for (final (what, text) in <(String, String?)>[
      ('a missing file', null),
      ('not JSON', '{not json'),
      (
        'projectors that cannot be read',
        jsonEncode({
          ...broken,
          'nodes': [
            {'id': 5},
          ],
        }),
      ),
      (
        'groups that cannot be read',
        jsonEncode({
          ...broken,
          'groups': [
            {'id': 5},
          ],
        }),
      ),
      (
        'tasks that cannot be read',
        jsonEncode({
          ...broken,
          'scheduledTasks': [
            {'id': 5},
          ],
        }),
      ),
    ]) {
      test(what, () async {
        addGroup('x');
        addGroup('y');
        workspace().undo();
        if (text != null) File(at('bad.pgrid')).writeAsStringSync(text);
        await openFile('bad.pgrid');
        final after = shown();
        final can = c.read(editHistoryStatusProvider);
        workspace().redo();
        final redone = shown();
        workspace()
          ..undo()
          ..undo();
        expect(
          {
            'after': after,
            'can': can,
            'redone': redone,
            'undone': shown(),
            'failure': failure(),
          },
          {
            'after': 'a.pgrid changed | nA / gA x / tA on',
            'can': (canUndo: true, canRedo: true),
            'redone': 'a.pgrid changed | nA / gA x y / tA on',
            'undone': 'a.pgrid changed | $a',
            'failure': text == null
                ? 'openMissing bad.pgrid'
                : 'openUnreadable bad.pgrid',
          },
        );
      });
    }
  });

  test(
    'a change made while a save is written stays marked as a change',
    () async {
      addGroup('x');
      final hold = HeldProjectWrite();
      final saving = hold.run(() => project().saveProject());
      await hold.written.future;
      addGroup('y');
      hold.finish.complete();
      await saving;
      expect(
        {'shown': shown(), 'a.pgrid': file('a.pgrid')},
        {
          'shown': 'a.pgrid changed | nA / gA x y / tA on',
          'a.pgrid': 'nA / gA x / tA on',
        },
      );
    },
  );

  group('two saves at once', () {
    test('Save twice: the newest content, no failure', () async {
      addGroup('x');
      final hold = HeldProjectWrite();
      final first = hold.run(() => project().saveProject());
      await hold.written.future;
      addGroup('y');
      final second = project().saveProject();
      await letRun(second);
      hold.finish.complete();
      final results = await Future.wait([first, second]);
      expect(
        {
          'saved': results,
          'failure': failure(),
          'shown': shown(),
          'a.pgrid': file('a.pgrid'),
          'left over': File(at('a.pgrid.tmp')).existsSync(),
        },
        {
          'saved': [true, true],
          'failure': 'none',
          'shown': 'a.pgrid | nA / gA x y / tA on',
          'a.pgrid': 'nA / gA x y / tA on',
          'left over': false,
        },
      );
    });

    test('Save twice, the first one fails: the second is saved', () async {
      addGroup('x');
      final hold = HeldProjectWrite(
        error: const FileSystemException('disk is gone'),
      );
      final first = hold.run(() => project().saveProject());
      await hold.written.future;
      addGroup('y');
      final second = project().saveProject();
      await letRun(second);
      hold.finish.complete();
      expect(
        {
          'saved': await Future.wait([first, second]),
          'shown': shown(),
          'a.pgrid': file('a.pgrid'),
        },
        {
          'saved': [false, true],
          'shown': 'a.pgrid | nA / gA x y / tA on',
          'a.pgrid': 'nA / gA x y / tA on',
        },
      );
    });

    test('Save while the Save As dialog is open: both files', () async {
      addGroup('x');
      final dialog = Completer<String?>();
      saveDialog = () => dialog.future;
      final saveAs = project().saveProjectAs();
      await project().saveProject();
      addGroup('y');
      dialog.complete(at('copy.pgrid'));
      await saveAs;
      expect(
        {
          'shown': shown(),
          'a.pgrid': file('a.pgrid'),
          'copy.pgrid': file('copy.pgrid'),
        },
        {
          'shown': 'copy.pgrid | nA / gA x y / tA on',
          'a.pgrid': 'nA / gA x / tA on',
          'copy.pgrid': 'nA / gA x y / tA on',
        },
      );
    });

    test('Save As that ends during a Save: the new name stays', () async {
      addGroup('x');
      final hold = HeldProjectWrite();
      final save = hold.run(() => project().saveProject());
      await hold.written.future;
      saveDialog = () async => at('copy.pgrid');
      addGroup('y');
      await project().saveProjectAs();
      hold.finish.complete();
      await save;
      expect(
        {
          'shown': shown(),
          'a.pgrid': file('a.pgrid'),
          'copy.pgrid': file('copy.pgrid'),
        },
        {
          'shown': 'copy.pgrid | nA / gA x y / tA on',
          'a.pgrid': 'nA / gA x / tA on',
          'copy.pgrid': 'nA / gA x y / tA on',
        },
      );
    });

    test(
      'Save that ends during a Save As: a change since stays marked',
      () async {
        addGroup('x');
        saveDialog = () async => at('copy.pgrid');
        final hold = HeldProjectWrite();
        final saveAs = hold.run(() => project().saveProjectAs());
        await hold.written.future;
        addGroup('y');
        await project().saveProject();
        hold.finish.complete();
        await saveAs;
        expect(
          {
            'shown': shown(),
            'a.pgrid': file('a.pgrid'),
            'copy.pgrid': file('copy.pgrid'),
          },
          {
            'shown': 'copy.pgrid changed | nA / gA x y / tA on',
            'a.pgrid': 'nA / gA x y / tA on',
            'copy.pgrid': 'nA / gA x / tA on',
          },
        );
      },
    );
  });
}
