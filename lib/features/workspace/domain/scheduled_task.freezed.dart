// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'scheduled_task.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ScheduledTask {

 String get id; String get name; String get command; String get commandLabel; ScheduleTarget get target; List<String> get targetGroupIds; ScheduleType get scheduleType; DateTime? get oneTimeAt; String? get timeOfDay; List<int>? get weekdays; bool get enabled; DateTime? get lastRunAt;/// The Command Library entry the task sends, null for every other
/// command. [command] and [commandLabel] hold what it sends as text, for
/// a version that does not know the entry or its option.
 String? get entryId;/// What the entry is set to: the id of a Choice's option or `on` / `off`,
/// or the number of a Value as a person reads it.
 String? get optionId; num? get value;
/// Create a copy of ScheduledTask
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ScheduledTaskCopyWith<ScheduledTask> get copyWith => _$ScheduledTaskCopyWithImpl<ScheduledTask>(this as ScheduledTask, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ScheduledTask;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ScheduledTask&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.command, _this.command) || other.command == _this.command)&&(identical(other.commandLabel, _this.commandLabel) || other.commandLabel == _this.commandLabel)&&(identical(other.target, _this.target) || other.target == _this.target)&&const DeepCollectionEquality().equals(other.targetGroupIds, _this.targetGroupIds)&&(identical(other.scheduleType, _this.scheduleType) || other.scheduleType == _this.scheduleType)&&(identical(other.oneTimeAt, _this.oneTimeAt) || other.oneTimeAt == _this.oneTimeAt)&&(identical(other.timeOfDay, _this.timeOfDay) || other.timeOfDay == _this.timeOfDay)&&const DeepCollectionEquality().equals(other.weekdays, _this.weekdays)&&(identical(other.enabled, _this.enabled) || other.enabled == _this.enabled)&&(identical(other.lastRunAt, _this.lastRunAt) || other.lastRunAt == _this.lastRunAt)&&(identical(other.entryId, _this.entryId) || other.entryId == _this.entryId)&&(identical(other.optionId, _this.optionId) || other.optionId == _this.optionId)&&(identical(other.value, _this.value) || other.value == _this.value));
}


@override
int get hashCode {
  final _this = this as ScheduledTask;
  return Object.hash(runtimeType,_this.id,_this.name,_this.command,_this.commandLabel,_this.target,const DeepCollectionEquality().hash(_this.targetGroupIds),_this.scheduleType,_this.oneTimeAt,_this.timeOfDay,const DeepCollectionEquality().hash(_this.weekdays),_this.enabled,_this.lastRunAt,_this.entryId,_this.optionId,_this.value);
}

@override
String toString() {
  final _this = this as ScheduledTask;
  return 'ScheduledTask(id: ${_this.id}, name: ${_this.name}, command: ${_this.command}, commandLabel: ${_this.commandLabel}, target: ${_this.target}, targetGroupIds: ${_this.targetGroupIds}, scheduleType: ${_this.scheduleType}, oneTimeAt: ${_this.oneTimeAt}, timeOfDay: ${_this.timeOfDay}, weekdays: ${_this.weekdays}, enabled: ${_this.enabled}, lastRunAt: ${_this.lastRunAt}, entryId: ${_this.entryId}, optionId: ${_this.optionId}, value: ${_this.value})';
}


}

/// @nodoc
abstract mixin class $ScheduledTaskCopyWith<$Res>  {
  factory $ScheduledTaskCopyWith(ScheduledTask value, $Res Function(ScheduledTask) _then) = _$ScheduledTaskCopyWithImpl;
@useResult
$Res call({
 String id, String name, String command, String commandLabel, ScheduleTarget target, List<String> targetGroupIds, ScheduleType scheduleType, DateTime? oneTimeAt, String? timeOfDay, List<int>? weekdays, bool enabled, DateTime? lastRunAt, String? entryId, String? optionId, num? value
});




}
/// @nodoc
class _$ScheduledTaskCopyWithImpl<$Res>
    implements $ScheduledTaskCopyWith<$Res> {
  _$ScheduledTaskCopyWithImpl(this._self, this._then);

  final ScheduledTask _self;
  final $Res Function(ScheduledTask) _then;

/// Create a copy of ScheduledTask
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? name = null,Object? command = null,Object? commandLabel = null,Object? target = null,Object? targetGroupIds = null,Object? scheduleType = null,Object? oneTimeAt = freezed,Object? timeOfDay = freezed,Object? weekdays = freezed,Object? enabled = null,Object? lastRunAt = freezed,Object? entryId = freezed,Object? optionId = freezed,Object? value = freezed,}) {
  return _then(ScheduledTask(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,command: null == command ? _self.command : command // ignore: cast_nullable_to_non_nullable
as String,commandLabel: null == commandLabel ? _self.commandLabel : commandLabel // ignore: cast_nullable_to_non_nullable
as String,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as ScheduleTarget,targetGroupIds: null == targetGroupIds ? _self.targetGroupIds : targetGroupIds // ignore: cast_nullable_to_non_nullable
as List<String>,scheduleType: null == scheduleType ? _self.scheduleType : scheduleType // ignore: cast_nullable_to_non_nullable
as ScheduleType,oneTimeAt: freezed == oneTimeAt ? _self.oneTimeAt : oneTimeAt // ignore: cast_nullable_to_non_nullable
as DateTime?,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as String?,weekdays: freezed == weekdays ? _self.weekdays : weekdays // ignore: cast_nullable_to_non_nullable
as List<int>?,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,lastRunAt: freezed == lastRunAt ? _self.lastRunAt : lastRunAt // ignore: cast_nullable_to_non_nullable
as DateTime?,entryId: freezed == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String?,optionId: freezed == optionId ? _self.optionId : optionId // ignore: cast_nullable_to_non_nullable
as String?,value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as num?,
  ));
}

}


