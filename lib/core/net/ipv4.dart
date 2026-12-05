/// The app's one dotted IPv4 parser. A leaf: no app imports, so the packet
/// code, the Add / Edit Projector address checks and the network-setup rules
/// can all use it without depending on each other.
library;

final _octet = RegExp(r'^(0|[1-9][0-9]{0,2})$');

/// A dotted IPv4 address as a number, or null when [text] is anything else:
/// exactly four groups of digits, each 0 to 255, no sign, no spaces and no
/// leading zero (`010` reads as octal in some tools, so it is not guessed).
int? parseIpv4(String text) {
  final parts = text.split('.');
  if (parts.length != 4) return null;
  var value = 0;
  for (final p in parts) {
    if (!_octet.hasMatch(p)) return null;
    final octet = int.parse(p);
    if (octet > 255) return null;
    value = (value << 8) | octet;
  }
  return value;
}

/// The dotted form of [value].
String formatIpv4(int value) =>
    [for (var shift = 24; shift >= 0; shift -= 8) (value >> shift) & 0xFF]
        .join('.');
