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
import '../helpers/test_config_dir.dart';

/// Holds the last step of a project save, the rename of the written temp
/// file, until [finish] completes.
base class _HeldWrite extends IOOverrides {
  final written = Completer<void>();
  final finish = Completer<void>();

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('.pgrid.tmp') ? _HeldFile(file, this) : file;
  }
}

class _HeldFile implements File {
  _HeldFile(this._file, this._hold);

  final File _file;
  final _HeldWrite _hold;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _file.writeAsString(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );

  @override
  Future<File> rename(String newPath) async {
    _hold.written.complete();
    await _hold.finish.future;
    return _file.rename(newPath);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  void write(String name, String letter, String ip) =>
      File(at(name)).writeAsStringSync(
        jsonEncode({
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
        }),
      );

  /// What the file [name] holds.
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
    return '${path == null ? 'untitled' : projectFileName(path)}'
        '${state.isDirty ? ' changed' : ''} | '
        '${[c.read(workspaceProvider).map((n) => n.id).join(' '), workspace().groups.map((g) => g.id).join(' '), c.read(scheduledTasksProvider).map((t) => '${t.id} ${t.enabled ? 'on' : 'off'}').join(' ')].join(' / ')}';
  }

  void addGroup(String id) =>
      workspace().addGroup(ProjectorGroup(id: id, name: id, color: 0));

  Future<void> switchTo(_Next next) async {
    switch (next) {
      case _Next.other:
        await project().openProject(at('b.pgrid'));
      case _Next.fresh:
        project().newProject();
    }
    await pumpEventQueue();
  }

  setUp(() async {
    write('a.pgrid', 'A', '10.0.0.1');
    write('b.pgrid', 'B', '10.0.9.1');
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
    await project().openProject(at('a.pgrid'));
    await pumpEventQueue();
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
          final hold = _HeldWrite();
          final saving = IOOverrides.runWithIOOverrides(save, hold);
          await hold.written.future;
          await switchTo(next);
          final during = shown();
          hold.finish.complete();
          await saving;
          final after = shown();
          addGroup('y');
          final edited = shown();
          saveDialog = () async => at('new.pgrid');
          await project().saveProject();
          expect(
            {
              'during': during,
              'after the write': after,
              'after a change': edited,
              written: file(written),
              target: file(target),
            },
            {
              'during': opened,
              'after the write': opened,
              'after a change': changed,
              written: 'nA / gA x / tA on',
              target: changedFile,
            },
          );
        });
      }

      test('Save As with its dialog still open: the name is not used for the '
          'project opened since', () async {
        addGroup('x');
        final dialog = Completer<String?>();
        saveDialog = () => dialog.future;
        final saving = project().saveProjectAs();
        await switchTo(next);
        // The dialog offers the name of the file that was open.
        dialog.complete(at('a.pgrid'));
        await saving;
        expect(
          {'after the dialog': shown(), 'a.pgrid': file('a.pgrid')},
          {'after the dialog': opened, 'a.pgrid': a},
        );
      });
    });
  }

  test(
    'a change made while a save is written stays marked as a change',
    () async {
      addGroup('x');
      final hold = _HeldWrite();
      final saving = IOOverrides.runWithIOOverrides(
        () => project().saveProject(),
        hold,
      );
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
}