/// Adds pattern-matching-related methods to [ScheduledTask].
extension ScheduledTaskPatterns on ScheduledTask {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ScheduledTask value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ScheduledTask() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ScheduledTask value)  $default,){
final _that = this;
switch (_that) {
case _ScheduledTask():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ScheduledTask value)?  $default,){
final _that = this;
switch (_that) {
case _ScheduledTask() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String name,  String command,  String commandLabel,  ScheduleTarget target,  List<String> targetGroupIds,  ScheduleType scheduleType,  DateTime? oneTimeAt,  String? timeOfDay,  List<int>? weekdays,  bool enabled,  DateTime? lastRunAt,  String? entryId,  String? optionId,  num? value)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ScheduledTask() when $default != null:
return $default(_that.id,_that.name,_that.command,_that.commandLabel,_that.target,_that.targetGroupIds,_that.scheduleType,_that.oneTimeAt,_that.timeOfDay,_that.weekdays,_that.enabled,_that.lastRunAt,_that.entryId,_that.optionId,_that.value);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String name,  String command,  String commandLabel,  ScheduleTarget target,  List<String> targetGroupIds,  ScheduleType scheduleType,  DateTime? oneTimeAt,  String? timeOfDay,  List<int>? weekdays,  bool enabled,  DateTime? lastRunAt,  String? entryId,  String? optionId,  num? value)  $default,) {final _that = this;
switch (_that) {
case _ScheduledTask():
return $default(_that.id,_that.name,_that.command,_that.commandLabel,_that.target,_that.targetGroupIds,_that.scheduleType,_that.oneTimeAt,_that.timeOfDay,_that.weekdays,_that.enabled,_that.lastRunAt,_that.entryId,_that.optionId,_that.value);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String name,  String command,  String commandLabel,  ScheduleTarget target,  List<String> targetGroupIds,  ScheduleType scheduleType,  DateTime? oneTimeAt,  String? timeOfDay,  List<int>? weekdays,  bool enabled,  DateTime? lastRunAt,  String? entryId,  String? optionId,  num? value)?  $default,) {final _that = this;
switch (_that) {
case _ScheduledTask() when $default != null:
return $default(_that.id,_that.name,_that.command,_that.commandLabel,_that.target,_that.targetGroupIds,_that.scheduleType,_that.oneTimeAt,_that.timeOfDay,_that.weekdays,_that.enabled,_that.lastRunAt,_that.entryId,_that.optionId,_that.value);case _:
  return null;

}
}

}

/// @nodoc


