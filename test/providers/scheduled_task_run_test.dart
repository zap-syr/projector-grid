import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/event_log_rows.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/task_draft.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _rq = 'PT-RQ35K';
const _rz = 'PT-RZ570';

/// A one-time task due now: it runs on the scheduler's next tick, wherever in
/// the minute the test starts.
ScheduledTask _due(ScheduledTask task, {List<String> groupIds = const []}) =>
    task.copyWith(
      scheduleType: ScheduleType.once,
      oneTimeAt: DateTime.now().subtract(const Duration(seconds: 1)),
      target: groupIds.isEmpty ? ScheduleTarget.all : ScheduleTarget.group,
      targetGroupIds: groupIds,
    );

ScheduledTask _entry(String id, {String? option, int? number}) => TaskDraft(
  command: ScheduledCommand.library(libraryEntryById(id)!),
  optionId: option,
  number: number,
).toTask(id: 't', groups: const []);

ScheduledTask _string(String command, String label) => ScheduledTask(
  id: 't',
  name: '$label, 08:00',
  command: command,
  commandLabel: label,
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.once,
);

ProjectorNode _projector(
  String id,
  String model, {
  String? groupId,
  bool lensLocked = false,
}) => node(id, groupId: groupId).copyWith(name: model, lensLocked: lensLocked);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late FakeProtocolService fake;
  setUp(() => fake = FakeProtocolService());

  ProviderContainer open(List<ProjectorNode> nodes, ScheduledTask task) {
    final c = makeContainer(fake);
    c.read(workspaceProvider.notifier).setNodes(nodes);
    c.read(scheduledTasksProvider.notifier).loadTasks([task]);
    return c;
  }

  /// Pumps to the scheduler's first tick, which logs or sends something.
  Future<void> tick(WidgetTester tester) async {
    for (var s = 0; s <= 60 && fake.sentCommands.isEmpty; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
  }

  /// Each projector's line of the log, by id.
  Map<String, String> lines(ProviderContainer c) => {
    for (final e in c.read(eventLogProvider))
      if (e.nodeId != null && e.type == LogEventType.command)
        e.nodeId!: e.message,
  };

  group('a due task of a Command Library entry', () {
    for (final (name, task, command) in [
      ('an action', _entry('auto-setup'), 'OAS'),
      ('On', _entry('freeze', option: 'on'), null),
      ('an option', _entry('picture-mode', option: 'cinema'), 'VPM:CIN'),
      ('a number', _entry('contrast', number: 40), 'VCN:040'),
    ]) {
      testWidgets('sends $name', (tester) async {
        final c = open([
          _projector('1', _rq),
          _projector('2', _rz),
        ], _due(task));
        await tick(tester);

        final sent = command ?? task.command;
        expect(fake.sentCommands, [('10.0.0.1', sent), ('10.0.0.2', sent)]);
        final ran = c.read(scheduledTasksProvider).single;
        expect(ran.lastRunAt, isNotNull);
        expect(ran.enabled, isFalse);
        c.dispose();
      });
    }

    testWidgets('skips a projector that does not take it, in one row with '
        'the name of the task', (tester) async {
      final c = open([
        _projector('1', _rq),
        _projector('2', _rz),
        _projector('3', 'PT-ZZ9999'),
      ], _due(_entry('quad-pixel-drive', option: 'on')));
      await tick(tester);

      const on = 'VXX:QPDI1=+00001';
      expect(fake.sentCommands, [('10.0.0.1', on), ('10.0.0.3', on)]);
      expect(lines(c), {
        '1': 'Sent',
        '2': 'Skipped: not supported',
        '3': 'Sent',
      });
      // Started in the first second of a minute, the wait for the tick reaches
      // the regular poll too, and its lines fold into a row of their own.
      final row =
          buildLogRows(c.read(eventLogProvider))
                  .where((r) => r.type == LogEventType.command)
                  .single
              as BatchLogRow;
      expect(
        row.source.label,
        'from scheduled task "'
        '${libraryEntryById('quad-pixel-drive')!.name}: On, 08:00"',
      );
      c.dispose();
    });

    testWidgets('an option decides who takes it', (tester) async {
      final c = open([
        _projector('1', _rq),
        _projector('2', _rz),
      ], _due(_entry('picture-mode', option: 'rec-709')));
      await tick(tester);

      expect(fake.sentCommands, [('10.0.0.2', 'VPM:709')]);
      expect(lines(c)['1'], 'Skipped: not supported');
      c.dispose();
    });

    testWidgets('sends what the entry sends now, not the saved text', (
      tester,
    ) async {
      final task = _entry('picture-mode', option: 'cinema');
      final c = open([
        _projector('1', _rq),
      ], _due(task.copyWith(command: 'VPM:OLD')));
      await tick(tester);

      expect(fake.sentCommands, [('10.0.0.1', 'VPM:CIN')]);
      c.dispose();
    });

    testWidgets('nobody takes it: it counts as run and the log says why', (
      tester,
    ) async {
      final c = open([
        _projector('1', _rz),
        _projector('2', _rz),
      ], _due(_entry('quad-pixel-drive', option: 'on')));
      await tick(tester);

      expect(fake.sentCommands, isEmpty);
      expect(lines(c).values.toSet(), {'Skipped: not supported'});
      expect(c.read(scheduledTasksProvider).single.lastRunAt, isNotNull);
      c.dispose();
    });

    testWidgets('only the groups of the target, and only who takes it there', (
      tester,
    ) async {
      final c = open([
        _projector('1', _rq, groupId: 'a'),
        _projector('2', _rz, groupId: 'b'),
        _projector('3', _rq, groupId: 'b'),
        _projector('4', _rq),
      ], _due(_entry('quad-pixel-drive', option: 'off'), groupIds: ['a', 'b']));
      final ws = c.read(workspaceProvider.notifier);
      for (final id in ['a', 'b']) {
        ws.addGroup(ProjectorGroup(id: id, name: id, color: 0));
      }
      await tick(tester);

      const off = 'VXX:QPDI1=+00000';
      expect(fake.sentCommands, [('10.0.0.1', off), ('10.0.0.3', off)]);
      expect(lines(c).keys, unorderedEquals(['1', '2', '3']));
      c.dispose();
    });

    testWidgets('a locked lens is held back', (tester) async {
      final load = _entry('lens-memory-load', option: 'memory-1');
      final c = open([
        _projector('1', _rq, lensLocked: true),
        _projector('2', _rq),
        _projector('3', _rz),
      ], _due(load));
      await tick(tester);

      expect(fake.sentCommands, [('10.0.0.2', load.command)]);
      expect(lines(c), {
        '1': 'Skipped: lens locked',
        '2': 'Sent',
        '3': 'Skipped: not supported',
      });
      c.dispose();
    });
  });

  group('a due task without a known entry', () {
    // An entry's own string typed by hand still goes to every projector.
    final typed = <(String, ScheduledTask)>[
      for (final c in builtInScheduledCommands)
        (c.command!, _string(c.command!, c.label)),
      ('VXX:DCNI0=1', _string('VXX:DCNI0=1', 'Dynamic contrast')),
      ('VXX:QPDI1=+00001', _string('VXX:QPDI1=+00001', 'Quad on')),
    ];

    testWidgets('sends the saved string to every projector, unchanged', (
      tester,
    ) async {
      for (final (command, task) in typed) {
        fake = FakeProtocolService();
        final c = open([
          _projector('1', _rq),
          _projector('2', _rz),
        ], _due(task));
        await tick(tester);
        expect(fake.sentCommands, [
          ('10.0.0.1', command),
          ('10.0.0.2', command),
        ]);
        c.dispose();
      }
    });

    testWidgets('an entry or option this version does not know: the saved '
        'string, to every projector', (tester) async {
      for (final (entry, option) in [
        ('from-the-future', null),
        ('quad-pixel-drive', 'half'),
      ]) {
        fake = FakeProtocolService();
        final task = _string(
          'VXX:NEWI1=+00001',
          'New: Half',
        ).copyWith(entryId: entry, optionId: option);
        final c = open([
          _projector('1', _rq),
          _projector('2', _rz),
        ], _due(task));
        await tick(tester);
        expect(fake.sentCommands, [
          ('10.0.0.1', 'VXX:NEWI1=+00001'),
          ('10.0.0.2', 'VXX:NEWI1=+00001'),
        ]);
        final ran = c.read(scheduledTasksProvider).single;
        expect((ran.entryId, ran.optionId), (entry, option));
        c.dispose();
      }
    });
  });

  testWidgets('a project opened while a task runs keeps its own tasks', (
    tester,
  ) async {
    final hold = fake.holdCommands['10.0.0.1'] = Completer<void>();
    final c = open([
      _projector('1', _rq),
    ], _due(_entry('picture-mode', option: 'cinema')));
    c.listen(projectStateProvider, (_, _) {});
    await tick(tester);
    final sent = fake.sentCommands.toList();
    expect(sent, isNotEmpty);

    final other = _string('PON', 'Power on').copyWith(id: 'other');
    c.read(workspaceProvider.notifier).setNodes([_projector('9', _rz)]);
    c.read(scheduledTasksProvider.notifier).loadTasks([other]);
    hold.complete();
    await tester.pump();
    await tester.pump();

    expect(c.read(scheduledTasksProvider), [other]);
    expect(fake.sentCommands, sent);
    c.dispose();
  });

  group('the project file', () {
    late ProviderContainer c;
    late File file;

    setUp(() {
      c = makeContainer(fake);
      c.listen(projectStateProvider, (_, _) {});
      file = File('${configDir().path}${Platform.pathSeparator}a.pgrid');
      file.writeAsStringSync(
        jsonEncode({
          'version': 2,
          'groups': <Object>[],
          'nodes': <Object>[],
          'scheduledTasks': [
            {
              'id': 't',
              'name': 'New look: Bright, 08:00',
              'command': 'VXX:NEWI1=+00001',
              'commandLabel': 'New look: Bright',
              'entry': 'from-the-future',
              'option': 'bright',
              'target': 'all',
              'scheduleType': 'daily',
              'timeOfDay': '08:00',
              'enabled': false,
            },
          ],
        }),
      );
    });

    test('keeps ids this version does not know', () async {
      final project = c.read(projectStateProvider.notifier);
      await project.openProject(file.path);
      expect(await project.saveProject(), isTrue);
      final saved = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final task = (saved['scheduledTasks'] as List).single;
      expect(task, containsPair('entry', 'from-the-future'));
      expect(task, containsPair('option', 'bright'));
    });

    test('is changed by another entry, option or number alone', () async {
      final project = c.read(projectStateProvider.notifier);
      final tasks = c.read(scheduledTasksProvider.notifier);
      for (final change in <ScheduledTask Function(ScheduledTask)>[
        (t) => t.copyWith(entryId: 'picture-mode'),
        (t) => t.copyWith(optionId: 'dark'),
        (t) => t.copyWith(value: 3),
      ]) {
        await project.openProject(file.path);
        expect(c.read(projectStateProvider).isDirty, isFalse);
        tasks.update(change(c.read(scheduledTasksProvider).single));
        await pumpEventQueue();
        expect(c.read(projectStateProvider).isDirty, isTrue);
      }
    });
  });
}
