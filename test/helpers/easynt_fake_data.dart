import 'dart:convert';
import 'dart:typed_data';

/// ASCII, NUL-padded to 16 bytes.
List<int> _f16(String s) {
  final out = List<int>.filled(16, 0);
  final bytes = ascii.encode(s);
  out.setRange(0, bytes.length, bytes);
  return out;
}

/// A dotted address as the 8 hex characters the reply carries; null stays
/// the 8 NUL bytes of a field the unit has not set.
List<int> _addr(String? dotted) => dotted == null
    ? List<int>.filled(8, 0)
    : ascii.encode(
        dotted
            .split('.')
            .map((p) => int.parse(p).toRadixString(16).padLeft(2, '0'))
            .join()
            .toUpperCase(),
      );

/// The reply a fake not-set-up unit sends: gateway and both DNS fields are
/// NUL bytes unless given (dotted), not ASCII. Only invented data (MAC,
/// name, serial, nonce).
Uint8List easyntFakeReply({
  String header = 'Z03IPACK',
  String protocol = '0001',
  String mac = 'B8208E0000F2',
  String flag = '2',
  String nonce = '12345678',
  String ip = 'C0A800FA',
  bool dhcp = false,
  String? gateway,
  String? dns1,
  String? dns2,
}) => Uint8List.fromList([
  ...ascii.encode(header),
  ...ascii.encode(protocol),
  ...ascii.encode(mac),
  ...ascii.encode('0'),
  ..._f16('PT-RQ25KE'),
  ..._f16('FAKE01'),
  ..._f16('FAKESN0001'),
  ...ascii.encode('00'),
  ...ascii.encode(dhcp ? '1' : '0'),
  ...ascii.encode(ip),
  ...ascii.encode('FFFFFF00'),
  ..._addr(gateway),
  ..._addr(dns1),
  ..._addr(dns2),
  ...ascii.encode(nonce),
  ...ascii.encode(flag),
  0x0D,
]);
