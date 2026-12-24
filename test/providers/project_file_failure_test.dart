import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _project = {
  'version': 2,
  'groups': [],
  'nodes': [
    {
      'id': 'n1',
      'name': 'Left',
      'ipAddress': '10.0.0.1',
      'port': 1024,
      'login': 'admin1',
      'password': 'panasonic',
      'x': 40.0,
      'y': 40.0,
    },
  ],
  'scheduledTasks': [],
};

// A folder name with Cyrillic letters ("Proverka"), as an escape so the source
// stays ASCII.
final _cyrillicFolder = String.fromCharCodes([
  0x41F,
  0x440,
  0x43E,
  0x432,
  0x435,
  0x440,
  0x43A,
  0x430,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;
  String? nextSavePath;
  String? nextOpenPath;

  setUp(() {
    nextSavePath = null;
    nextOpenPath = null;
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
          }) async => nextSavePath,
        ),
        projectOpenDialogProvider.overrideWithValue(
          ({
            required title,
            required filterLabel,
            required extension,
            initialDirectory,
          }) async => nextOpenPath,
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
  });

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);

  String inConfigDir(String name) =>
      '${configDir().path}${Platform.pathSeparator}$name';

  /// A path whose folder is a plain file, so nothing can be written there.
  String unwritablePath() {
    final blocker = File(inConfigDir('blocker'))..writeAsStringSync('x');
    return '${blocker.path}${Platform.pathSeparator}a.pgrid';
  }

  List<String> errorLines() => c
      .read(eventLogProvider)
      .where((e) => e.severity == LogSeverity.error)
      .map((e) => e.message)
      .toList();

  void dirty() =>
      c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);

  group('a save that cannot be written', () {
    test(
      'fails with the path, a log line and a project still unsaved',
      () async {
        dirty();
        expect(c.read(projectStateProvider).isDirty, isTrue);
        final path = unwritablePath();
        nextSavePath = path;

        expect(await project().saveProjectAs(), isFalse);

        final state = c.read(projectStateProvider);
        expect(state.failure?.kind, ProjectFileFailureKind.save);
        expect(state.failure?.path, path);
        expect(
          errorLines(),
          anyElement(startsWith('Failed to save project to $path: ')),
        );
        expect(File(path).existsSync(), isFalse);
        expect(state.isDirty, isTrue);
        expect(state.currentFilePath, isNull);
      },
    );

    test('clearFailure drops it', () async {
      dirty();
      nextSavePath = unwritablePath();
      await project().saveProjectAs();
      project().clearFailure();
      expect(c.read(projectStateProvider).failure, isNull);
    });

    test('a later save that works leaves no failure behind', () async {
      dirty();
      nextSavePath = unwritablePath();
      await project().saveProjectAs();
      project().clearFailure();
      nextSavePath = inConfigDir('ok.pgrid');
      expect(await project().saveProjectAs(), isTrue);
      expect(c.read(projectStateProvider).failure, isNull);
    });
  });

  test(
    'Save As to a folder with a Cyrillic name saves and reads back',
    () async {
      final folder = Directory(inConfigDir(_cyrillicFolder))..createSync();
      final path = '${folder.path}${Platform.pathSeparator}a.pgrid';
      nextSavePath = path;
      dirty();

      expect(await project().saveProjectAs(), isTrue);

      expect(c.read(projectStateProvider).currentFilePath, path);
      expect(c.read(projectStateProvider).failure, isNull);
      expect(
        (jsonDecode(File(path).readAsStringSync()) as Map)['nodes'],
        hasLength(2),
      );
    },
  );

  group('an open that fails', () {
    test('a missing file: failure, removed from Recent, a log line', () async {
      final file = File(inConfigDir('a.pgrid'))
        ..writeAsStringSync(jsonEncode(_project));
      await project().openProject(file.path);
      expect(c.read(projectStateProvider).recentProjects, [file.path]);
      file.deleteSync();

      await project().openProject(file.path);

      final state = c.read(projectStateProvider);
      expect(state.failure?.kind, ProjectFileFailureKind.openMissing);
      expect(state.failure?.path, file.path);
      expect(state.recentProjects, isEmpty);
      expect(errorLines(), contains('Project file not found: ${file.path}'));
    });

    test(
      'an unreadable file: failure, the existing log line, state kept',
      () async {
        final good = File(inConfigDir('a.pgrid'))
          ..writeAsStringSync(jsonEncode(_project));
        await project().openProject(good.path);
        final bad = File(inConfigDir('bad.pgrid'))
          ..writeAsStringSync('{not json');

        await project().openProject(bad.path);

        final state = c.read(projectStateProvider);
        expect(state.failure?.kind, ProjectFileFailureKind.openUnreadable);
        expect(state.failure?.path, bad.path);
        expect(
          errorLines(),
          anyElement(startsWith('Failed to open project: ')),
        );
        expect(state.currentFilePath, good.path);
        expect(c.read(workspaceProvider), hasLength(1));
      },
    );

    test('a file whose tasks cannot be read: the open project, its file and '
        'its changes stay', () async {
      Map<String, Object> task(Object command) => {
        'id': 't',
        'name': 'Evening',
        'command': command,
        'commandLabel': 'Power off',
        'target': 'all',
        'scheduleType': 'daily',
        'timeOfDay': '22:30',
      };
      final good = File(inConfigDir('a.pgrid'))
        ..writeAsStringSync(
          jsonEncode({
            ..._project,
            'groups': [
              {'id': 'g', 'name': 'Stage', 'color': 0},
            ],
            'scheduledTasks': [task('POF')],
          }),
        );
      final bad = File(inConfigDir('bad.pgrid'))
        ..writeAsStringSync(
          jsonEncode({
            ..._project,
            'nodes': <Object>[],
            'scheduledTasks': [task(5)],
          }),
        );
      await project().openProject(good.path);

      Future<void> openBad({required bool dirty}) async {
        await project().openProject(bad.path);
        final state = c.read(projectStateProvider);
        expect(state.failure?.kind, ProjectFileFailureKind.openUnreadable);
        expect(state.currentFilePath, good.path);
        expect(state.isDirty, dirty);
        expect(c.read(workspaceProvider).map((n) => n.id), ['n1']);
        expect(c.read(workspaceProvider.notifier).groups.single.id, 'g');
        expect(c.read(scheduledTasksProvider).single.command, 'POF');
      }

      await openBad(dirty: false);
      c.read(scheduledTasksProvider.notifier).toggleEnabled('t');
      expect(c.read(projectStateProvider).isDirty, isTrue);
      await openBad(dirty: true);

      expect(await project().saveProject(), isTrue);
      final saved = jsonDecode(good.readAsStringSync()) as Map;
      expect((saved['nodes'] as List).single, containsPair('id', 'n1'));
      expect(
        (saved['scheduledTasks'] as List).single,
        containsPair('command', 'POF'),
      );
    });

    test('a file that opens leaves no failure', () async {
      final good = File(inConfigDir('a.pgrid'))
        ..writeAsStringSync(jsonEncode(_project));
      await project().openProject(good.path);
      expect(c.read(projectStateProvider).failure, isNull);
    });
  });

  test('Open from the dialog loads a file in a Cyrillic folder', () async {
    final folder = Directory(inConfigDir(_cyrillicFolder))..createSync();
    final file = File('${folder.path}${Platform.pathSeparator}a.pgrid')
      ..writeAsStringSync(jsonEncode(_project));
    nextOpenPath = file.path;

    expect(
      await project().pickAndOpenProject(confirmChanges: () async => false),
      isTrue,
      reason: 'nothing changed, so nothing is asked',
    );

    expect(c.read(projectStateProvider).currentFilePath, file.path);
    expect(c.read(workspaceProvider).map((n) => n.id), ['n1']);
  });

  test('a cancelled Open dialog shows no failure', () async {
    nextOpenPath = null;
    expect(
      await project().pickAndOpenProject(confirmChanges: () async => true),
      isFalse,
    );
    expect(c.read(projectStateProvider).failure, isNull);
  });

  test('a cancelled Save As dialog shows no failure', () async {
    nextSavePath = null;
    expect(await project().saveProjectAs(), isFalse);
    expect(c.read(projectStateProvider).failure, isNull);
  });
}
