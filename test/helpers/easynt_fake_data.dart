import 'dart:convert';
import 'dart:typed_data';

/// ASCII, NUL-padded to 16 bytes.
List<int> _f16(String s) {
  final out = List<int>.filled(16, 0);
  final bytes = ascii.encode(s);
  out.setRange(0, bytes.length, bytes);
  return out;
}

/// The reply a fake not-set-up unit sends: gateway and both DNS fields are
/// NUL bytes, not ASCII. Only invented data (MAC, name, serial, nonce).
Uint8List easyntFakeReply({
  String header = 'Z03IPACK',
  String protocol = '0001',
  String mac = 'B8208E0000F2',
  String flag = '2',
  String nonce = '12345678',
  String ip = 'C0A800FA',
}) => Uint8List.fromList([
  ...ascii.encode(header),
  ...ascii.encode(protocol),
  ...ascii.encode(mac),
  ...ascii.encode('0'),
  ..._f16('PT-RQ25KE'),
  ..._f16('FAKE01'),
  ..._f16('FAKESN0001'),
  ...ascii.encode('00'),
  ...ascii.encode('0'),
  ...ascii.encode(ip),
  ...ascii.encode('FFFFFF00'),
  ...List<int>.filled(24, 0),
  ...ascii.encode(nonce),
  ...ascii.encode(flag),
  0x0D,
]);
