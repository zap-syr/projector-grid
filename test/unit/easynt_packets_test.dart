import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/device_setup_credentials.dart';
import 'package:projector_grid/core/services/easynt_crypto.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

import '../helpers/easynt_fake_data.dart';

/// ASCII, NUL-padded to 16 bytes.
List<int> _f16(String s) {
  final out = List<int>.filled(16, 0);
  final bytes = ascii.encode(s);
  out.setRange(0, bytes.length, bytes);
  return out;
}

final _reply = easyntFakeReply;

Uint8List _fromHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

// A captured packet for the fake unit above: the device setup account as the
// current account, new login pguser and new password pgpass01. It only
// matches with the real account, so the tests that compare against it need
// the build defines.
const _capturedMode3Hex =
    '5a303449505345543030303142383230384530303030463264376662383439313437656338613561313334333936623435363836626234653050542d525132354b450000000000000046414b4530310000000000000000000046414b45534e303030310000000000003030304330413830304641464646464646303030303030303030303030303030303030303030303030303033316928b9d53dd2995aabc394a56a4561371bd0408bb387a376f2cc005165feace50d';

const _account = EasyntAccount(id: 'pguser', password: 'pgpass01');

/// An obviously fake device setup account for every test that does not
/// compare bytes with the captured packet.
const _setup = EasyntAccount(id: 'TEST_SETUP_ID', password: 'test-setup-key');

const _idDefine = String.fromEnvironment('PG_DEVICE_SETUP_ID');
const _keyDefine = String.fromEnvironment('PG_DEVICE_SETUP_KEY');

/// The captured-packet tests need the real account, which only a build with
/// both defines has. Judged on the raw defines, so a malformed value fails
/// the test instead of skipping it.
final String? _needsDefines = _idDefine.isEmpty || _keyDefine.isEmpty
    ? 'needs PG_DEVICE_SETUP_ID and PG_DEVICE_SETUP_KEY'
    : null;

