import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/log_event.dart';
import '../../domain/panel_support.dart';
import '../../domain/project_file_key.dart';
import '../../domain/schedule_due.dart';
import '../../domain/schedule_status.dart';
import '../../domain/scheduled_task.dart';
import '../../domain/scheduled_task_command.dart';
import 'event_log_provider.dart';
import 'workspace_provider.dart';

part 'scheduled_tasks_provider.g.dart';

@Riverpod(keepAlive: true)
class ScheduledTasksNotifier extends _$ScheduledTasksNotifier {
  Timer? _schedulerTimer;

  @override
  List<ScheduledTask> build() {
    _startScheduler();
    ref.onDispose(() => _schedulerTimer?.cancel());
    return [];
  }

  void _startScheduler() {
    _schedulerTimer?.cancel();
    _scheduleNextTick();
  }

  static DateTime _nextMinute(DateTime now) => DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    now.minute,
  ).add(const Duration(minutes: 1));

  void _scheduleNextTick() {
    final now = DateTime.now();
    _schedulerTimer = Timer(_nextMinute(now).difference(now), () {
      _scheduleNextTick();
      _checkAndExecuteTasks();
    });
  }

  /// The tasks a tick has taken to run, by id, with the time of that tick.
  /// They go out one after another, so a send can outlast the minute; another
  /// project clears this, and none of the old one's tasks is sent after that.
  /// Ticks are told apart by the instance: two can read the same clock value.
  final _taken = <String, DateTime>{};

  /// What this app session sent, by project file (null: not saved yet) and
  /// then by task and its one-time date, with the time of the tick. A file
  /// opened again without a save has lost these runs.
  final _ran = <String?, Map<(String id, DateTime? at), DateTime>>{};

  /// The key of the open project in [_ran].
  String? _file;

  Future<void> _checkAndExecuteTasks() async {
    final now = DateTime.now();
    final due = [
      for (final t in state)
        if (t.enabled && isTaskDue(t, now) && !_isTaken(t)) t.id,
    ];
    for (final id in due) {
      _taken[id] = now;
    }
    try {
      for (final id in due) {
        final task = _takenTask(id, now);
        if (task == null) continue;
        await _execute(task, now);
        // The next task's _execute reads a provider first thing.
        if (!ref.mounted) return;
      }
    } finally {
      _taken.removeWhere((_, tick) => identical(tick, now));
    }
  }

  /// Whether an earlier tick is sending [task] or will. Not once the task was
  /// moved to another time: that tick then leaves it out.
  bool _isTaken(ScheduledTask task) {
    final tick = _taken[task.id];
    return tick != null && isTaskDue(task, tick);
  }

  /// The task [id] that the tick at [tick] took, as it is now; null when it is
  /// not to be sent any more: deleted, switched off, moved to another time, or
  /// its project is gone.
  ScheduledTask? _takenTask(String id, DateTime tick) {
    if (!identical(_taken[id], tick)) return null;
    final task = state.where((t) => t.id == id).firstOrNull;
    // Due at its tick, not now: a daily task that waited past its minute
    // still runs.
    return task != null && task.enabled && isTaskDue(task, tick) ? task : null;
  }

  Future<void> _execute(ScheduledTask task, DateTime now) async {
    (_ran[_file] ??= {})[(task.id, task.oneTimeAt)] = now;
    final wsNotifier = ref.read(workspaceProvider.notifier);
    // The command's row names the task, so no line of its own follows.
    final source = CommandSource.schedule(task.name);
    // Only a Library entry says who takes it; any other command goes to
    // every projector of the target.
    final sent = taskLibrarySend(task);
    final entry = sent?.entry;
    final command = sent?.command ?? task.command;
    final takes = entry == null
        ? null
        : (String model) => projectorTakes(entry, model, sent!.option);

    if (task.target == ScheduleTarget.all) {
      await wsNotifier.sendCommandToAll(command, source: source, takes: takes);
    } else if (task.targetGroupIds.isNotEmpty) {
      await wsNotifier.sendCommandToGroups(
        task.targetGroupIds.toSet(),
        command,
        source: source,
        takes: takes,
      );
    }
    // Another project's task can have the same id: copies share them.
    if (!ref.mounted || !identical(_taken[task.id], now)) return;

    state = [
      for (final t in state)
        // A one-time task moved to another date during the send is still to
        // run.
        if (t.id == task.id && t.oneTimeAt == task.oneTimeAt)
          _asRun(t, now)
        else
          t,
    ];
  }

  static ScheduledTask _asRun(ScheduledTask t, DateTime at) => t.copyWith(
    lastRunAt: at,
    enabled: t.enabled && t.scheduleType != ScheduleType.once,
  );

  // ── CRUD ───────────────────────────────────────────────────────────────────

  /// Replaces the project's tasks with those of [file], or of a new project
  /// when it is null.
  void loadTasks(List<ScheduledTask> tasks, {String? file}) {
    final key = file == null ? null : projectFileKey(file);
    final ran = key == null ? null : _ran[key];
    final loaded = [
      for (final t in tasks)
        if (ran?[(t.id, t.oneTimeAt)] case final at?) _asRun(t, at) else t,
    ];
    _logNotRun(loaded, key);
    if (key == null) _ran.remove(null);
    _taken.clear();
    _detached.clear();
    _file = key;
    state = loaded;
  }

  /// The open project is now the one in [file].
  void savedAs(String file) {
    final key = projectFileKey(file);
    if (key == _file) return;
    _ran[key] = {...?_ran[_file]};
    _file = key;
  }

  /// One line for each task that waited for its turn and is left out because
  /// the project [key] with the tasks [loaded] replaces its own.
  void _logNotRun(List<ScheduledTask> loaded, String? key) {
    final again = key != null && key == _file;
    final reason = key == null
        ? 'a new project was started'
        : again
        ? 'the project was opened again'
        : 'another project was opened';
    // A tick comes just after its minute.
    final nextTick = _nextMinute(DateTime.now())
        .add(const Duration(milliseconds: 1));
    for (final MapEntry(key: id, value: tick) in _taken.entries) {
      final task = _takenTask(id, tick);
      if (task == null) continue;
      // Already being sent.
      if (identical(_ran[_file]?[(id, task.oneTimeAt)], tick)) continue;
      // A one-time task has its grace: the next tick runs it after all.
      if (again &&
          loaded.any(
            (t) =>
                t.id == id &&
                t.scheduleType == ScheduleType.once &&
                t.enabled &&
                isTaskDue(t, nextTick),
          )) {
        continue;
      }
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: LogSeverity.warning,
              type: LogEventType.command,
              message: 'Scheduled task "${task.name}" did not run: $reason',
            ),
          );
    }
  }

  void add(ScheduledTask task) {
    state = [...state, task];
  }

  void update(ScheduledTask task) {
    state = state.map((t) => t.id == task.id ? task : t).toList();
  }

  void remove(String id) {
    state = state.where((t) => t.id != id).toList();
  }

  /// Removes the completed and not-run one-time tasks (the list's *Clear*).
  void clearFinished(DateTime now) {
    if (!state.any((t) => isTaskFinished(t, now))) return;
    state = state.where((t) => !isTaskFinished(t, now)).toList();
  }

  /// Called when group [groupId] is deleted: every task drops it, and one
  /// left with no group is switched off (it would fire on schedule and reach
  /// no projector) until the user picks a new target.
  void detachGroup(String groupId) => _dropGroups((id) => id == groupId);

  /// After an undo or redo puts the group list back to [groupIds]: tasks
  /// drop the groups that are gone, and get back the ones they lost to an
  /// earlier detach once those return.
  void syncGroups(Set<String> groupIds) {
    _dropGroups((id) => !groupIds.contains(id));
    _reattach(groupIds);
  }

  // Undo and redo don't snapshot tasks, so what a detach took is kept here
  // per group id: the task and whether it was on before.
  final _detached = <String, List<({String taskId, bool enabled})>>{};

  void _dropGroups(bool Function(String id) gone) {
    bool touches(ScheduledTask t) => t.targetGroupIds.any(gone);
    if (!state.any(touches)) return;
    for (final t in state) {
      for (final id in t.targetGroupIds.where(gone)) {
        (_detached[id] ??= []).add((taskId: t.id, enabled: t.enabled));
      }
    }
    state = [
      for (final t in state)
        if (touches(t))
          _withGroups(t, t.targetGroupIds.where((id) => !gone(id)).toList())
        else
          t,
    ];
  }

  void _reattach(Set<String> groupIds) {
    final back = [
      for (final id in groupIds)
        if (_detached.remove(id) case final records?)
          for (final r in records)
            (groupId: id, taskId: r.taskId, on: r.enabled),
    ];
    if (back.isEmpty) return;
    state = [
      for (final t in state)
        // A task since aimed at all projectors has no groups by choice: it
        // gets nothing back, and stays on or off as it is.
        if (back.where((b) => b.taskId == t.id).toList() case final mine
            when mine.isNotEmpty && t.target != ScheduleTarget.all)
          t.copyWith(
            targetGroupIds: [
              ...t.targetGroupIds,
              for (final b in mine)
                if (!t.targetGroupIds.contains(b.groupId)) b.groupId,
            ],
            // Only the switch-off the detach did is undone: a task the user
            // has since re-aimed or switched keeps its own state.
            enabled:
                t.enabled ||
                (t.targetGroupIds.isEmpty && mine.any((b) => b.on)),
          )
        else
          t,
    ];
  }

  static ScheduledTask _withGroups(ScheduledTask t, List<String> ids) =>
      t.copyWith(
        targetGroupIds: ids,
        enabled:
            t.enabled && (ids.isNotEmpty || t.target == ScheduleTarget.all),
      );

  void toggleEnabled(String id) {
    state = state.map((t) {
      if (t.id != id) return t;
      if (!t.enabled && !taskHasTarget(t)) return t;
      return t.copyWith(enabled: !t.enabled);
    }).toList();
  }
}
