import 'package:projector_grid/features/workspace/domain/easynt_device.dart';

import 'easynt_fake_data.dart';

/// A discovered unit built field by field, with invented data only. Defaults
/// describe a not-set-up unit on 192.168.0.0/24.
///
/// [gateway], [dns1] and [dns2] (dotted) are read from the reply bytes, as
/// the dialog reads them, so a unit given any of them carries a real reply;
/// without them the reply is empty and those fields are unset.
EasyntDevice easyntFakeDevice({
  String mac = 'B8208E0000F2',
  String model = 'PT-FAKE1',
  String name = 'FAKE01',
  String serial = 'FAKESN0001',
  String? ip = '192.168.0.250',
  String? mask = '255.255.255.0',
  String protocol = '0001',
  EasyntAccountStatus status = EasyntAccountStatus.notSetUp,
  bool dhcp = false,
  String? gateway,
  String? dns1,
  String? dns2,
}) => EasyntDevice(
  mac: mac,
  model: model,
  name: name,
  serial: serial,
  ipAddress: ip,
  subnetMask: mask,
  gateway: gateway,
  dhcp: dhcp,
  protocol: protocol,
  accountStatus: status,
  rawReply: gateway == null && dns1 == null && dns2 == null
      ? const []
      : easyntFakeReply(
          mac: mac,
          protocol: protocol,
          flag: status == EasyntAccountStatus.setUp ? '0' : '2',
          dhcp: dhcp,
          gateway: gateway,
          dns1: dns1,
          dns2: dns2,
        ),
);