void main() {
  group('buildSearchPacket', () {
    test('is Z02IPSEARCH plus CR', () {
      expect(buildSearchPacket(), _fromHex('5a303249505345415243480d'));
    });
  });

  group('EasyntReply.parse', () {
    test('reads every field of the not-set-up fake unit', () {
      final reply = EasyntReply.parse(_reply())!;
      expect(reply.isFmp, isFalse);
      expect(reply.protocol, '0001');
      expect(reply.mac, 'B8208E0000F2');
      expect(reply.model, 'PT-RQ25KE');
      expect(reply.name, 'FAKE01');
      expect(reply.serial, 'FAKESN0001');
      expect(reply.ipHex, 'C0A800FA');
      expect(reply.ipAddress, '192.168.0.250');
      expect(reply.subnetHex, 'FFFFFF00');
      expect(reply.subnetMask, '255.255.255.0');
      expect(reply.gateway, isNull);
      expect(reply.dns1, isNull);
      expect(reply.dns2, isNull);
      expect(reply.randomNum, '12345678');
      expect(reply.randomNum.length, 8);
      expect(reply.isNotSetUp, isTrue);
    });

    test('account flag 0 is set up, 2 and 3 are not set up', () {
      expect(EasyntReply.parse(_reply(flag: '0'))!.isNotSetUp, isFalse);
      expect(EasyntReply.parse(_reply(flag: '2'))!.isNotSetUp, isTrue);
      expect(EasyntReply.parse(_reply(flag: '3'))!.isNotSetUp, isTrue);
    });

    test('the account flag does not leak into the nonce', () {
      expect(EasyntReply.parse(_reply(flag: '3'))!.randomNum, '12345678');
    });

    test('flags a Z13IPACK reply as FMP', () {
      expect(EasyntReply.parse(_reply(header: 'Z13IPACK'))!.isFmp, isTrue);
    });

    test('returns null for junk and short input', () {
      expect(EasyntReply.parse(Uint8List(0)), isNull);
      expect(
        EasyntReply.parse(Uint8List.fromList(ascii.encode('junk'))),
        isNull,
      );
      expect(EasyntReply.parse(_reply(header: 'Z05IPACK')), isNull);
      expect(EasyntReply.parse(_reply().sublist(0, 125)), isNull);
    });
  });

  group('buildSetPacket', () {
    test(
      'mode 3 with the device setup account matches the captured packet',
      () {
        final reply = EasyntReply.parse(_reply())!;
        final packet = buildSetPacket(
          reply: reply,
          setupAccount: deviceSetupAccount,
          newAccount: _account,
        );
        expect(packet.length, 183);
        expect(packet, _fromHex(_capturedMode3Hex));
      },
      skip: _needsDefines,
    );

    test('mode 1 is the mode 3 prefix, then 1 and CR', () {
      final reply = EasyntReply.parse(_reply())!;
      final packet = buildSetPacket(
        reply: reply,
        setupAccount: deviceSetupAccount,
      );
      expect(packet.length, 150);
      expect(
        packet.sublist(0, 148),
        _fromHex(_capturedMode3Hex).sublist(0, 148),
      );
      expect(packet.sublist(148), [0x31, 0x0D]);
    }, skip: _needsDefines);

    test('a not-set-up unit authenticates with the setup account', () {
      final reply = EasyntReply.parse(_reply())!;
      final packet = buildSetPacket(reply: reply, setupAccount: _setup);
      expect(
        ascii.decode(packet.sublist(24, 56)),
        md5Hex(ascii.encode('TEST_SETUP_ID:test-setup-key:12345678')),
      );
    });

    test('a not-set-up unit without a setup account throws ArgumentError', () {
      final reply = EasyntReply.parse(_reply())!;
      expect(reply.isNotSetUp, isTrue);
      expect(() => buildSetPacket(reply: reply), throwsArgumentError);
      expect(
        () => buildSetPacket(reply: reply, newAccount: _account),
        throwsArgumentError,
      );
    });

    test('the setup account is not used for a unit that is set up', () {
      final reply = EasyntReply.parse(_reply(flag: '0'))!;
      expect(
        () => buildSetPacket(reply: reply, setupAccount: _setup),
        throwsArgumentError,
      );
      final packet = buildSetPacket(
        reply: reply,
        setupAccount: _setup,
        currentAccount: _account,
      );
      expect(
        ascii.decode(packet.sublist(24, 56)),
        md5Hex(ascii.encode('pguser:pgpass01:12345678')),
      );
    });

    test('mode 1 writes a new IP and subnet as upper-case hex', () {
      final reply = EasyntReply.parse(_reply())!;
      final packet = buildSetPacket(
        reply: reply,
        setupAccount: _setup,
        newIp: '10.0.0.50',
        newSubnet: '255.255.255.0',
      );
      expect(ascii.decode(packet.sublist(108, 116)), '0A000032');
      expect(ascii.decode(packet.sublist(116, 124)), 'FFFFFF00');
    });

    for (final bad in [
      '256.0.0.1',
      '1.2.3',
      '-1.0.0.1',
      '1.2.3.4.5',
      '010.0.0.1',
      '+1.2.3.4',
      '',
    ]) {
      test('QA-090 the builder refuses the address "$bad" in every field', () {
        final reply = EasyntReply.parse(_reply())!;
        for (final build in <Uint8List Function()>[
          () => buildSetPacket(reply: reply, setupAccount: _setup, newIp: bad),
          () => buildSetPacket(
            reply: reply,
            setupAccount: _setup,
            newSubnet: bad,
          ),
          () => buildSetPacket(
            reply: reply,
            setupAccount: _setup,
            newGateway: bad,
          ),
          () =>
              buildSetPacket(reply: reply, setupAccount: _setup, newDns1: bad),
          () =>
              buildSetPacket(reply: reply, setupAccount: _setup, newDns2: bad),
        ]) {
          expect(build, throwsArgumentError);
        }
      });

      test('QA-090 ipToHex8 refuses "$bad"', () {
        expect(() => ipToHex8(bad), throwsArgumentError);
      });
    }

    test('QA-090 a valid address is still 8 hex characters', () {
      expect(ipToHex8('0.0.0.0'), '00000000');
      expect(ipToHex8('192.168.0.8'), 'C0A80008');
      expect(ipToHex8('255.255.255.255'), 'FFFFFFFF');
    });

    test('mode 1 writes a new name NUL-padded to 16 bytes', () {
      final reply = EasyntReply.parse(_reply())!;
      final packet = buildSetPacket(
        reply: reply,
        setupAccount: _setup,
        newName: 'STAGE1',
      );
      expect(packet.sublist(73, 89), _f16('STAGE1'));
    });

    test('a new account needs the unit to report its IP', () {
      // The credential key is built from the unit's own IP; a NUL IP field
      // must fail as a plain argument error the UI can show, not a TypeError.
      final reply = EasyntReply.parse(_reply(ip: '\x00' * 8))!;
      expect(reply.ipAddress, isNull);
      expect(
        () => buildSetPacket(
          reply: reply,
          setupAccount: _setup,
          newAccount: _account,
        ),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            'the projector reports no IP address',
          ),
        ),
      );
    });

    test('a rename alone does not need the unit to report its IP', () {
      final reply = EasyntReply.parse(_reply(ip: '\x00' * 8))!;
      expect(
        buildSetPacket(
          reply: reply,
          setupAccount: _setup,
          newName: 'STAGE1',
        ).length,
        150,
      );
    });

    test('a set-up unit needs its current account', () {
      final reply = EasyntReply.parse(_reply(flag: '0'))!;
      expect(() => buildSetPacket(reply: reply), throwsArgumentError);
      final packet = buildSetPacket(
        reply: reply,
        currentAccount: _account,
        newName: 'STAGE1',
      );
      expect(
        ascii.decode(packet.sublist(24, 56)),
        md5Hex(ascii.encode('pguser:pgpass01:12345678')),
      );
    });

    test('SET for protocol 0002 and 0003 is unsupported', () {
      for (final protocol in ['0002', '0003']) {
        final reply = EasyntReply.parse(_reply(protocol: protocol))!;
        expect(reply.protocol, protocol);
        expect(
          () => buildSetPacket(reply: reply, newAccount: _account),
          throwsUnsupportedError,
        );
      }
    });

    test('SET for an FMP reply is unsupported', () {
      final reply = EasyntReply.parse(_reply(header: 'Z13IPACK'))!;
      expect(() => buildSetPacket(reply: reply), throwsUnsupportedError);
    });
  });

  group('EasyntSetResult.parse', () {
    test('code 0 is success', () {
      final r = EasyntSetResult.parse(_fromHex('5a3035495041434b300d'))!;
      expect(r.code, '0');
      expect(r.outcome, EasyntSetOutcome.success);
    });

    test('code 3 is rejected', () {
      final r = EasyntSetResult.parse(_fromHex('5a3035495041434b330d'))!;
      expect(r.code, '3');
      expect(r.outcome, EasyntSetOutcome.rejected);
    });

    test('any other code is kept as unknown', () {
      final r = EasyntSetResult.parse(_fromHex('5a3035495041434b370d'))!;
      expect(r.code, '7');
      expect(r.outcome, EasyntSetOutcome.unknown);
    });

    test('returns null for a wrong header or a short packet', () {
      expect(EasyntSetResult.parse(_fromHex('5a3033495041434b300d')), isNull);
      expect(EasyntSetResult.parse(_fromHex('5a3035495041434b')), isNull);
    });
  });
}
