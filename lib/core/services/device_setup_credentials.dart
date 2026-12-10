// The device setup account: the login a projector that is not set up yet
// accepts, so Projector Network Setup can write its first account.
//
// The values come in at build time as two encoded `--dart-define`s and are
// decoded once at startup. A build without them (a fork, a plain
// `flutter run`) has the account missing and network setup of new projectors
// is switched off. Pure Dart: no I/O, no platform calls.

import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

const String _kEncodedId = String.fromEnvironment('PG_DEVICE_SETUP_ID');
const String _kEncodedKey = String.fromEnvironment('PG_DEVICE_SETUP_KEY');

/// The 16-byte key every ASCII byte of a device setup value is XOR-ed with
/// (repeating) before it is written as hex into a build define.
///
/// This is light obfuscation, only so the plain strings are not in the source
/// or in the built app. It is not protection.
const List<int> _kDeviceSetupXorKey = [
  0xC0, 0xBD, 0x5E, 0xC9, 0x7E, 0xB0, 0xBF, 0x55, //
  0xB7, 0x72, 0x56, 0x0E, 0x9A, 0xB4, 0xF1, 0x36,
];

/// Decodes the pair of encoded build values into an account.
///
/// Each value is lower-case (or upper-case) hex of the ASCII bytes XOR-ed with
/// the build key. Returns null when either is empty, is not valid hex (odd
/// length or a non-hex digit), decodes to a byte of 0x80 or more, or decodes
/// to an empty string: a malformed build input must never crash the app, it
/// only leaves the feature missing.
EasyntAccount? decodeDeviceSetupAccount(String encodedId, String encodedKey) {
  final id = _decodeValue(encodedId);
  final password = _decodeValue(encodedKey);
  if (id == null || password == null) return null;
  return EasyntAccount(id: id, password: password);
}

String? _decodeValue(String encoded) {
  if (encoded.isEmpty || encoded.length.isOdd) return null;
  final bytes = <int>[];
  for (var i = 0; i < encoded.length; i += 2) {
    final byte = int.tryParse(encoded.substring(i, i + 2), radix: 16);
    // tryParse accepts a sign ("+f", "-1"), so the digits are checked too.
    if (byte == null ||
        !_isHexDigit(encoded, i) ||
        !_isHexDigit(encoded, i + 1)) {
      return null;
    }
    final plain =
        byte ^ _kDeviceSetupXorKey[(i ~/ 2) % _kDeviceSetupXorKey.length];
    if (plain >= 0x80) return null;
    bytes.add(plain);
  }
  return String.fromCharCodes(bytes);
}

bool _isHexDigit(String s, int index) {
  final c = s.codeUnitAt(index);
  return (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x46) ||
      (c >= 0x61 && c <= 0x66);
}

/// The account this build carries, or null when the defines are missing or
/// malformed. Evaluated once.
final EasyntAccount? deviceSetupAccount = decodeDeviceSetupAccount(
  _kEncodedId,
  _kEncodedKey,
);

/// True when this build can set up projectors that are not set up yet.
bool get deviceSetupAvailable => deviceSetupAccount != null;

/// The one line the startup log and About show when [account] is missing, or
/// null when it is there.
String? deviceSetupBuildNote(EasyntAccount? account) => account == null
    ? 'Network setup of new projectors: unavailable in this build'
    : null;
