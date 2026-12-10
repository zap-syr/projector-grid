import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/device_setup_credentials.dart';
import 'package:projector_grid/core/services/easynt_crypto.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

const _ip = '192.168.0.250';

const _idDefine = String.fromEnvironment('PG_DEVICE_SETUP_ID');
const _keyDefine = String.fromEnvironment('PG_DEVICE_SETUP_KEY');

/// The tests that read the real account need both build defines. Judged on the
/// raw defines, so a malformed value fails the test instead of skipping it.
final String? _needsDefines = _idDefine.isEmpty || _keyDefine.isEmpty
    ? 'needs PG_DEVICE_SETUP_ID and PG_DEVICE_SETUP_KEY'
    : null;

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _fromHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

void main() {
  group('aesEcbEncrypt', () {
    test('matches the FIPS-197 C.1 known answer', () {
      final ct = aesEcbEncrypt(
        _fromHex('000102030405060708090a0b0c0d0e0f'),
        _fromHex('00112233445566778899aabbccddeeff'),
      );
      expect(_hex(ct), '69c4e0d86a7b0430d8cdb78070b4c55a');
    });
  });

  group('ipToHex8', () {
    test('encodes each octet as two upper-case hex digits', () {
      expect(ipToHex8('192.168.0.8'), 'C0A80008');
      expect(ipToHex8('255.255.255.0'), 'FFFFFF00');
      expect(ipToHex8('10.0.0.50'), '0A000032');
    });
  });

  group('md5Hex and sha256Hex', () {
    test('return lower-case hex of empty input', () {
      expect(md5Hex(const []), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(
        sha256Hex(const []),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
    });
  });

  group('device setup account', () {
    for (final entry in {
      'id': (EasyntAccount? a) => a?.id ?? '',
      'password': (EasyntAccount? a) => a?.password ?? '',
    }.entries) {
      test('${entry.key} fits the 16-byte field and the auth buffer', () {
        // Read through the accessor: a malformed define decodes to null and
        // fails here instead of skipping.
        final value = entry.value(deviceSetupAccount);
        expect(value, isNotEmpty);
        expect(value.length, lessThanOrEqualTo(16));
        expect(value.codeUnits.every((c) => c < 0x80), isTrue);
        expect(value, isNot(contains(':')));
      }, skip: _needsDefines);
    }
  });

  group('captured packet vector, not-set-up unit', () {
    const nonce = '12345678';
    const expectedBlock =
        '6928b9d53dd2995aabc394a56a4561371bd0408bb387a376f2cc005165feace5';

    test('auth hash matches the captured packet', () {
      final account = deviceSetupAccount!;
      expect(
        md5Hex(ascii.encode('${account.id}:${account.password}:$nonce')),
        'd7fb849147ec8a5a134396b45686bb4e',
      );
    }, skip: _needsDefines);

    test('encrypted credential block matches the captured packet', () {
      final account = deviceSetupAccount!;
      final block = buildEncryptedCredentialBlock(
        newId: 'pguser',
        newPassword: 'pgpass01',
        authId: account.id,
        authPassword: account.password,
        randomNum: nonce,
        ipAddress: _ip,
      );
      expect(block.length, 32);
      expect(_hex(block), expectedBlock);
    }, skip: _needsDefines);
  });

  group('encrypted credential block', () {
    Uint8List build(String randomNum) => buildEncryptedCredentialBlock(
      newId: 'pguser',
      newPassword: 'pgpass01',
      authId: 'TEST_SETUP_ID',
      authPassword: 'test-setup-key',
      randomNum: randomNum,
      ipAddress: _ip,
    );

    test('ipToHex8 of the projector IP', () {
      expect(ipToHex8(_ip), 'C0A800FA');
    });

    test('is 32 bytes and a different nonce changes it', () {
      expect(build('12345678').length, 32);
      expect(_hex(build('12345679')), isNot(_hex(build('12345678'))));
    });
  });
}