class _ScheduledTask implements ScheduledTask {
  const _ScheduledTask({required this.id, required this.name, required this.command, required this.commandLabel, required this.target, this.targetGroupIds = const <String>[], required this.scheduleType, this.oneTimeAt, this.timeOfDay, this.weekdays, this.enabled = true, this.lastRunAt, this.entryId, this.optionId, this.value});
  

@override final  String id;
@override final  String name;
@override final  String command;
@override final  String commandLabel;
@override final  ScheduleTarget target;
@override@JsonKey() final  List<String> targetGroupIds;
@override final  ScheduleType scheduleType;
@override final  DateTime? oneTimeAt;
@override final  String? timeOfDay;
@override final  List<int>? weekdays;
@override@JsonKey() final  bool enabled;
@override final  DateTime? lastRunAt;
/// The Command Library entry the task sends, null for every other
/// command. [command] and [commandLabel] hold what it sends as text, for
/// a version that does not know the entry or its option.
@override final  String? entryId;
/// What the entry is set to: the id of a Choice's option or `on` / `off`,
/// or the number of a Value as a person reads it.
@override final  String? optionId;
@override final  num? value;

/// Create a copy of ScheduledTask
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ScheduledTaskCopyWith<_ScheduledTask> get copyWith => __$ScheduledTaskCopyWithImpl<_ScheduledTask>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _ScheduledTask&&(identical(other.id, id) || other.id == id)&&(identical(other.name, name) || other.name == name)&&(identical(other.command, command) || other.command == command)&&(identical(other.commandLabel, commandLabel) || other.commandLabel == commandLabel)&&(identical(other.target, target) || other.target == target)&&const DeepCollectionEquality().equals(other.targetGroupIds, targetGroupIds)&&(identical(other.scheduleType, scheduleType) || other.scheduleType == scheduleType)&&(identical(other.oneTimeAt, oneTimeAt) || other.oneTimeAt == oneTimeAt)&&(identical(other.timeOfDay, timeOfDay) || other.timeOfDay == timeOfDay)&&const DeepCollectionEquality().equals(other.weekdays, weekdays)&&(identical(other.enabled, enabled) || other.enabled == enabled)&&(identical(other.lastRunAt, lastRunAt) || other.lastRunAt == lastRunAt)&&(identical(other.entryId, entryId) || other.entryId == entryId)&&(identical(other.optionId, optionId) || other.optionId == optionId)&&(identical(other.value, value) || other.value == value));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,name,command,commandLabel,target,const DeepCollectionEquality().hash(targetGroupIds),scheduleType,oneTimeAt,timeOfDay,const DeepCollectionEquality().hash(weekdays),enabled,lastRunAt,entryId,optionId,value);
}

@override
String toString() {
    return 'ScheduledTask(id: $id, name: $name, command: $command, commandLabel: $commandLabel, target: $target, targetGroupIds: $targetGroupIds, scheduleType: $scheduleType, oneTimeAt: $oneTimeAt, timeOfDay: $timeOfDay, weekdays: $weekdays, enabled: $enabled, lastRunAt: $lastRunAt, entryId: $entryId, optionId: $optionId, value: $value)';
}


}

/// @nodoc
abstract mixin class _$ScheduledTaskCopyWith<$Res> implements $ScheduledTaskCopyWith<$Res> {
  factory _$ScheduledTaskCopyWith(_ScheduledTask value, $Res Function(_ScheduledTask) _then) = __$ScheduledTaskCopyWithImpl;
@override @useResult
$Res call({
 String id, String name, String command, String commandLabel, ScheduleTarget target, List<String> targetGroupIds, ScheduleType scheduleType, DateTime? oneTimeAt, String? timeOfDay, List<int>? weekdays, bool enabled, DateTime? lastRunAt, String? entryId, String? optionId, num? value
});




}
/// @nodoc
class __$ScheduledTaskCopyWithImpl<$Res>
    implements _$ScheduledTaskCopyWith<$Res> {
  __$ScheduledTaskCopyWithImpl(this._self, this._then);

  final _ScheduledTask _self;
  final $Res Function(_ScheduledTask) _then;

/// Create a copy of ScheduledTask
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? name = null,Object? command = null,Object? commandLabel = null,Object? target = null,Object? targetGroupIds = null,Object? scheduleType = null,Object? oneTimeAt = freezed,Object? timeOfDay = freezed,Object? weekdays = freezed,Object? enabled = null,Object? lastRunAt = freezed,Object? entryId = freezed,Object? optionId = freezed,Object? value = freezed,}) {
  return _then(_ScheduledTask(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,command: null == command ? _self.command : command // ignore: cast_nullable_to_non_nullable
as String,commandLabel: null == commandLabel ? _self.commandLabel : commandLabel // ignore: cast_nullable_to_non_nullable
as String,target: null == target ? _self.target : target // ignore: cast_nullable_to_non_nullable
as ScheduleTarget,targetGroupIds: null == targetGroupIds ? _self.targetGroupIds : targetGroupIds // ignore: cast_nullable_to_non_nullable
as List<String>,scheduleType: null == scheduleType ? _self.scheduleType : scheduleType // ignore: cast_nullable_to_non_nullable
as ScheduleType,oneTimeAt: freezed == oneTimeAt ? _self.oneTimeAt : oneTimeAt // ignore: cast_nullable_to_non_nullable
as DateTime?,timeOfDay: freezed == timeOfDay ? _self.timeOfDay : timeOfDay // ignore: cast_nullable_to_non_nullable
as String?,weekdays: freezed == weekdays ? _self.weekdays : weekdays // ignore: cast_nullable_to_non_nullable
as List<int>?,enabled: null == enabled ? _self.enabled : enabled // ignore: cast_nullable_to_non_nullable
as bool,lastRunAt: freezed == lastRunAt ? _self.lastRunAt : lastRunAt // ignore: cast_nullable_to_non_nullable
as DateTime?,entryId: freezed == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String?,optionId: freezed == optionId ? _self.optionId : optionId // ignore: cast_nullable_to_non_nullable
as String?,value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as num?,
  ));
}


}

// dart format on
