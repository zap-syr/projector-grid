/// What the Scheduled Tasks editor says about a picked Library entry for the
/// projectors the task would reach. Pure: which options are listed, the
/// amber line and the red one.
library;

import 'command_library/library_entry.dart';
import 'confirm_wording.dart';
import 'panel_support.dart';
import 'scheduled_task.dart';
import 'task_draft.dart';

/// A projector of the project as the editor needs it: who it is and its group.
typedef TaskProjector = ({PanelTarget projector, String? groupId});

/// The projectors of [project] that [draft] would reach, in workspace order.
List<PanelTarget> taskTargets(TaskDraft draft, List<TaskProjector> project) => [
  for (final p in project)
    if (draft.target == ScheduleTarget.all ||
        draft.groupIds.contains(p.groupId))
      p.projector,
];

/// The options the editor lists for a Choice: those at least one of [targets]
/// takes, and [picked] whatever takes it, so a pick is never swapped by a
/// change of the target. Every option when no target takes any (a project
/// whose projectors come later).
List<LibraryOption> taskOptions(
  LibraryEntry entry,
  ChoiceKind kind,
  String? picked,
  List<PanelTarget> targets,
) {
  final taken = {
    for (final o in kind.options)
      if (targets.any((t) => projectorTakes(entry, t.model, o))) o.id,
  };
  return [
    for (final o in kind.options)
      if (taken.isEmpty || taken.contains(o.id) || o.id == picked) o,
  ];
}

/// The amber line: the [targets] that do not take what [draft] sends (the
/// entry alone while nothing is set), or null when all do or nothing is known.
PanelSupportNote? taskSupportNote(TaskDraft draft, List<PanelTarget> targets) {
  final entry = draft.entry;
  if (entry == null) return null;
  final option = draft.librarySend?.option;
  final skipped = [
    for (final t in targets)
      if (!projectorTakes(entry, t.model, option)) t,
  ];
  return skipped.isEmpty
      ? null
      : PanelSupportNote.taskNotSupported(skipped, targets.length);
}

/// The red line of an entry that always asks on the panel: a task does not.
/// [reached] is how many projectors the task would reach. Null for the rest.
String? taskRiskLine(TaskDraft draft, int reached) {
  final entry = draft.entry;
  if (entry == null || !entry.dangerous) return null;
  final risk = entryRiskText(
    entry,
    targets: reached == 1 ? 'the projector' : 'the projectors',
    option: draft.librarySend?.option?.label,
  );
  return risk == null ? _noQuestion : '$_noQuestion $risk';
}

const _noQuestion = 'Runs without asking.';
