import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';

import '../helpers/easynt_fake_data.dart';

void main() {
  group('EasyntDevice.fromBytes', () {
    test('maps every field of the not-set-up fake unit', () {
      final d = EasyntDevice.fromBytes(easyntFakeReply())!;
      expect(d.mac, 'B8208E0000F2');
      expect(d.model, 'PT-RQ25KE');
      expect(d.name, 'FAKE01');
      expect(d.serial, 'FAKESN0001');
      expect(d.ipAddress, '192.168.0.250');
      expect(d.subnetMask, '255.255.255.0');
      expect(d.gateway, isNull);
      expect(d.dhcp, isFalse);
      expect(d.protocol, '0001');
      expect(d.accountStatus, EasyntAccountStatus.notSetUp);
      expect(d.canSet, isTrue);
    });

    test('dhcp flag 1 is dhcp', () {
      final bytes = easyntFakeReply();
      bytes[75] = 0x31;
      expect(EasyntDevice.fromBytes(bytes)!.dhcp, isTrue);
    });

    test('account flags map to a status', () {
      EasyntAccountStatus status(String flag) =>
          EasyntDevice.fromBytes(easyntFakeReply(flag: flag))!.accountStatus;
      expect(status('2'), EasyntAccountStatus.notSetUp);
      expect(status('3'), EasyntAccountStatus.notSetUp);
      expect(status('0'), EasyntAccountStatus.setUp);
    });

    test('an unsupported protocol or an FMP box cannot be set', () {
      final other = EasyntDevice.fromBytes(easyntFakeReply(protocol: '0002'))!;
      expect(other.accountStatus, EasyntAccountStatus.unsupported);
      expect(other.canSet, isFalse);
      final fmp = EasyntDevice.fromBytes(easyntFakeReply(header: 'Z13IPACK'))!;
      expect(fmp.accountStatus, EasyntAccountStatus.unsupported);
      expect(fmp.canSet, isFalse);
    });

    test('anything that is not a discovery reply is null', () {
      expect(
        EasyntDevice.fromBytes(Uint8List.fromList(ascii.encode('junk'))),
        isNull,
      );
      expect(
        EasyntDevice.fromBytes(easyntFakeReply(header: 'Z05IPACK')),
        isNull,
      );
    });

    test('reply getter round-trips the nonce and MAC', () {
      final d = EasyntDevice.fromBytes(
        easyntFakeReply(nonce: '87654321', mac: 'B8208E0000F3'),
      )!;
      expect(d.reply.randomNum, '87654321');
      expect(d.reply.mac, 'B8208E0000F3');
    });

    test('two devices from the same bytes are equal', () {
      final a = EasyntDevice.fromBytes(easyntFakeReply())!;
      final b = EasyntDevice.fromBytes(easyntFakeReply())!;
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });
}
