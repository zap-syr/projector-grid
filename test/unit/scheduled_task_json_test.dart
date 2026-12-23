import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task_command.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task_json.dart';
import 'package:projector_grid/features/workspace/domain/task_draft.dart';

Map<String, dynamic> _json([Map<String, dynamic> extra = const {}]) => {
  'id': 't1',
  'name': 'Shutter close, 22:30',
  'command': 'OSH:1',
  'commandLabel': 'Shutter close',
  'target': 'group',
  'scheduleType': 'daily',
  'timeOfDay': '22:30',
  'enabled': true,
  ...extra,
};

void main() {
  group('targetGroupId to targetGroupIds', () {
    test('an old file with one targetGroupId reads as a one-item list', () {
      final task = scheduledTaskFromJson(_json({'targetGroupId': 'g1'}));
      expect(task.targetGroupIds, ['g1']);
    });

    test('targetGroupIds wins over the old field', () {
      final task = scheduledTaskFromJson(
        _json({
          'targetGroupId': 'g1',
          'targetGroupIds': ['g1', 'g2'],
        }),
      );
      expect(task.targetGroupIds, ['g1', 'g2']);
    });

    test('neither field: no groups', () {
      expect(scheduledTaskFromJson(_json()).targetGroupIds, isEmpty);
    });

    test('writes the list and the first id for older apps', () {
      final json = scheduledTaskToJson(
        scheduledTaskFromJson(
          _json({
            'targetGroupIds': ['g2', 'g1'],
          }),
        ),
      );
      expect(json['targetGroupIds'], ['g2', 'g1']);
      expect(json['targetGroupId'], 'g2');
    });

    test('an all-projectors task writes neither', () {
      final json = scheduledTaskToJson(
        scheduledTaskFromJson(_json({'target': 'all'})),
      );
      expect(json.containsKey('targetGroupIds'), isFalse);
      expect(json.containsKey('targetGroupId'), isFalse);
    });
  });

  test('round-trips every field', () {
    final task = ScheduledTask(
      id: 't2',
      name: 'Power on, 18:00',
      command: 'PON',
      commandLabel: 'Power on',
      target: ScheduleTarget.group,
      targetGroupIds: const ['a', 'b'],
      scheduleType: ScheduleType.once,
      oneTimeAt: DateTime(2026, 10, 18, 18),
      enabled: false,
      lastRunAt: DateTime(2026, 10, 18, 18, 0, 3),
    );
    expect(scheduledTaskFromJson(scheduledTaskToJson(task)), task);
  });

  group('a Command Library entry', () {
    ScheduledTask read(Map<String, dynamic> extra) =>
        scheduledTaskFromJson(_json({'target': 'all', ...extra}));

    test('round-trips with an option, On or Off, a number and nothing', () {
      for (final extra in <Map<String, dynamic>>[
        {'entry': 'picture-mode', 'option': 'cinema'},
        {'entry': 'freeze', 'option': 'on'},
        {'entry': 'contrast', 'value': 40},
        {'entry': 'hlg-system-gamma', 'value': 1.2},
        {'entry': 'auto-setup'},
      ]) {
        final json = scheduledTaskToJson(read(extra));
        for (final key in ['entry', 'option', 'value']) {
          expect(json[key], extra[key], reason: '$extra $key');
          expect(json.containsKey(key), extra.containsKey(key));
        }
        // As a file holds it.
        final stored = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
        expect(scheduledTaskFromJson(stored), read(extra));
      }
    });

    test('ids this version does not know are kept', () {
      const extra = {'entry': 'from-the-future', 'option': 'x', 'value': 7};
      final json = scheduledTaskToJson(read(extra));
      expect(json, containsPair('entry', 'from-the-future'));
      expect(json, containsPair('option', 'x'));
      expect(json, containsPair('value', 7));
    });

    test('a field of another type counts as not there: the saved string runs '
        'and the field is not written again', () {
      for (final (bad, extra) in <(String, Map<String, dynamic>)>[
        ('entry', {'entry': 5}),
        ('entry', {'entry': true, 'option': 'cinema'}),
        ('option', {'entry': 'freeze', 'option': true}),
        ('option', {'entry': 'picture-mode', 'option': 1}),
        ('value', {'entry': 'contrast', 'value': '40'}),
        (
          'value',
          {
            'entry': 'contrast',
            'value': [40],
          },
        ),
        ('value', {'entry': 'contrast', 'value': double.infinity}),
      ]) {
        final task = read(extra);
        expect(taskLibrarySend(task), isNull, reason: '$extra');
        expect(task.command, 'OSH:1');
        expect(taskCommandLabel(task), 'Shutter close', reason: '$extra');
        final json = scheduledTaskToJson(task);
        for (final key in ['entry', 'option', 'value']) {
          expect(
            json[key],
            key == bad ? isNull : extra[key],
            reason: '$extra $key',
          );
        }
        jsonEncode(json);
      }
    });

    test('an old file has none, and is written as before', () {
      final task = read(const {});
      expect((task.entryId, task.optionId, task.value), (null, null, null));
      expect(scheduledTaskToJson(task).keys.toSet(), {
        'id',
        'name',
        'command',
        'commandLabel',
        'target',
        'scheduleType',
        'timeOfDay',
        'enabled',
      });
    });

    test('an older version finds the command and its name', () {
      final draft = TaskDraft(
        command: ScheduledCommand.library(libraryEntryById('picture-mode')!),
        optionId: 'cinema',
      );
      final json = scheduledTaskToJson(draft.toTask(id: 't', groups: const []));
      expect(json['command'], 'VPM:CIN');
      expect(json['commandLabel'], 'Picture mode: Cinema');
      expect(json['name'], 'Picture mode: Cinema, 08:00');
      // It drops what it does not know; what is left is a typed command.
      for (final key in ['entry', 'option', 'value']) {
        json.remove(key);
      }
      final left = TaskDraft.fromTask(
        scheduledTaskFromJson(json),
        scheduledCommandCatalog(const []),
        const [],
      );
      expect(left.useCommandString, isTrue);
      expect(left.stringName, 'Picture mode: Cinema');
      expect(left.stringCommand, 'VPM:CIN');
    });
  });
}
