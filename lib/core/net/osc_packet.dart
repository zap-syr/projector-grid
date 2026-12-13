/// Reads the message addresses out of one OSC 1.0 datagram. A leaf: no
/// Flutter, no sockets, so the service and its tests share it.
///
/// A packet is a message or a bundle. A bundle is `#bundle\0`, an 8-byte time
/// tag, then elements, each an int32 big-endian size followed by that many
/// bytes holding a message or a nested bundle.
///
/// The app routes by address alone, so arguments are never read (any type tag,
/// known or not, or no type-tag string at all, is fine), and the time tag is
/// ignored: the app executes on receipt, scheduling by time tag is not
/// supported. Every contained message therefore runs at once, in packet order.
library;

import 'dart:convert';
import 'dart:typed_data';

/// The deepest bundle nesting accepted. Real senders nest one or two levels;
/// the cap keeps a crafted packet from recursing without bound.
const int oscMaxBundleDepth = 16;

/// The outcome of [decodeOscPacket]: [OscPacketAddresses] or [OscPacketError].
sealed class OscPacketResult {
  const OscPacketResult();
}

/// A readable packet: the address of every message in it, in packet order
/// (empty for a bundle with no elements).
class OscPacketAddresses extends OscPacketResult {
  final List<String> addresses;
  const OscPacketAddresses(this.addresses);
}

/// A packet that could not be read; [reason] is a short plain-English phrase.
class OscPacketError extends OscPacketResult {
  final String reason;
  const OscPacketError(this.reason);
}

/// Thrown inside the decoder only; [decodeOscPacket] turns it into an
/// [OscPacketError].
class _Bad implements Exception {
  final String reason;
  _Bad(this.reason);
}

const _bundleTag = [
  0x23,
  0x62,
  0x75,
  0x6E,
  0x64,
  0x6C,
  0x65,
  0x00,
]; // #bundle\0
const _bundleHeader = 16; // tag + time tag

/// Decodes [bytes] (one datagram). Never throws.
OscPacketResult decodeOscPacket(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final out = <String>[];
  try {
    _packet(data, 0, data.length, 0, out);
  } on _Bad catch (e) {
    return OscPacketError(e.reason);
  }
  return OscPacketAddresses(out);
}

bool _isBundle(Uint8List d, int start, int end) {
  if (end - start < _bundleTag.length) return false;
  for (var i = 0; i < _bundleTag.length; i++) {
    if (d[start + i] != _bundleTag[i]) return false;
  }
  return true;
}

void _packet(Uint8List d, int start, int end, int depth, List<String> out) {
  if (end <= start) throw _Bad('the packet is empty');
  if (d[start] == 0x2F) {
    out.add(_address(d, start, end));
    return;
  }
  if (!_isBundle(d, start, end)) {
    if (d[start] == 0x23) throw _Bad('a "#bundle" header is incomplete');
    throw _Bad('it starts with neither "/" nor "#bundle"');
  }
  if (depth >= oscMaxBundleDepth) {
    throw _Bad('bundles are nested more than $oscMaxBundleDepth levels deep');
  }
  if (end - start < _bundleHeader) throw _Bad('the bundle has no time tag');
  final view = ByteData.sublistView(d);
  var i = start + _bundleHeader;
  while (i < end) {
    if (end - i < 4) throw _Bad('a bundle element is cut off');
    final size = view.getInt32(i);
    i += 4;
    if (size <= 0) throw _Bad('a bundle element has size $size');
    // A size that is not a multiple of 4 is out of spec, but it still says
    // where the next element starts, and only the address is read: accepted.
    if (size > end - i) {
      throw _Bad(
        'a bundle element is $size bytes but only ${end - i} are left',
      );
    }
    _packet(d, i, i + size, depth + 1, out);
    i += size;
  }
}

String _address(Uint8List d, int start, int end) {
  var i = start;
  while (i < end && d[i] != 0) {
    i++;
  }
  if (i == end) throw _Bad('the address is not terminated');
  return utf8.decode(d.sublist(start, i), allowMalformed: true);
}
