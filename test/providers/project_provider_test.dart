import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_curves.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _projectV2 = {
  'version': 2,
  'groups': [
    {
      'id': 'g1',
      'name': 'Stage',
      'color': 4283215696,
      'oscAddress': '/group/stage',
    },
  ],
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
      'groupId': 'g1',
    },
    {
      'id': 'n2',
      'name': 'Right',
      'ipAddress': '10.0.0.2',
      'port': 2048,
      'login': '',
      'password': '',
      'x': 180.0,
      'y': 60.0,
    },
  ],
  'scheduledTasks': [
    {
      'id': 't1',
      'name': 'Doors',
      'command': 'PON',
      'commandLabel': 'Power On',
      'target': 'group',
      'targetGroupId': 'g1',
      'targetGroupIds': ['g1'],
      'scheduleType': 'weekly',
      'timeOfDay': '18:30',
      'weekdays': [1, 3, 5],
      'enabled': true,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer c;

  setUp(() {
    fake = FakeProtocolService();
    c = makeContainer(fake);
    c.listen(projectStateProvider, (_, _) {});
  });

  File writeProject(String name, Object json) {
    final f = File('${configDir().path}${Platform.pathSeparator}$name');
    f.writeAsStringSync(jsonEncode(json));
    return f;
  }

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);

  test('a task whose entry, option or value is of another type does not stop '
      'the project from opening', () async {
    Map<String, Object> task(String id, Map<String, Object> more) => {
      'id': id,
      'name': 'Look, 08:00',
      'command': 'VCN:040',
      'commandLabel': 'Look',
      'target': 'all',
      'scheduleType': 'daily',
      'timeOfDay': '08:00',
      ...more,
    };
    final file = writeProject('types.pgrid', {
      ..._projectV2,
      'scheduledTasks': [
        task('a', {'entry': 5}),
        task('b', {'entry': 'freeze', 'option': true}),
        task('c', {'entry': 'contrast', 'value': '40'}),
      ],
    });
    await project().openProject(file.path);

    expect(c.read(projectStateProvider).failure, isNull);
    expect(c.read(projectStateProvider).currentFilePath, file.path);
    expect(c.read(workspaceProvider).map((n) => n.id), ['n1', 'n2']);
    final tasks = c.read(scheduledTasksProvider);
    expect(tasks.map((t) => t.id), ['a', 'b', 'c']);
    expect(tasks.map((t) => t.command), everyElement('VCN:040'));
  });

  test('open loads nodes, groups and tasks (v2)', () async {
    await project().openProject(writeProject('a.pgrid', _projectV2).path);

    final nodes = c.read(workspaceProvider);
    expect(nodes.map((n) => n.id), ['n1', 'n2']);
    expect(nodes.first.groupId, 'g1');
    expect(nodes.last.port, 2048);
    // Telemetry isn't persisted — nodes start offline until polled.
    expect(nodes.first.connectionStatus, ConnectionStatus.offline);

    final groups = c.read(workspaceProvider.notifier).groups;
    expect(groups.single.oscAddress, '/group/stage');

    final task = c.read(scheduledTasksProvider).single;
    expect(task.scheduleType, ScheduleType.weekly);
    expect(task.weekdays, [1, 3, 5]);
    expect(task.target, ScheduleTarget.group);
    expect(task.targetGroupIds, ['g1']);

    final state = c.read(projectStateProvider);
    expect(state.isDirty, isFalse);
    expect(state.currentFilePath, endsWith('a.pgrid'));
  });

  test('save → load round-trips the file unchanged', () async {
    final file = writeProject('a.pgrid', _projectV2);
    await project().openProject(file.path);
    expect(await project().saveProject(), isTrue);

    expect(jsonDecode(file.readAsStringSync()), _projectV2);
  });

  test('a file from before several target groups loads and saves', () async {
    final task = Map<String, dynamic>.of(
      (_projectV2['scheduledTasks'] as List).first as Map<String, dynamic>,
    )..remove('targetGroupIds');
    final old = Map<String, dynamic>.of(_projectV2)
      ..['scheduledTasks'] = [task];
    final file = writeProject('old.pgrid', old);
    await project().openProject(file.path);
    expect(c.read(scheduledTasksProvider).single.targetGroupIds, ['g1']);

    // Saved back with the list and, for older apps, the first id.
    expect(await project().saveProject(), isTrue);
    expect(jsonDecode(file.readAsStringSync()), _projectV2);
  });

  test('live telemetry is never written to the project file', () async {
    final file = writeProject('a.pgrid', _projectV2);
    fake.reachable['10.0.0.1'] = true;
    fake.pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    await project().openProject(file.path);
    await pumpEventQueue(); // openProject's own refresh
    expect(c.read(workspaceProvider).first.powerStatus, PowerStatus.on);
    await project().saveProject();

    final saved = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final node = (saved['nodes'] as List).first as Map<String, dynamic>;
    expect(node.keys, isNot(contains('connectionStatus')));
    expect(node.keys, isNot(contains('intakeTemp')));
  });

  test('dirty flag: set by edits, not by telemetry, cleared by save', () async {
    bool dirty() => c.read(projectStateProvider).isDirty;
    // Polling replaces a node's name with its QID model name, which *is* a
    // persisted field — match it so only the telemetry changes here.
    fake.reachable['10.0.0.1'] = true;
    fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(modelName: 'Left'),
    );
    await project().openProject(writeProject('a.pgrid', _projectV2).path);
    await pumpEventQueue(); // openProject's own refresh
    expect(c.read(workspaceProvider).first.powerStatus, PowerStatus.on);
    expect(dirty(), isFalse, reason: 'telemetry alone is not an edit');

    // Down, clear of the other card (20 right would land on it and settle
    // back where it was).
    drag(c, 'n1', const Offset(0, 200));
    expect(dirty(), isTrue);

    await project().saveProject();
    expect(dirty(), isFalse);

    c.read(scheduledTasksProvider.notifier).toggleEnabled('t1');
    expect(dirty(), isTrue, reason: 'task edits count too');
  });

  test('group edits set the dirty flag', () async {
    bool dirty() => c.read(projectStateProvider).isDirty;
    final ws = c.read(workspaceProvider.notifier);
    await project().openProject(writeProject('a.pgrid', _projectV2).path);
    await pumpEventQueue(); // openProject's own refresh
    expect(dirty(), isFalse);

    ws.updateGroup(ws.groups.single.copyWith(name: 'Stage left'));
    expect(dirty(), isTrue, reason: 'rename');
    await project().saveProject();

    ws.addGroup(
      const ProjectorGroup(
        id: 'g2',
        name: 'Rear',
        color: 4283215696,
        oscAddress: '/group/rear',
      ),
    );
    expect(dirty(), isTrue, reason: 'add');
    await project().saveProject();

    ws.deleteGroup('g2');
    expect(dirty(), isTrue, reason: 'delete an empty group');
  });

  test('newProject clears everything and is clean', () async {
    await project().openProject(writeProject('a.pgrid', _projectV2).path);
    drag(c, 'n1', const Offset(20, 0));
    project().newProject();
    expect(c.read(workspaceProvider), isEmpty);
    expect(c.read(workspaceProvider.notifier).groups, isEmpty);
    expect(c.read(scheduledTasksProvider), isEmpty);
    expect(c.read(projectStateProvider).isDirty, isFalse);
    expect(c.read(projectStateProvider).currentFilePath, isNull);
  });

  test('recent projects: newest first, deduplicated, capped at 10', () async {
    final paths = [
      for (var i = 0; i < 12; i++) writeProject('p$i.pgrid', _projectV2).path,
    ];
    for (final p in paths) {
      await project().openProject(p);
    }
    await project().openProject(paths[5]);

    final recent = c.read(projectStateProvider).recentProjects;
    expect(recent, hasLength(10));
    expect(recent.first, paths[5]);
    expect(recent.where((p) => p == paths[5]), hasLength(1));
    expect(recent, isNot(contains(paths[0])));
  });

  test('recent projects persist and skip files that no longer exist', () async {
    final keep = writeProject('keep.pgrid', _projectV2);
    final gone = writeProject('gone.pgrid', _projectV2);
    await project().openProject(gone.path);
    await project().openProject(keep.path);
    gone.deleteSync();

    final fresh = makeContainer(FakeProtocolService());
    expect(fresh.read(projectStateProvider).recentProjects, [keep.path]);
  });

  test('opening a missing file drops it from recent', () async {
    final f = writeProject('a.pgrid', _projectV2);
    await project().openProject(f.path);
    f.deleteSync();
    await project().openProject(f.path);
    expect(c.read(projectStateProvider).recentProjects, isEmpty);
  });

  test(
    'a corrupt file is logged, not thrown, and leaves state alone',
    () async {
      await project().openProject(writeProject('a.pgrid', _projectV2).path);
      final bad = File('${configDir().path}${Platform.pathSeparator}bad.pgrid')
        ..writeAsStringSync('{not json');
      await project().openProject(bad.path);
      expect(c.read(workspaceProvider), hasLength(2));
      expect(c.read(projectStateProvider).currentFilePath, endsWith('a.pgrid'));
    },
  );

  test('more than 500 nodes is rejected', () async {
    final big = Map<String, dynamic>.of(_projectV2)
      ..['nodes'] = [
        for (var i = 0; i < 501; i++)
          {...(_projectV2['nodes'] as List).first as Map, 'id': 'n$i'},
      ];
    await project().openProject(writeProject('big.pgrid', big).path);
    expect(c.read(workspaceProvider), isEmpty);
  });

  group('free grid curves', () {
    // PC-1 on a 3 x 3 grid: one horizontal edge in the middle row and one
    // vertical edge in the right column are curved.
    const curves = {
      'pc1': {
        'storedAt': '2026-11-28T10:05:07.000Z',
        'columns': 3,
        'rows': 3,
        'hor': [
          [null, null],
          [
            [106.67, -3.14, -106.66, 0],
            null,
          ],
          [null, null],
        ],
        'ver': [
          [
            null,
            null,
            [0, 133.33, 12.5, -66.6],
          ],
          [null, null, null],
        ],
      },
    };

    Map<String, dynamic> projectWith(Object? field, {String node = 'n1'}) {
      final nodes = [
        for (final n in _projectV2['nodes']! as List)
          {
            ...(n as Map<String, dynamic>),
            if ((n)['id'] == node && field != null) 'freeGridCurves': field,
          },
      ];
      return {..._projectV2, 'nodes': nodes};
    }

    test('pgrid without curves loads as before', () async {
      final file = writeProject('a.pgrid', _projectV2);
      await project().openProject(file.path);
      expect(
        c.read(workspaceProvider).map((n) => n.freeGridCurves),
        everyElement(isNull),
      );
      await project().saveProject();
      final saved = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(saved, _projectV2);
      expect(
        (saved['nodes'] as List).cast<Map>().expand((n) => n.keys),
        isNot(contains('freeGridCurves')),
      );
    });

    test('pgrid curves round trip', () async {
      final source = projectWith(curves);
      final file = writeProject('a.pgrid', source);
      await project().openProject(file.path);

      final node = c.read(workspaceProvider).first;
      final memory = node.freeGridCurves![WarpSlot.pc1]!;
      expect(memory.storedAt, DateTime.utc(2026, 11, 28, 10, 5, 7));
      expect((memory.columns, memory.rows), (3, 3));
      expect(memory.curves.curvedCount, 2);
      expect(c.read(workspaceProvider).last.freeGridCurves, isNull);
      expect(c.read(projectStateProvider).isDirty, isFalse);

      expect(await project().saveProject(), isTrue);
      final saved = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(saved['version'], 2);
      expect(saved, source);
    });

    test('malformed curves field is dropped and logged', () async {
      final errors = <String>[];
      AppLog.debugOnError = (source, error, stack) => errors.add(source);
      addTearDown(() => AppLog.debugOnError = null);

      final bad = Map.of(curves['pc1']!)..['columns'] = 40;
      final file = writeProject('a.pgrid', projectWith({'pc1': bad}));
      await project().openProject(file.path);

      final nodes = c.read(workspaceProvider);
      expect(nodes.map((n) => n.id), ['n1', 'n2'], reason: 'the load goes on');
      expect(nodes.first.freeGridCurves, isNull);
      expect(nodes.first.name, 'Left');
      expect(nodes.first.groupId, 'g1');
      expect(c.read(scheduledTasksProvider), hasLength(1));
      expect(errors, hasLength(1));
      expect(errors.single, contains('n1'));
      expect(c.read(projectStateProvider).currentFilePath, endsWith('a.pgrid'));

      // A field of the wrong type is dropped the same way.
      errors.clear();
      await project().openProject(
        writeProject('b.pgrid', projectWith('curved', node: 'n2')).path,
      );
      expect(c.read(workspaceProvider).last.freeGridCurves, isNull);
      expect(errors, hasLength(1));
    });

    test(
      'writing curves marks the project dirty without an undo step',
      () async {
        final ws = c.read(workspaceProvider.notifier);
        final file = writeProject('a.pgrid', _projectV2);
        await project().openProject(file.path);
        await pumpEventQueue(); // openProject's own refresh
        expect(c.read(projectStateProvider).isDirty, isFalse);
        expect(ws.canUndo, isFalse);

        final memory = FreeGridMemoryCurves(
          storedAt: DateTime.utc(2026, 11, 28, 10, 5, 7),
          columns: 3,
          rows: 3,
          curves: WarpCurves.straight(3, 3).withEdge(
            vertical: false,
            row: 1,
            column: 0,
            curve: const WarpEdgeCurve(h1x: 5, h1y: 6, h2x: 7, h2y: 8),
          ),
        );
        ws.setFreeGridCurves('n1', WarpSlot.pc1, memory);

        expect(c.read(projectStateProvider).isDirty, isTrue);
        expect(ws.canUndo, isFalse, reason: 'no undo step');
        expect(
          c.read(workspaceProvider).first.freeGridCurves![WarpSlot.pc1],
          memory,
        );

        // The same write again is not a change.
        await project().saveProject();
        ws.setFreeGridCurves('n1', WarpSlot.pc1, memory);
        expect(c.read(projectStateProvider).isDirty, isFalse);

        // An undo of an earlier layout edit leaves the handles alone.
        drag(c, 'n2', const Offset(30, 0));
        ws.setFreeGridCurves('n1', WarpSlot.pc2, memory);
        ws.undo();
        expect(
          c.read(workspaceProvider).last.x,
          180,
          reason: 'the move is undone',
        );
        final field = c.read(workspaceProvider).first.freeGridCurves!;
        expect(field[WarpSlot.pc1], memory);
        expect(field[WarpSlot.pc2], memory, reason: 'the handles are not');
        ws.redo();
        expect(
          c.read(workspaceProvider).first.freeGridCurves![WarpSlot.pc2],
          memory,
        );

        // A Store of a grid without curves clears the memory.
        ws.setFreeGridCurves('n1', WarpSlot.pc1, null);
        ws.setFreeGridCurves('n1', WarpSlot.pc2, null);
        expect(c.read(workspaceProvider).first.freeGridCurves, isNull);
        expect(c.read(projectStateProvider).isDirty, isTrue);
      },
    );
  });
}
