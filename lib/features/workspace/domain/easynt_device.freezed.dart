// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'easynt_device.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$EasyntDevice {

 String get mac; String get model; String get name; String get serial; String? get ipAddress; String? get subnetMask; String? get gateway; bool get dhcp; String get protocol; EasyntAccountStatus get accountStatus;/// The discovery reply bytes. A SET is built from them, because the
/// reply's nonce feeds the auth hash and the credential key.
 List<int> get rawReply;
/// Create a copy of EasyntDevice
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EasyntDeviceCopyWith<EasyntDevice> get copyWith => _$EasyntDeviceCopyWithImpl<EasyntDevice>(this as EasyntDevice, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as EasyntDevice;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EasyntDevice&&(identical(other.mac, _this.mac) || other.mac == _this.mac)&&(identical(other.model, _this.model) || other.model == _this.model)&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.serial, _this.serial) || other.serial == _this.serial)&&(identical(other.ipAddress, _this.ipAddress) || other.ipAddress == _this.ipAddress)&&(identical(other.subnetMask, _this.subnetMask) || other.subnetMask == _this.subnetMask)&&(identical(other.gateway, _this.gateway) || other.gateway == _this.gateway)&&(identical(other.dhcp, _this.dhcp) || other.dhcp == _this.dhcp)&&(identical(other.protocol, _this.protocol) || other.protocol == _this.protocol)&&(identical(other.accountStatus, _this.accountStatus) || other.accountStatus == _this.accountStatus)&&const DeepCollectionEquality().equals(other.rawReply, _this.rawReply));
}


@override
int get hashCode {
  final _this = this as EasyntDevice;
  return Object.hash(runtimeType,_this.mac,_this.model,_this.name,_this.serial,_this.ipAddress,_this.subnetMask,_this.gateway,_this.dhcp,_this.protocol,_this.accountStatus,const DeepCollectionEquality().hash(_this.rawReply));
}

@override
String toString() {
  final _this = this as EasyntDevice;
  return 'EasyntDevice(mac: ${_this.mac}, model: ${_this.model}, name: ${_this.name}, serial: ${_this.serial}, ipAddress: ${_this.ipAddress}, subnetMask: ${_this.subnetMask}, gateway: ${_this.gateway}, dhcp: ${_this.dhcp}, protocol: ${_this.protocol}, accountStatus: ${_this.accountStatus}, rawReply: ${_this.rawReply})';
}


}

/// @nodoc
abstract mixin class $EasyntDeviceCopyWith<$Res>  {
  factory $EasyntDeviceCopyWith(EasyntDevice value, $Res Function(EasyntDevice) _then) = _$EasyntDeviceCopyWithImpl;
@useResult
$Res call({
 String mac, String model, String name, String serial, String? ipAddress, String? subnetMask, String? gateway, bool dhcp, String protocol, EasyntAccountStatus accountStatus, List<int> rawReply
});




}
/// @nodoc
class _$EasyntDeviceCopyWithImpl<$Res>
    implements $EasyntDeviceCopyWith<$Res> {
  _$EasyntDeviceCopyWithImpl(this._self, this._then);

  final EasyntDevice _self;
  final $Res Function(EasyntDevice) _then;

/// Create a copy of EasyntDevice
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? mac = null,Object? model = null,Object? name = null,Object? serial = null,Object? ipAddress = freezed,Object? subnetMask = freezed,Object? gateway = freezed,Object? dhcp = null,Object? protocol = null,Object? accountStatus = null,Object? rawReply = null,}) {
  return _then(EasyntDevice(
mac: null == mac ? _self.mac : mac // ignore: cast_nullable_to_non_nullable
as String,model: null == model ? _self.model : model // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,serial: null == serial ? _self.serial : serial // ignore: cast_nullable_to_non_nullable
as String,ipAddress: freezed == ipAddress ? _self.ipAddress : ipAddress // ignore: cast_nullable_to_non_nullable
as String?,subnetMask: freezed == subnetMask ? _self.subnetMask : subnetMask // ignore: cast_nullable_to_non_nullable
as String?,gateway: freezed == gateway ? _self.gateway : gateway // ignore: cast_nullable_to_non_nullable
as String?,dhcp: null == dhcp ? _self.dhcp : dhcp // ignore: cast_nullable_to_non_nullable
as bool,protocol: null == protocol ? _self.protocol : protocol // ignore: cast_nullable_to_non_nullable
as String,accountStatus: null == accountStatus ? _self.accountStatus : accountStatus // ignore: cast_nullable_to_non_nullable
as EasyntAccountStatus,rawReply: null == rawReply ? _self.rawReply : rawReply // ignore: cast_nullable_to_non_nullable
as List<int>,
  ));
}

}


