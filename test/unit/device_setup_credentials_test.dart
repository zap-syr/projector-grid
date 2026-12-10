import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/device_setup_credentials.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

/// The same key the build encoder uses, repeated here so a change of the
/// shipped key fails the first test.
const List<int> _key = [
  0xC0, 0xBD, 0x5E, 0xC9, 0x7E, 0xB0, 0xBF, 0x55, //
  0xB7, 0x72, 0x56, 0x0E, 0x9A, 0xB4, 0xF1, 0x36,
];

String _encode(String plain) => [
  for (var i = 0; i < plain.length; i++)
    (plain.codeUnitAt(i) ^ _key[i % _key.length])
        .toRadixString(16)
        .padLeft(2, '0'),
].join();

void main() {
  group('decodeDeviceSetupAccount', () {
    test('decodes a value encoded with the build key', () {
      // Longer than the 16-byte key, so the key repeats.
      const id = 'TEST_SETUP_ID_LONGER_THAN_KEY';
      const password = 'test-setup-key';
      final account = decodeDeviceSetupAccount(_encode(id), _encode(password));
      expect(account, isNotNull);
      expect(account!.id, id);
      expect(account.password, password);
    });

    test('accepts upper-case hex too', () {
      final account = decodeDeviceSetupAccount(
        _encode('TEST_SETUP_ID').toUpperCase(),
        _encode('test-setup-key').toUpperCase(),
      );
      expect(account?.id, 'TEST_SETUP_ID');
      expect(account?.password, 'test-setup-key');
    });

    test('is null when either value is empty', () {
      final encoded = _encode('test-setup-key');
      expect(decodeDeviceSetupAccount('', encoded), isNull);
      expect(decodeDeviceSetupAccount(encoded, ''), isNull);
      expect(decodeDeviceSetupAccount('', ''), isNull);
    });

    test('is null for odd length, non-hex or non-ASCII input', () {
      final good = _encode('test-setup-key');
      // Odd length.
      expect(decodeDeviceSetupAccount('${good}0', good), isNull);
      expect(decodeDeviceSetupAccount(good, good.substring(1)), isNull);
      // A non-hex digit, and a sign that int.tryParse alone would accept.
      expect(decodeDeviceSetupAccount('zz$good', good), isNull);
      expect(decodeDeviceSetupAccount(good, '+f$good'), isNull);
      expect(decodeDeviceSetupAccount(good, '-1$good'), isNull);
      expect(decodeDeviceSetupAccount(good, ' 1$good'), isNull);
      // 0x00 XOR the first key byte is 0xC0, a byte of 0x80 or more.
      expect(decodeDeviceSetupAccount('00', good), isNull);
      expect(decodeDeviceSetupAccount(good, '00'), isNull);
    });
  });

  group('deviceSetupBuildNote', () {
    test('build note is null with an account and names the missing feature '
        'without one', () {
      expect(
        deviceSetupBuildNote(
          const EasyntAccount(id: 'TEST_SETUP_ID', password: 'test-setup-key'),
        ),
        isNull,
      );
      expect(
        deviceSetupBuildNote(null),
        'Network setup of new projectors: unavailable in this build',
      );
    });
  });
}
