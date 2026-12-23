import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task_json.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_write.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

// The projectors of both projects have the same ids and the same group id, as
// in a copy made with Save As; only the addresses tell them apart.
const _old = '10.0.0.1';
const _new = '10.0.9.1';

DateTime _justNow() => DateTime.now().subtract(const Duration(seconds: 1));

/// A one-time task due now that sends `CMD:<id>`.
ScheduledTask _once(String id, {DateTime? at, String? groupId}) =>
    ScheduledTask(
      id: id,
      name: 'Task $id',
      command: 'CMD:$id',
      commandLabel: 'Command $id',
      target: groupId == null ? ScheduleTarget.all : ScheduleTarget.group,
      targetGroupIds: [?groupId],
      scheduleType: ScheduleType.once,
      oneTimeAt: at ?? _justNow(),
    );

/// The same as a daily task of this minute.
ScheduledTask _daily(String id) {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  return _once(id).copyWith(
    scheduleType: ScheduleType.daily,
    oneTimeAt: null,
    timeOfDay: '${two(now.hour)}:${two(now.minute)}',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer c;
  late String savePath;

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  ScheduledTasksNotifier tasks() => c.read(scheduledTasksProvider.notifier);
  ScheduledTask task(String id) =>
      c.read(scheduledTasksProvider).singleWhere((t) => t.id == id);

  /// Oldest first; the log keeps its newest event first.
  List<String> notRunLines() => [
    for (final e in c.read(eventLogProvider).reversed)
      if (e.message.contains('did not run')) '${e.severity.name}: ${e.message}',
  ];

  String notRun(String id, String why) =>
      'warning: Scheduled task "Task $id" did not run: $why';

  File write(String name, String ip, List<Object> scheduledTasks) =>
      File('${configDir().path}${Platform.pathSeparator}$name')
        ..writeAsStringSync(
          jsonEncode({
            'version': 2,
            'groups': [
              {'id': 'g', 'name': 'Stage', 'color': 0, 'oscAddress': ''},
            ],
            'nodes': [
              {
                'id': 'n',
                'name': 'PT-RQ35K',
                'ipAddress': ip,
                'port': 1024,
                'login': 'a',
                'password': 'b',
                'x': 40.0,
                'y': 40.0,
                'groupId': 'g',
              },
            ],
            'scheduledTasks': [
              for (final t in scheduledTasks)
                t is ScheduledTask ? scheduledTaskToJson(t) : t,
            ],
          }),
        );

  /// Runs [body] with the app's providers. The scheduler reads the real clock,
  /// so a test whose tasks belong to one minute starts early in one.
  void scheduleTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    bool oneMinute = false,
  }) => testWidgets(name, (tester) async {
    final second = DateTime.now().second;
    if (oneMinute && second > 45) {
      await tester.runAsync(
        () => Future<void>.delayed(Duration(seconds: 61 - second)),
      );
    }
    fake = FakeProtocolService();
    for (final ip in [_old, _new]) {
      fake.reachable[ip] = true;
      fake.pollResults[ip] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-RQ35K'),
      );
    }
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        projectSaveDialogProvider.overrideWithValue(
          ({
            required title,
            required defaultName,
            required filterLabel,
            required extension,
            initialDirectory,
          }) async => savePath,
        ),
      ],
    );
    c.listen(projectStateProvider, (_, _) {});
    try {
      await body(tester);
    } finally {
      c.dispose();
    }
  });

  /// Opens [file] and lets the first poll find its projector online.
  Future<void> open(WidgetTester tester, File file) =>
      tester.runAsync(() async {
        await project().openProject(file.path);
        await pumpEventQueue();
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
  }

  /// Pumps until [count] commands went out in all.
  Future<void> tickUntilSent(WidgetTester tester, int count) async {
    for (var s = 0; s <= 61 && fake.sentCommands.length < count; s++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await settle(tester);
    expect(fake.sentCommands, hasLength(count));
  }

  /// Pumps past at least one more tick of the scheduler.
  Future<void> nextTick(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 61));
    await settle(tester);
  }

  /// Opens [file] and stops while the task after the first [finished] ones is
  /// being sent.
  Future<void> openAndHold(
    WidgetTester tester,
    File file, {
    int finished = 0,
  }) async {
    fake.holdCommands[_old] = Completer<void>();
    await open(tester, file);
    await tickUntilSent(tester, 1);
    for (var i = 0; i < finished; i++) {
      final answer = fake.holdCommands[_old]!;
      fake.holdCommands[_old] = Completer<void>();
      answer.complete();
      await settle(tester);
    }
    expect(fake.sentCommands, hasLength(finished + 1));
  }

  /// The send that is out gets its answer, and no later one is held.
  Future<void> release(WidgetTester tester) async {
    fake.holdCommands.remove(_old)!.complete();
    await settle(tester);
  }

  List<(String, String)> sentTo(String ip, List<String> ids) => [
    for (final id in ids) (ip, 'CMD:$id'),
  ];

  for (final (moment, finished) in [
    ('while the first task is sent', 0),
    ('after the first task ran', 1),
  ]) {
    final sent = ['1', '2'].take(finished + 1).toList();
    final waiting = ['1', '2', '3'].skip(finished + 1).toList();

    group(moment, () {
      scheduleTest('another project opened: the rest is not sent, to nobody', (
        tester,
      ) async {
        final later = DateTime.now().add(const Duration(hours: 1));
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2'),
          _once('3', groupId: 'g'),
        ]);
        final other = write('b.pgrid', _new, [
          for (final id in ['1', '2', '3']) _once(id, at: later),
        ]);
        await openAndHold(tester, file, finished: finished);
        await open(tester, other);
        await release(tester);
        await nextTick(tester);

        expect(fake.sentCommands, sentTo(_old, sent));
        for (final t in c.read(scheduledTasksProvider)) {
          expect((t.id, t.lastRunAt, t.enabled), (t.id, null, true));
        }
        expect(notRunLines(), [
          for (final id in waiting) notRun(id, 'another project was opened'),
        ]);
      });

      scheduleTest('the tasks of the other project run at the next tick', (
        tester,
      ) async {
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2'),
          _once('3'),
        ]);
        final other = write('b.pgrid', _new, [_once('1'), _once('3')]);
        await openAndHold(tester, file, finished: finished);
        await open(tester, other);
        await release(tester);
        await nextTick(tester);

        expect(fake.sentCommands, [
          ...sentTo(_old, sent),
          ...sentTo(_new, ['1', '3']),
        ]);
        expect(task('1').lastRunAt, isNotNull);
      });

      scheduleTest('a new project: the rest is not sent', (tester) async {
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2'),
          _once('3'),
        ]);
        await openAndHold(tester, file, finished: finished);
        project().newProject();
        // A projector added at once, so there is somebody to send to.
        c.read(workspaceProvider.notifier).addProjectors([
          {'ip': _new, 'name': 'PT-RQ35K', 'status': 'online'},
        ]);
        await settle(tester);
        await release(tester);
        await nextTick(tester);

        expect(fake.sentCommands, sentTo(_old, sent));
        expect(c.read(scheduledTasksProvider), isEmpty);
        expect(notRunLines(), [
          for (final id in waiting) notRun(id, 'a new project was started'),
        ]);
      });

      scheduleTest('the same file opened again: each task is sent once', (
        tester,
      ) async {
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2'),
          _once('3'),
        ]);
        await openAndHold(tester, file, finished: finished);
        await open(tester, file);
        final hold = fake.holdCommands.remove(_old)!;
        await nextTick(tester);
        hold.complete();
        await settle(tester);
        await nextTick(tester);

        expect(fake.sentCommands, sentTo(_old, ['1', '2', '3']));
        for (final t in c.read(scheduledTasksProvider)) {
          expect((t.id, t.enabled), (t.id, false));
          expect(t.lastRunAt, isNotNull);
        }
        expect(notRunLines(), isEmpty);
      });
    });
  }

  group('the same file opened again', () {
    scheduleTest('does not mark the project as changed', (tester) async {
      final file = write('a.pgrid', _old, [_once('1')]);
      await openAndHold(tester, file);
      await open(tester, file);
      await release(tester);
      expect(task('1').lastRunAt, isNotNull);
      expect(c.read(projectStateProvider).isDirty, isFalse);
    });

    scheduleTest('after another one: a task that ran is not sent again', (
      tester,
    ) async {
      final file = write('a.pgrid', _old, [_once('1')]);
      final other = write('b.pgrid', _new, []);
      await open(tester, file);
      await tickUntilSent(tester, 1);
      await open(tester, other);
      await open(tester, file);
      await nextTick(tester);
      expect(fake.sentCommands, sentTo(_old, ['1']));
    });

    scheduleTest('with its name in another letter case: not sent again', (
      tester,
    ) async {
      final file = write('a.pgrid', _old, [_once('1')]);
      await open(tester, file);
      await tickUntilSent(tester, 1);
      await open(
        tester,
        File('${configDir().path}${Platform.pathSeparator}A.pgrid'),
      );
      await nextTick(tester);
      expect(fake.sentCommands, sentTo(_old, ['1']));
    });

    scheduleTest('saved under a new name during the send: not sent again', (
      tester,
    ) async {
      final file = write('a.pgrid', _old, [_once('1')]);
      savePath = '${configDir().path}${Platform.pathSeparator}copy.pgrid';
      await openAndHold(tester, file);
      await tester.runAsync(() => project().saveProjectAs());
      await open(tester, File(savePath));
      await release(tester);
      await nextTick(tester);
      expect(fake.sentCommands, sentTo(_old, ['1']));
    });

    scheduleTest(
      'after a save of the project before it ended: not sent again',
      (tester) async {
        final file = write('a.pgrid', _old, []);
        final other = write('b.pgrid', _new, [_once('1')]);
        await open(tester, file);
        await tester.runAsync(() async {
          // Made here: its futures complete in the zone they were made in.
          final hold = HeldProjectWrite();
          final saving = hold.run(() => project().saveProject());
          await hold.written.future;
          await project().openProject(other.path);
          hold.finish.complete();
          await saving;
          await pumpEventQueue();
        });
        await tickUntilSent(tester, 1);
        await open(tester, other);
        await nextTick(tester);
        expect(fake.sentCommands, sentTo(_new, ['1']));
      },
    );

    scheduleTest(
      'a waiting daily task has missed its minute and says so',
      oneMinute: true,
      (tester) async {
        final file = write('a.pgrid', _old, [_once('1'), _daily('2')]);
        await openAndHold(tester, file);
        await open(tester, file);
        await release(tester);
        expect(fake.sentCommands, sentTo(_old, ['1']));
        expect(notRunLines(), [notRun('2', 'the project was opened again')]);
      },
    );

    scheduleTest(
      'a waiting one-time task past its last tick says so too',
      oneMinute: true,
      (tester) async {
        final now = DateTime.now();
        final lastTick = DateTime(
          now.year,
          now.month,
          now.day,
          now.hour,
          now.minute - 1,
        );
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2', at: lastTick),
        ]);
        await openAndHold(tester, file);
        await open(tester, file);
        await release(tester);
        expect(fake.sentCommands, sentTo(_old, ['1']));
        expect(notRunLines(), [notRun('2', 'the project was opened again')]);
      },
    );
  });

  group('a waiting task', () {
    for (final (what, change, expected)
        in <(String, void Function(), List<String>)>[
          ('deleted is not sent', () => tasks().remove('2'), ['1', '3']),
          (
            'switched off is not sent',
            () => tasks().toggleEnabled('2'),
            ['1', '3'],
          ),
          (
            'moved to a later time is not sent',
            () => tasks().update(
              _once('2', at: DateTime.now().add(const Duration(hours: 1))),
            ),
            ['1', '3'],
          ),
          (
            'with another command sends that one',
            () => tasks().update(task('2').copyWith(command: 'CMD:new')),
            ['1', 'new', '3'],
          ),
          (
            'whose only group was removed is not sent',
            () => c.read(workspaceProvider.notifier).deleteGroup('g'),
            ['1', '3'],
          ),
        ]) {
      scheduleTest(what, (tester) async {
        final file = write('a.pgrid', _old, [
          _once('1'),
          _once('2', groupId: 'g'),
          _once('3'),
        ]);
        await openAndHold(tester, file);
        change();
        await release(tester);
        expect(fake.sentCommands, sentTo(_old, expected));
        expect(notRunLines(), isEmpty);
      });
    }

    scheduleTest('the user took off the run gets no line at a project change', (
      tester,
    ) async {
      final file = write('a.pgrid', _old, [
        for (final id in ['1', '2', '3', '4']) _once(id),
      ]);
      await openAndHold(tester, file);
      tasks()
        ..remove('2')
        ..toggleEnabled('3');
      project().newProject();
      await release(tester);
      expect(fake.sentCommands, sentTo(_old, ['1']));
      expect(notRunLines(), [notRun('4', 'a new project was started')]);
    });
  });

  scheduleTest('a project never saved: the task being sent gets no line', (
    tester,
  ) async {
    fake.holdCommands[_old] = Completer<void>();
    c.read(workspaceProvider.notifier).setNodes([node('n', ip: _old)]);
    tasks().loadTasks([_once('1'), _once('2')]);
    await tickUntilSent(tester, 1);
    project().newProject();
    await release(tester);
    expect(fake.sentCommands, sentTo(_old, ['1']));
    expect(notRunLines(), [notRun('2', 'a new project was started')]);
  });

  group('a task changed while it is sent', () {
    scheduleTest('daily, switched off: stays off', oneMinute: true, (
      tester,
    ) async {
      await openAndHold(tester, write('a.pgrid', _old, [_daily('1')]));
      tasks().toggleEnabled('1');
      await release(tester);
      expect(task('1').enabled, isFalse);
      expect(task('1').lastRunAt, isNotNull);
    });

    scheduleTest(
      'daily, edited: keeps the edit and stays on',
      oneMinute: true,
      (tester) async {
        await openAndHold(tester, write('a.pgrid', _old, [_daily('1')]));
        tasks().update(task('1').copyWith(command: 'CMD:new'));
        await release(tester);
        expect((task('1').command, task('1').enabled), ('CMD:new', true));
        expect(task('1').lastRunAt, isNotNull);
      },
    );

    scheduleTest('one-time, moved to a later time: still to run', (
      tester,
    ) async {
      final later = DateTime.now().add(const Duration(hours: 1));
      await openAndHold(tester, write('a.pgrid', _old, [_once('1')]));
      tasks().update(_once('1', at: later));
      await release(tester);
      final moved = task('1');
      expect(
        (moved.oneTimeAt, moved.lastRunAt, moved.enabled),
        (later, null, true),
      );
    });
  });

  scheduleTest(
    'a tick during a long send starts no task twice and loses none',
    oneMinute: true,
    (tester) async {
      final file = write('a.pgrid', _old, [
        _once('1'),
        _once('2'),
        _daily('3'),
      ]);
      await openAndHold(tester, file);
      await nextTick(tester);
      await release(tester);
      expect(fake.sentCommands, sentTo(_old, ['1', '2', '3']));
      await nextTick(tester);
      expect(fake.sentCommands, sentTo(_old, ['1', '2', '3']));
      for (final t in c.read(scheduledTasksProvider)) {
        expect((t.id, t.enabled), (t.id, t.id == '3'));
        expect(t.lastRunAt, isNotNull);
      }
    },
  );

  scheduleTest('a waiting task moved to the next minute runs at its tick', (
    tester,
  ) async {
    await openAndHold(tester, write('a.pgrid', _old, [_once('1'), _once('2')]));
    // Not due at the tick it waits from, due at the ones after it.
    tasks().update(_once('2', at: DateTime.now()));
    await nextTick(tester);
    await release(tester);
    expect(fake.sentCommands, sentTo(_old, ['1', '2']));
  });

  scheduleTest('a failed send leaves the task and the next ones to the next '
      'tick', (tester) async {
    // The scheduler again, in a zone that takes the error of its run; an
    // error only reaches futures of the zone it was made in.
    final errors = <Object>[];
    fake.holdCommands[_old] = runZonedGuarded(() {
      c.invalidate(scheduledTasksProvider);
      c.read(scheduledTasksProvider);
      return Completer<void>();
    }, (e, _) => errors.add(e))!;
    await open(tester, write('a.pgrid', _old, [_once('1'), _once('2')]));
    await tickUntilSent(tester, 1);
    fake.holdCommands.remove(_old)!.completeError(StateError('worker exited'));
    await settle(tester);
    expect(errors, [isA<StateError>()]);
    await nextTick(tester);
    expect(fake.sentCommands, sentTo(_old, ['1', '1', '2']));
  });

  scheduleTest('a project whose tasks cannot be read leaves the run going', (
    tester,
  ) async {
    final file = write('a.pgrid', _old, [_once('1'), _once('2')]);
    final bad = write('b.pgrid', _new, [
      {...scheduledTaskToJson(_once('9')), 'command': 5},
    ]);
    await openAndHold(tester, file);
    await open(tester, bad);
    await release(tester);
    expect(fake.sentCommands, sentTo(_old, ['1', '2']));
    expect(notRunLines(), isEmpty);
  });
}
