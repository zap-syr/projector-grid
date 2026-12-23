import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/task_draft.dart';
import 'package:projector_grid/features/workspace/domain/task_support.dart';

PanelTarget _p(String id, String model) =>
    (id: id, model: model, address: '10.0.0.$id');

TaskDraft _draft(String entry, {String? option, int? number}) => TaskDraft(
  command: ScheduledCommand.library(libraryEntryById(entry)!),
  optionId: option,
  number: number,
);

void main() {
  final rq = _p('1', 'PT-RQ35K');
  final rz = _p('2', 'PT-RZ570');
  final unknown = _p('3', 'PT-ZZ9999');

  test('the projectors of the target, in workspace order', () {
    final project = [
      (projector: rq, groupId: 'a'),
      (projector: rz, groupId: null),
      (projector: unknown, groupId: 'b'),
    ];
    const all = TaskDraft.blank();
    expect(taskTargets(all, project), [rq, rz, unknown]);
    final groups = all.copyWith(
      target: ScheduleTarget.group,
      groupIds: {'b', 'a'},
    );
    expect(taskTargets(groups, project), [rq, unknown]);
    expect(taskTargets(groups.copyWith(groupIds: {}), project), isEmpty);
  });

  group('the options of a Choice', () {
    final entry = libraryEntryById('picture-mode')!;
    final kind = entry.kind as ChoiceKind;
    List<String> ids(String? picked, List<PanelTarget> targets) => [
      for (final o in taskOptions(entry, kind, picked, targets)) o.id,
    ];

    test('only those at least one projector of the target takes', () {
      expect(ids(null, [rq]), isNot(contains('rec-709')));
      expect(ids(null, [rz]), contains('rec-709'));
      expect(ids(null, [rz]), isNot(contains('user')));
      expect(ids(null, [rq, rz]), containsAll(['user', 'rec-709']));
    });

    test('the picked one stays, whatever the target takes', () {
      expect(ids('rec-709', [rq]), contains('rec-709'));
    });

    test('all of them without a target or with an unknown model', () {
      final all = [for (final o in kind.options) o.id];
      expect(ids(null, const []), all);
      expect(ids(null, [unknown]), all);
    });
  });

  group('the amber line', () {
    test('counts those that do not take the entry, and names them', () {
      final note = taskSupportNote(_draft('lens-memory-load'), [rq, rz])!;
      expect(note.line, 'Not supported by 1 of 2 projectors');
      expect(note.listed, [rz]);
    });

    test('follows the picked option', () {
      expect(taskSupportNote(_draft('picture-mode'), [rq, rz]), isNull);
      final note = taskSupportNote(_draft('picture-mode', option: 'rec-709'), [
        rq,
        rz,
      ])!;
      expect(note.listed, [rq]);
    });

    test('nobody of the target', () {
      expect(
        taskSupportNote(_draft('lens-memory-load'), [rz])!.line,
        'Not supported by the projector',
      );
      expect(
        taskSupportNote(_draft('lens-memory-load'), [
          rz,
          _p('4', 'PT-RZ570'),
        ])!.line,
        'Not supported by any of 2 projectors',
      );
    });

    test('none for an unknown model, no target and other commands', () {
      expect(taskSupportNote(_draft('lens-memory-load'), [unknown]), isNull);
      expect(taskSupportNote(_draft('lens-memory-load'), const []), isNull);
      final builtIn = TaskDraft(command: builtInScheduledCommands.first);
      expect(taskSupportNote(builtIn, [rz]), isNull);
    });
  });

  group('the red line', () {
    test('every entry that always asks has one', () {
      for (final e in kLibraryCatalog.where((e) => e.dangerous)) {
        final line = taskRiskLine(_draft(e.id), 3)!;
        expect(line, startsWith('Runs without asking. '), reason: e.id);
        expect(line, isNot(contains('{')), reason: e.id);
        expect(line, endsWith('.'), reason: e.id);
      }
    });

    test('names the option and how many projectors it is', () {
      expect(
        taskRiskLine(_draft('projection-method'), 3),
        'Runs without asking. '
        'The picture flips on the projectors until it is set back.',
      );
      expect(
        taskRiskLine(_draft('projection-method'), 1),
        'Runs without asking. '
        'The picture flips on the projector until it is set back.',
      );
      final kind = libraryEntryById('lens-memory-save')!.kind as ChoiceKind;
      final option = kind.options[1];
      expect(
        taskRiskLine(_draft('lens-memory-save', option: option.id), 3),
        'Runs without asking. '
        'Overwrites the lens position stored in ${option.label}.',
      );
      expect(
        taskRiskLine(_draft('lens-memory-save'), 3),
        'Runs without asking. '
        'Overwrites the lens position stored in the chosen option.',
      );
    });

    test('none for the rest', () {
      expect(taskRiskLine(_draft('picture-mode'), 3), isNull);
      expect(taskRiskLine(const TaskDraft.blank(), 3), isNull);
    });
  });
}
