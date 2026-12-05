import 'dart:typed_data';

import 'package:freezed_annotation/freezed_annotation.dart';

import 'easynt_packets.dart';

part 'easynt_device.freezed.dart';

/// Whether a discovered unit has a login set and whether the app can set one.
enum EasyntAccountStatus {
  /// The unit accepts the built-in service account; a login can be set.
  notSetUp,

  /// A login is already set; changing anything needs it.
  setUp,

  /// An FMP box or a protocol other than 0001: a SET is not validated for it.
  unsupported,
}

/// A unit that answered a discovery probe. Transient: never saved.
@freezed
abstract class EasyntDevice with _$EasyntDevice {
  const EasyntDevice._();

  const factory EasyntDevice({
    required String mac,
    required String model,
    required String name,
    required String serial,
    String? ipAddress,
    String? subnetMask,
    String? gateway,
    required bool dhcp,
    required String protocol,
    required EasyntAccountStatus accountStatus,

    /// The discovery reply bytes. A SET is built from them, because the
    /// reply's nonce feeds the auth hash and the credential key.
    required List<int> rawReply,
  }) = _EasyntDevice;

  /// Null when [bytes] is not a discovery reply.
  static EasyntDevice? fromBytes(Uint8List bytes) {
    final reply = EasyntReply.parse(bytes);
    if (reply == null) return null;
    return EasyntDevice(
      mac: reply.mac,
      model: reply.model,
      name: reply.name,
      serial: reply.serial,
      ipAddress: reply.ipAddress,
      subnetMask: reply.subnetMask,
      gateway: reply.gateway,
      dhcp: reply.dhcp == '1',
      protocol: reply.protocol,
      accountStatus: reply.isFmp || reply.protocol != '0001'
          ? EasyntAccountStatus.unsupported
          : reply.isNotSetUp
          ? EasyntAccountStatus.notSetUp
          : EasyntAccountStatus.setUp,
      rawReply: Uint8List.fromList(bytes),
    );
  }

  /// The parsed reply this device was built from.
  EasyntReply get reply => EasyntReply.parse(Uint8List.fromList(rawReply))!;

  /// The unit's DNS servers from its reply, null when unset (the reply holds
  /// NUL bytes there). Read from the bytes rather than stored: only the
  /// network settings of Configure projector ask for them.
  String? get dns1 => EasyntReply.parse(Uint8List.fromList(rawReply))?.dns1;
  String? get dns2 => EasyntReply.parse(Uint8List.fromList(rawReply))?.dns2;

  bool get canSet => accountStatus != EasyntAccountStatus.unsupported;
}