/// Adds pattern-matching-related methods to [EasyntDevice].
extension EasyntDevicePatterns on EasyntDevice {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EasyntDevice value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EasyntDevice() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EasyntDevice value)  $default,){
final _that = this;
switch (_that) {
case _EasyntDevice():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EasyntDevice value)?  $default,){
final _that = this;
switch (_that) {
case _EasyntDevice() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String mac,  String model,  String name,  String serial,  String? ipAddress,  String? subnetMask,  String? gateway,  bool dhcp,  String protocol,  EasyntAccountStatus accountStatus,  List<int> rawReply)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EasyntDevice() when $default != null:
return $default(_that.mac,_that.model,_that.name,_that.serial,_that.ipAddress,_that.subnetMask,_that.gateway,_that.dhcp,_that.protocol,_that.accountStatus,_that.rawReply);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String mac,  String model,  String name,  String serial,  String? ipAddress,  String? subnetMask,  String? gateway,  bool dhcp,  String protocol,  EasyntAccountStatus accountStatus,  List<int> rawReply)  $default,) {final _that = this;
switch (_that) {
case _EasyntDevice():
return $default(_that.mac,_that.model,_that.name,_that.serial,_that.ipAddress,_that.subnetMask,_that.gateway,_that.dhcp,_that.protocol,_that.accountStatus,_that.rawReply);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String mac,  String model,  String name,  String serial,  String? ipAddress,  String? subnetMask,  String? gateway,  bool dhcp,  String protocol,  EasyntAccountStatus accountStatus,  List<int> rawReply)?  $default,) {final _that = this;
switch (_that) {
case _EasyntDevice() when $default != null:
return $default(_that.mac,_that.model,_that.name,_that.serial,_that.ipAddress,_that.subnetMask,_that.gateway,_that.dhcp,_that.protocol,_that.accountStatus,_that.rawReply);case _:
  return null;

}
}

}

/// @nodoc


class _EasyntDevice extends EasyntDevice {
  const _EasyntDevice({required this.mac, required this.model, required this.name, required this.serial, this.ipAddress, this.subnetMask, this.gateway, required this.dhcp, required this.protocol, required this.accountStatus, required  List<int> rawReply}): _rawReply = rawReply,super._();
  

@override final  String mac;
@override final  String model;
@override final  String name;
@override final  String serial;
@override final  String? ipAddress;
@override final  String? subnetMask;
@override final  String? gateway;
@override final  bool dhcp;
@override final  String protocol;
@override final  EasyntAccountStatus accountStatus;
/// The discovery reply bytes. A SET is built from them, because the
/// reply's nonce feeds the auth hash and the credential key.
 final  List<int> _rawReply;
/// The discovery reply bytes. A SET is built from them, because the
/// reply's nonce feeds the auth hash and the credential key.
@override List<int> get rawReply {
  if (_rawReply is EqualUnmodifiableListView) return _rawReply;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rawReply);
}


