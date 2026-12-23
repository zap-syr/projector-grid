/// Reads the messages out of one OSC 1.0 datagram. A leaf: no Flutter, no
/// sockets, so the service and its tests share it.
///
/// A packet is a message or a bundle. A bundle is `#bundle\0`, an 8-byte time
/// tag, then elements, each an int32 big-endian size followed by that many
/// bytes holding a message or a nested bundle. A message is its address, a
/// type-tag string starting with a comma, and one payload per tag; strings are
/// null-terminated and padded to 4 bytes.
///
/// The address decides what runs, so nothing wrong after it loses a message:
/// an unknown type tag, a missing type-tag string or cut-off argument data
/// only end the argument list early. The time tag is ignored: the app executes
/// on receipt, scheduling by time tag is not supported. Every contained
/// message therefore runs at once, in packet order.
library;

import 'dart:convert';
import 'dart:typed_data';

/// The deepest bundle nesting accepted. Real senders nest one or two levels;
/// the cap keeps a crafted packet from recursing without bound.
const int oscMaxBundleDepth = 16;

/// An argument that holds no value the app reads. It still takes its place in
/// the list, so the argument after it is never taken for the first one.
enum OscNoValue {
  /// The `I` tag.
  impulse,

  /// A blob, colour, MIDI message, character or time tag.
  skipped,
}

/// One message: its address and the arguments that could be read, in order.
///
/// An argument is an `int` (`i`, `h`), a `double` (`f`, `d`), a `String`
/// (`s`, `S`), a `bool` (`T`, `F`), null (`N`) or an [OscNoValue].
class OscIncomingMessage {
  final String address;
  final List<Object?> arguments;
  const OscIncomingMessage(this.address, this.arguments);
}

/// The outcome of [decodeOscPacket]: [OscPacketMessages] or [OscPacketError].
sealed class OscPacketResult {
  const OscPacketResult();
}

/// A readable packet: every message in it, in packet order (empty for a bundle
/// with no elements).
class OscPacketMessages extends OscPacketResult {
  final List<OscIncomingMessage> messages;
  const OscPacketMessages(this.messages);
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
  final out = <OscIncomingMessage>[];
  try {
    _packet(data, 0, data.length, 0, out);
  } on _Bad catch (e) {
    return OscPacketError(e.reason);
  }
  return OscPacketMessages(out);
}

bool _isBundle(Uint8List d, int start, int end) {
  if (end - start < _bundleTag.length) return false;
  for (var i = 0; i < _bundleTag.length; i++) {
    if (d[start + i] != _bundleTag[i]) return false;
  }
  return true;
}

void _packet(
  Uint8List d,
  int start,
  int end,
  int depth,
  List<OscIncomingMessage> out,
) {
  if (end <= start) throw _Bad('the packet is empty');
  if (d[start] == 0x2F) {
    out.add(_message(d, start, end));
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
    // where the next element starts: accepted.
    if (size > end - i) {
      throw _Bad(
        'a bundle element is $size bytes but only ${end - i} are left',
      );
    }
    _packet(d, i, i + size, depth + 1, out);
    i += size;
  }
}

/// The string at [at] and where the next field starts, or null when it has no
/// terminator before [end]. Padding is counted from [at], which is itself on a
/// 4-byte boundary of its message.
(String, int)? _string(Uint8List d, int at, int end) {
  var i = at;
  while (i < end && d[i] != 0) {
    i++;
  }
  if (i >= end) return null;
  return (
    utf8.decode(d.sublist(at, i), allowMalformed: true),
    at + ((i - at + 4) & ~3),
  );
}

OscIncomingMessage _message(Uint8List d, int start, int end) {
  final address = _string(d, start, end);
  if (address == null) throw _Bad('the address is not terminated');
  return OscIncomingMessage(address.$1, _arguments(d, address.$2, end));
}

/// The arguments whose type-tag string starts at [at], up to the first one
/// that cannot be read.
List<Object?> _arguments(Uint8List d, int at, int end) {
  final out = <Object?>[];
  if (at >= end || d[at] != 0x2C) return out; // no ",": no type tags
  final tags = _string(d, at, end);
  if (tags == null) return out;
  final view = ByteData.sublistView(d);
  var i = tags.$2;
  bool has(int count) => i + count <= end;
  for (var t = 1; t < tags.$1.length; t++) {
    switch (tags.$1[t]) {
      case 'i':
        if (!has(4)) return out;
        out.add(view.getInt32(i));
        i += 4;
      case 'f':
        if (!has(4)) return out;
        out.add(_shortestFloat32(view.getFloat32(i)));
        i += 4;
      case 'h':
        if (!has(8)) return out;
        out.add(view.getInt64(i));
        i += 8;
      case 'd':
        if (!has(8)) return out;
        out.add(view.getFloat64(i));
        i += 8;
      case 's' || 'S':
        final s = _string(d, i, end);
        if (s == null) return out;
        out.add(s.$1);
        i = s.$2;
      case 'T':
        out.add(true);
      case 'F':
        out.add(false);
      case 'N':
        out.add(null);
      case 'I':
        out.add(OscNoValue.impulse);
      case 'c' || 'r' || 'm':
        if (!has(4)) return out;
        out.add(OscNoValue.skipped);
        i += 4;
      case 't':
        if (!has(8)) return out;
        out.add(OscNoValue.skipped);
        i += 8;
      case 'b':
        if (!has(4)) return out;
        final size = view.getInt32(i);
        if (size < 0 || !has(4 + size)) return out;
        out.add(OscNoValue.skipped);
        i += 4 + ((size + 3) & ~3);
      default:
        return out; // its payload length is unknown
    }
  }
  return out;
}

/// The shortest decimal that a 32-bit float holds as [value]: what the sender
/// wrote, `1.2` rather than the 1.2000000476837158 it arrives as.
double _shortestFloat32(double value) {
  if (!value.isFinite) return value;
  final single = Float32List(1);
  // Nine digits tell any two 32-bit floats apart.
  for (var digits = 1; digits <= 9; digits++) {
    final candidate = double.parse(value.toStringAsPrecision(digits));
    single[0] = candidate;
    if (single[0] == value) return candidate;
  }
  return value;
}
