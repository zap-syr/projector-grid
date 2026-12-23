import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/task_draft.dart';

const _groups = [
  ProjectorGroup(id: 'g1', name: 'Main stage', color: 0),
  ProjectorGroup(id: 'g2', name: 'Left wall', color: 0),
];
final _catalog = scheduledCommandCatalog(const []);
final _powerOn = _catalog.first;

void main() {
  final now = DateTime(2026, 10, 19, 12);

  group('errors', () {
    test('a blank draft needs a command only', () {
      expect(const TaskDraft.blank().errors(now), [DraftError.command]);
    });

    test('a typed command needs a name and a string', () {
      final d = const TaskDraft(useCommandString: true);
      expect(d.errors(now), [DraftError.commandName, DraftError.commandString]);
      expect(
        d.copyWith(stringName: 'Lamp eco', stringCommand: 'OLP:1').errors(now),
        isEmpty,
      );
    });

    test('groups, date, past date, days', () {
      final d = TaskDraft(command: _powerOn);
      expect(d.copyWith(target: ScheduleTarget.group).errors(now), [
        DraftError.groups,
      ]);
      expect(d.copyWith(scheduleType: ScheduleType.once).errors(now), [
        DraftError.date,
      ]);
      expect(
        d
            .copyWith(
              scheduleType: ScheduleType.once,
              date: DateTime(2026, 10, 19),
              hour: 11,
            )
            .errors(now),
        [DraftError.datePast],
      );
      expect(
        d.copyWith(scheduleType: ScheduleType.weekly, weekdays: {}).errors(now),
        [DraftError.days],
      );
    });
  });

  test('hidden fields do not make a draft differ', () {
    final a = TaskDraft(command: _powerOn);
    expect(a.copyWith(stringName: 'x', date: DateTime(2026)), a);
    expect(a.copyWith(groupIds: {'g1'}), a);
    expect(a.copyWith(weekdays: {6}), a);
    expect(a.copyWith(hour: 9), isNot(a));
    expect(a.copyWith(enabled: false), isNot(a));
  });

  test('to a task and back', () {
    final draft = TaskDraft(
      command: _powerOn,
      target: ScheduleTarget.group,
      // Out of project order: saved in project order.
      groupIds: const {'g2', 'g1'},
      scheduleType: ScheduleType.weekly,
      weekdays: const {5, 1},
      hour: 7,
      minute: 45,
    );
    final task = draft.toTask(id: 't', groups: _groups);
    expect(task.name, 'Power on, 07:45');
    expect(task.command, 'PON');
    expect(task.targetGroupIds, ['g1', 'g2']);
    expect(task.timeOfDay, '07:45');
    expect(task.weekdays, [1, 5]);
    expect(task.oneTimeAt, isNull);
    expect(TaskDraft.fromTask(task, _catalog, _groups), draft);
  });

  test('a one-time task is scheduled afresh', () {
    final previous = ScheduledTask(
      id: 't',
      name: '',
      command: 'PON',
      commandLabel: 'Power on',
      target: ScheduleTarget.all,
      scheduleType: ScheduleType.once,
      oneTimeAt: DateTime(2026, 10, 10, 18),
      lastRunAt: DateTime(2026, 10, 10, 18),
      enabled: false,
    );
    final draft = TaskDraft.fromTask(
      previous,
      _catalog,
      _groups,
    ).copyWith(date: DateTime(2026, 10, 25), enabled: true);
    final task = draft.toTask(id: 't', groups: _groups, previous: previous);
    expect(task.oneTimeAt, DateTime(2026, 10, 25, 18));
    expect(task.lastRunAt, isNull);
    expect(task.enabled, isTrue);
  });

  test('a command not in the catalog loads as a command string', () {
    const task = ScheduledTask(
      id: 't',
      name: '',
      command: 'VXX:LPMI1=1',
      commandLabel: 'Lamp mode',
      target: ScheduleTarget.group,
      targetGroupIds: ['g1', 'gone'],
      scheduleType: ScheduleType.daily,
      timeOfDay: '22:30',
    );
    final draft = TaskDraft.fromTask(task, _catalog, _groups);
    expect(draft.useCommandString, isTrue);
    expect(draft.stringName, 'Lamp mode');
    expect(draft.stringCommand, 'VXX:LPMI1=1');
    expect(draft.groupIds, {'g1'});
    expect((draft.hour, draft.minute), (22, 30));
  });

  group('a Command Library entry', () {
    ScheduledCommand entry(String id) =>
        _catalog.firstWhere((c) => c.entry?.id == id);
    TaskDraft picked(String id) => const TaskDraft.blank().pick(entry(id));

    test('starts with nothing set, and says what is missing', () {
      for (final (id, error, message) in [
        ('picture-mode', DraftError.option, 'Select an option'),
        ('freeze', DraftError.onOff, 'Select On or Off'),
        ('contrast', DraftError.number, 'Enter a number from 1 to 63'),
        ('balance', DraftError.number, 'Enter a number from -16 to 16'),
        (
          'hlg-system-gamma',
          DraftError.number,
          'Enter a number from 1.00 to 1.62',
        ),
      ]) {
        final d = picked(id);
        expect((d.optionId, d.number), (null, null));
        expect(d.errors(now), [error], reason: id);
        expect(d.messageOf(error), message);
        expect(d.commandLabel, entry(id).label);
      }
      expect(picked('auto-setup').errors(now), isEmpty);
    });

    test('to a task and back, for every kind', () {
      for (final (draft, command, label, option, value) in [
        (
          picked('picture-mode').copyWith(optionId: 'cinema'),
          'VPM:CIN',
          'Picture mode: Cinema',
          'cinema',
          null,
        ),
        (
          picked('quad-pixel-drive').copyWith(optionId: 'off'),
          'VXX:QPDI1=+00000',
          '${entry('quad-pixel-drive').label}: Off',
          'off',
          null,
        ),
        (
          picked('contrast').copyWith(number: 40),
          'VCN:040',
          'Contrast: 40',
          null,
          40,
        ),
        (
          picked('hlg-system-gamma').copyWith(number: 120),
          'VXX:HLGS1=1.20',
          'HDR HLG system gamma: 1.20',
          null,
          1.2,
        ),
        (picked('auto-setup'), 'OAS', 'Auto setup', null, null),
      ]) {
        expect(draft.errors(now), isEmpty, reason: label);
        final task = draft.toTask(id: 't', groups: _groups);
        expect(task.command, command);
        expect(task.commandLabel, label);
        expect(task.name, '$label, 08:00');
        expect(task.entryId, draft.entry!.id);
        expect(task.optionId, option);
        expect(task.value, value);
        expect(TaskDraft.fromTask(task, _catalog, _groups), draft);
      }
    });

    test('another command drops the value, the same one keeps it', () {
      final d = picked('contrast').copyWith(number: 40);
      expect(d.pick(entry('contrast')).number, 40);
      expect(d.pick(entry('brightness')).number, isNull);
      final option = picked('picture-mode').copyWith(optionId: 'cinema');
      expect(option.pick(_powerOn).optionId, isNull);
      expect(option.pick(_powerOn).errors(now), isEmpty);
    });

    test('what it is set to makes a draft differ', () {
      final d = picked('contrast').copyWith(number: 40);
      expect(d.copyWith(number: 41), isNot(d));
      expect(d.copyWith(clearValue: true), isNot(d));
      final option = picked('picture-mode').copyWith(optionId: 'cinema');
      expect(option.copyWith(optionId: 'natural'), isNot(option));
    });

    test('a built-in, custom or typed command stores no entry', () {
      for (final draft in [
        const TaskDraft.blank().pick(_powerOn),
        const TaskDraft(
          useCommandString: true,
          stringName: 'Look',
          stringCommand: 'VPM:CIN',
        ),
        // The entry picked before the string was typed.
        picked('picture-mode').copyWith(
          optionId: 'cinema',
          useCommandString: true,
          stringName: 'Look',
          stringCommand: 'VPM:NAT',
        ),
      ]) {
        final task = draft.toTask(id: 't', groups: _groups);
        expect((task.entryId, task.optionId, task.value), (null, null, null));
      }
    });

    test('ids this version does not know: the saved command, nothing to set, '
        'kept on saving', () {
      for (final (id, option, value) in [
        ('from-the-future', 'x', null),
        ('picture-mode', 'from-the-future', null),
        ('contrast', null, 900),
      ]) {
        final task = ScheduledTask(
          id: 't',
          name: 'Some look: Bright, 08:00',
          command: 'VXX:NEWI1=+00001',
          commandLabel: 'Some look: Bright',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.daily,
          timeOfDay: '08:00',
          entryId: id,
          optionId: option,
          value: value,
        );
        final draft = TaskDraft.fromTask(task, _catalog, _groups);
        expect(draft.useCommandString, isFalse);
        expect(draft.entry, isNull);
        expect(draft.commandLabel, 'Some look: Bright');
        expect(draft.commandName, (name: 'Some look', value: 'Bright'));
        expect(draft.errors(now), isEmpty);
        expect(draft.toTask(id: 't', groups: _groups), task);
        // Another command takes the ids away.
        final other = draft.pick(_powerOn).toTask(id: 't', groups: _groups);
        expect(
          (other.entryId, other.optionId, other.value),
          (null, null, null),
        );
      }
    });
  });

  test('next run of the draft', () {
    final daily = TaskDraft(command: _powerOn, hour: 13);
    expect(daily.nextRun(now), DateTime(2026, 10, 19, 13));
    final once = daily.copyWith(
      scheduleType: ScheduleType.once,
      date: DateTime(2026, 10, 18),
    );
    expect(once.nextRun(now), isNull);
  });
}