/// Create a copy of EasyntDevice
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EasyntDeviceCopyWith<_EasyntDevice> get copyWith => __$EasyntDeviceCopyWithImpl<_EasyntDevice>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EasyntDevice&&(identical(other.mac, mac) || other.mac == mac)&&(identical(other.model, model) || other.model == model)&&(identical(other.name, name) || other.name == name)&&(identical(other.serial, serial) || other.serial == serial)&&(identical(other.ipAddress, ipAddress) || other.ipAddress == ipAddress)&&(identical(other.subnetMask, subnetMask) || other.subnetMask == subnetMask)&&(identical(other.gateway, gateway) || other.gateway == gateway)&&(identical(other.dhcp, dhcp) || other.dhcp == dhcp)&&(identical(other.protocol, protocol) || other.protocol == protocol)&&(identical(other.accountStatus, accountStatus) || other.accountStatus == accountStatus)&&const DeepCollectionEquality().equals(other.rawReply, _rawReply));
}


@override
int get hashCode {
    return Object.hash(runtimeType,mac,model,name,serial,ipAddress,subnetMask,gateway,dhcp,protocol,accountStatus,const DeepCollectionEquality().hash(_rawReply));
}

@override
String toString() {
    return 'EasyntDevice(mac: $mac, model: $model, name: $name, serial: $serial, ipAddress: $ipAddress, subnetMask: $subnetMask, gateway: $gateway, dhcp: $dhcp, protocol: $protocol, accountStatus: $accountStatus, rawReply: $rawReply)';
}


}

/// @nodoc
abstract mixin class _$EasyntDeviceCopyWith<$Res> implements $EasyntDeviceCopyWith<$Res> {
  factory _$EasyntDeviceCopyWith(_EasyntDevice value, $Res Function(_EasyntDevice) _then) = __$EasyntDeviceCopyWithImpl;
@override @useResult
$Res call({
 String mac, String model, String name, String serial, String? ipAddress, String? subnetMask, String? gateway, bool dhcp, String protocol, EasyntAccountStatus accountStatus, List<int> rawReply
});




}
/// @nodoc
class __$EasyntDeviceCopyWithImpl<$Res>
    implements _$EasyntDeviceCopyWith<$Res> {
  __$EasyntDeviceCopyWithImpl(this._self, this._then);

  final _EasyntDevice _self;
  final $Res Function(_EasyntDevice) _then;

/// Create a copy of EasyntDevice
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? mac = null,Object? model = null,Object? name = null,Object? serial = null,Object? ipAddress = freezed,Object? subnetMask = freezed,Object? gateway = freezed,Object? dhcp = null,Object? protocol = null,Object? accountStatus = null,Object? rawReply = null,}) {
  return _then(_EasyntDevice(
mac: null == mac ? _self.mac : mac // ignore: cast_nullable_to_non_nullable
as String,model: null == model ? _self.model : model // ignore: cast_nullable_to_non_nullable
as String,name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,serial: null == serial ? _self.serial : serial // ignore: cast_nullable_to_non_nullable
as String,ipAddress: freezed == ipAddress ? _self.ipAddress : ipAddress // ignore: cast_nullable_to_non_nullable
as String?,subnetMask: freezed == subnetMask ? _self.subnetMask : subnetMask // ignore: cast_nullable_to_non_nullable
as String?,gateway: freezed == gateway ? _self.gateway : gateway // ignore: cast_nullable_to_non_nullable
as String?,dhcp: null == dhcp ? _self.dhcp : dhcp // ignore: cast_nullable_to_non_nullable
as bool,protocol: null == protocol ? _self.protocol : protocol // ignore: cast_nullable_to_non_nullable
as String,accountStatus: null == accountStatus ? _self.accountStatus : accountStatus // ignore: cast_nullable_to_non_nullable
as EasyntAccountStatus,rawReply: null == rawReply ? _self._rawReply : rawReply // ignore: cast_nullable_to_non_nullable
as List<int>,
  ));
}


}

// dart format on
