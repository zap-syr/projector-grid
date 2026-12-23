import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_read.dart';
import '../helpers/held_project_write.dart';
import '../helpers/test_config_dir.dart';

/// Opening a file takes time: it waits for a save of the file and for the
/// disk. What changes meanwhile must not be lost without a question. Only
/// `openProject(path)` is called, without a way to ask, so the tests compile
/// where it does not take one yet.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';
  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);

  void addGroup(String id) =>
      workspace().addGroup(ProjectorGroup(id: id, name: id, color: 0));

  String groupsIn(String name) => [
    for (final g
        in (jsonDecode(File(at(name)).readAsStringSync()) as Map)['groups']
            as List)
      (g as Map)['id'],
  ].join(' ');

  /// The open file, its groups and the changed mark.
  String shown() {
    final state = c.read(projectStateProvider);
    final path = state.currentFilePath;
    return '${path == null ? 'untitled' : projectFileName(path)}: '
        '${[for (final g in workspace().groups) g.id].join(' ')}'
        '${state.isDirty ? ', changed' : ''}';
  }

  /// Starts to open [name] and stops when its content is read.
  Future<(HeldProjectRead, Future<void>)> startOpen(
    String name, {
    FileSystemException? error,
  }) async {
    final hold = HeldProjectRead(error: error);
    final opening = hold.run(() => project().openProject(at(name)));
    await hold.read.future;
    return (hold, opening);
  }

  /// Starts to save the open project and stops before the file is there.
  Future<(HeldProjectWrite, Future<bool>)> startSave({
    FileSystemException? error,
    Future<bool> Function()? save,
  }) async {
    final hold = HeldProjectWrite(error: error);
    final saving = hold.run(save ?? project().saveProject);
    await hold.written.future;
    return (hold, saving);
  }

  setUp(() async {
    for (final name in ['a', 'b', 'c']) {
      File(at('$name.pgrid')).writeAsStringSync(
        jsonEncode({
          'version': 2,
          'groups': [
            {'id': name, 'name': name, 'color': 0},
          ],
          'nodes': [],
        }),
      );
    }
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
    );
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
    await project().openProject(at('a.pgrid'));
  });

  test('a change made while another file is read keeps the project', () async {
    final (hold, opening) = await startOpen('b.pgrid');
    addGroup('mine');
    hold.finish.complete();
    await opening;
    expect(shown(), 'a.pgrid: a mine, changed');
  });

  test(
    'a change made and saved while another file is read: it opens',
    () async {
      final (hold, opening) = await startOpen('b.pgrid');
      addGroup('mine');
      await project().saveProject();
      hold.finish.complete();
      await opening;
      expect(shown(), 'b.pgrid: b');
      expect(groupsIn('a.pgrid'), 'a mine');
    },
  );

  test('a change made while the open waits for the save of the same file '
      'keeps the project', () async {
    addGroup('x');
    final (hold, saving) = await startSave();
    final opening = project().openProject(at('a.pgrid'));
    await pumpEventQueue();
    addGroup('mine');
    hold.finish.complete();
    await saving;
    await opening;
    expect(shown(), 'a.pgrid: a x mine, changed');
    expect(groupsIn('a.pgrid'), 'a x');
  });

  test('changes that were there before the open are not in its way', () async {
    addGroup('x');
    final (hold, opening) = await startOpen('b.pgrid');
    hold.finish.complete();
    await opening;
    expect(shown(), 'b.pgrid: b');
  });

  group('a save that fails', () {
    const gone = FileSystemException('disk is gone');

    test('while another file is read keeps the changes that were there before '
        'the open', () async {
      addGroup('x');
      final (read, opening) = await startOpen('b.pgrid');
      final (write, saving) = await startSave(error: gone);
      write.finish.complete();
      expect(await saving, isFalse);
      read.finish.complete();
      await opening;
      expect(shown(), 'a.pgrid: a x, changed');
    });

    test('leaves nothing to ask about when a later one saves the '
        'project', () async {
      addGroup('x');
      final asked = project().changes();
      final (first, saving) = await startSave(error: gone);
      final later = project().saveProject();
      first.finish.complete();
      expect(await saving, isFalse);
      expect(project().unsavedSince(asked), isTrue);
      expect(await later, isTrue);
      expect(project().unsavedSince(asked), isFalse);
      expect(shown(), 'a.pgrid: a x');
      expect(groupsIn('a.pgrid'), 'a x');
    });

    test('after its project was closed does not touch the open one', () async {
      addGroup('x');
      final (write, saving) = await startSave(error: gone);
      await project().openProject(at('b.pgrid'));
      addGroup('y');
      final asked = project().changes();
      write.finish.complete();
      expect(await saving, isFalse);
      expect(project().unsavedSince(asked), isFalse);
      expect(shown(), 'b.pgrid: b y, changed');
    });
  });

  test('a slow open does not replace the file opened after it', () async {
    final (hold, opening) = await startOpen('b.pgrid');
    await project().openProject(at('c.pgrid'));
    hold.finish.complete();
    await opening;
    expect(shown(), 'c.pgrid: c');
  });

  test('a slow open does not replace a new project', () async {
    final (hold, opening) = await startOpen('b.pgrid');
    project().newProject();
    hold.finish.complete();
    await opening;
    expect(shown(), 'untitled: ');
  });

  test('a slow open that fails after another one says nothing', () async {
    final (hold, opening) = await startOpen(
      'b.pgrid',
      error: const FileSystemException('disk is gone'),
    );
    await project().openProject(at('c.pgrid'));
    hold.finish.complete();
    await opening;
    expect(shown(), 'c.pgrid: c');
    expect(c.read(projectStateProvider).failure, isNull);
  });

  for (final (name, savedFirst) in [
    ('ends before the read', true),
    ('ends after the read', false),
  ]) {
    test('a save of the file being read that $name: the window shows what '
        'the file holds', () async {
      addGroup('x');
      final (read, opening) = await startOpen('a.pgrid');
      final (write, saving) = await startSave();
      if (savedFirst) {
        write.finish.complete();
        await saving;
        read.finish.complete();
      } else {
        read.finish.complete();
        await pumpEventQueue();
        write.finish.complete();
        await saving;
      }
      await opening;
      expect(groupsIn('a.pgrid'), 'a x');
      expect(shown(), 'a.pgrid: a x');
    });
  }
}
