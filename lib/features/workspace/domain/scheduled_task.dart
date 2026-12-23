import 'package:freezed_annotation/freezed_annotation.dart';

part 'scheduled_task.freezed.dart';

enum ScheduleTarget { all, group }

enum ScheduleType { once, daily, weekly }

@Freezed(makeCollectionsUnmodifiable: false)
abstract class ScheduledTask with _$ScheduledTask {
  const factory ScheduledTask({
    required String id,
    required String name,
    required String command,
    required String commandLabel,
    required ScheduleTarget target,
    @Default(<String>[]) List<String> targetGroupIds,
    required ScheduleType scheduleType,
    DateTime? oneTimeAt,
    String? timeOfDay,
    List<int>? weekdays,
    @Default(true) bool enabled,
    DateTime? lastRunAt,

    /// The Command Library entry the task sends, null for every other
    /// command. [command] and [commandLabel] hold what it sends as text, for
    /// a version that does not know the entry or its option.
    String? entryId,

    /// What the entry is set to: the id of a Choice's option or `on` / `off`,
    /// or the number of a Value as a person reads it.
    String? optionId,
    num? value,
  }) = _ScheduledTask;
}

/// False for a group task whose groups were all deleted: it would fire on
/// schedule and reach no projector, so it can't be switched on until it
/// gets a new target.
bool taskHasTarget(ScheduledTask task) =>
    task.target == ScheduleTarget.all || task.targetGroupIds.isNotEmpty;
