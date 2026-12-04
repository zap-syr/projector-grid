import 'package:projector_grid/features/workspace/domain/easynt_device.dart';

/// A discovered unit built field by field, with invented data only. Defaults
/// describe a not-set-up unit on 192.168.0.0/24.
EasyntDevice easyntFakeDevice({
  String mac = 'B8208E0000F2',
  String model = 'PT-FAKE1',
  String name = 'FAKE01',
  String serial = 'FAKESN0001',
  String? ip = '192.168.0.250',
  String? mask = '255.255.255.0',
  String protocol = '0001',
  EasyntAccountStatus status = EasyntAccountStatus.notSetUp,
}) => EasyntDevice(
  mac: mac,
  model: model,
  name: name,
  serial: serial,
  ipAddress: ip,
  subnetMask: mask,
  dhcp: false,
  protocol: protocol,
  accountStatus: status,
  rawReply: const [],
);
