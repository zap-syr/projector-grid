import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/net/osc_packet.dart';

// Byte fixtures written by hand from the OSC 1.0 spec, not through the app's
// encoder.

List<int> str(String s) {
  final b = utf8.encode(s);
  return [...b, ...List.filled(4 - b.length % 4, 0)];
}

List<int> i32(int v) => (ByteData(4)..setInt32(0, v)).buffer.asUint8List();

List<int> f32(double v) => (ByteData(4)..setFloat32(0, v)).buffer.asUint8List();

List<int> i64(int v) => (ByteData(8)..setInt64(0, v)).buffer.asUint8List();

List<int> f64(double v) => (ByteData(8)..setFloat64(0, v)).buffer.asUint8List();

List<int> msg(String address, [String? tags, List<int> args = const []]) => [
  ...str(address),
  if (tags != null) ...str(tags),
  ...args,
];

List<int> bundle(List<List<int>> elements, {int size = -1}) => [
  ...str('#bundle'),
  ...i64(1), // time tag: ignored
  for (final e in elements) ...[...i32(size < 0 ? e.length : size), ...e],
];

List<OscIncomingMessage> messages(List<int> bytes) {
  final r = decodeOscPacket(bytes);
  expect(r, isA<OscPacketMessages>(), reason: r.toString());
  return (r as OscPacketMessages).messages;
}

List<String> addresses(List<int> bytes) => [
  for (final m in messages(bytes)) m.address,
];

/// The arguments of the one message in [bytes], which keeps its address.
List<Object?> arguments(List<int> bytes) {
  final m = messages(bytes).single;
  expect(m.address, '/a');
  return m.arguments;
}

String error(List<int> bytes) {
  final r = decodeOscPacket(bytes);
  expect(r, isA<OscPacketError>());
  return (r as OscPacketError).reason;
}

void main() {
  group('plain messages', () {
    test('i, f and s arguments', () {
      expect(
        addresses(
          msg('/pgrid/all/power/on', ',ifs', [
            ...i32(7),
            ...f32(1.5),
            ...str('hello'),
          ]),
        ),
        ['/pgrid/all/power/on'],
      );
    });

    test('every other type tag and an unknown one', () {
      for (final tags in [
        ',T',
        ',F',
        ',N',
        ',I',
        ',d',
        ',h',
        ',t',
        ',c',
        ',r',
        ',m',
        ',b',
        ',Z',
      ]) {
        // Argument bytes are not needed to find the address.
        expect(addresses(msg('/a/b', tags, i64(0))), ['/a/b'], reason: tags);
      }
    });

    test('no type-tag string at all', () {
      expect(addresses(str('/pgrid/status')), ['/pgrid/status']);
    });
  });

  group('arguments', () {
    test('i, f, d, h, s and S', () {
      expect(
        arguments(
          msg('/a', ',ifdhsS', [
            ...i32(-7),
            ...f32(1.5),
            ...f64(2.25),
            ...i64(1 << 40),
            ...str('cine'),
            ...str('on'),
          ]),
        ),
        [-7, 1.5, 2.25, 1 << 40, 'cine', 'on'],
      );
    });

    test('T, F, N and I carry no data', () {
      expect(arguments(msg('/a', ',TFNIi', i32(3))), [
        true,
        false,
        null,
        OscNoValue.impulse,
        3,
      ]);
    });

    test('b, r, m, c and t are stepped over and keep their places', () {
      expect(
        arguments(
          msg('/a', ',brmcti', [
            ...i32(5),
            ...[1, 2, 3, 4, 5, 0, 0, 0], // the blob, padded to 4
            ...i32(0xFF0000),
            ...i32(0x90402000),
            ...i32(0x41),
            ...i64(1),
            ...i32(9),
          ]),
        ),
        [...List.filled(5, OscNoValue.skipped), 9],
      );
    });

    test('a float reads as the decimal the sender wrote', () {
      final sent = [1.2, 0.1, 40.0, -16.0, 1.62, 2399.0, 40.00001];
      expect(
        arguments(
          msg('/a', ',${'f' * sent.length}', [for (final v in sent) ...f32(v)]),
        ),
        sent,
      );
    });

    test('a float that is no number stays one', () {
      final read = arguments(
        msg('/a', ',ff', [...f32(double.infinity), ...f32(double.nan)]),
      );
      expect(read.first, double.infinity);
      expect((read.last as double).isNaN, isTrue);
    });

    test('no type-tag string, or one without its comma: none', () {
      expect(arguments(str('/a')), isEmpty);
      expect(arguments([...str('/a'), ...str('i'), ...i32(1)]), isEmpty);
      // Data where the tags should be.
      expect(arguments([...str('/a'), ...i32(1)]), isEmpty);
    });

    test('an unknown tag ends the list, the ones before it stand', () {
      expect(arguments(msg('/a', ',iZi', [...i32(1), ...i32(2)])), [1]);
      expect(arguments(msg('/a', ',[i]', i32(2))), isEmpty);
    });

    test('cut-off data ends the list, the ones before it stand', () {
      expect(arguments(msg('/a', ',ii', [...i32(1), 0, 0])), [1]);
      expect(arguments(msg('/a', ',if', i32(1))), [1]);
      expect(arguments(msg('/a', ',d', i32(1))), isEmpty);
      expect(arguments(msg('/a', ',h', i32(1))), isEmpty);
      // A string with no terminator.
      expect(arguments(msg('/a', ',is', [...i32(1), 0x6F, 0x6E])), [1]);
      // A blob longer than what is left, or of a negative size.
      expect(arguments(msg('/a', ',bi', [...i32(64), ...i32(1)])), isEmpty);
      expect(arguments(msg('/a', ',bi', [...i32(-4), ...i32(1)])), isEmpty);
      // The tag string itself cut off.
      expect(arguments([...str('/a'), 0x2C, 0x69]), isEmpty);
    });

    test('each message of a bundle keeps its own arguments', () {
      final read = messages(
        bundle([
          msg('/a', ',i', i32(1)),
          // Its data is missing: nothing is taken from the next element.
          msg('/b', ',i'),
          bundle([msg('/c', ',s', str('x'))]),
        ]),
      );
      expect([for (final m in read) m.address], ['/a', '/b', '/c']);
      expect(
        [for (final m in read) m.arguments],
        [
          [1],
          isEmpty,
          ['x'],
        ],
      );
    });

    test('junk after the address never throws and keeps the address', () {
      final random = Random(7);
      for (var i = 0; i < 2000; i++) {
        final junk = [
          for (var n = random.nextInt(40); n > 0; n--) random.nextInt(256),
        ];
        final tagged = random.nextBool() ? [0x2C, ...junk] : junk;
        expect(addresses([...str('/a'), ...tagged]), ['/a']);
      }
      for (var i = 0; i < 2000; i++) {
        final junk = [
          for (var n = random.nextInt(60); n > 0; n--) random.nextInt(256),
        ];
        expect(() => decodeOscPacket(junk), returnsNormally);
        expect(
          () => decodeOscPacket([...str('#bundle'), ...i64(1), ...junk]),
          returnsNormally,
        );
      }
    });
  });

  group('bundles', () {
    test('one message', () {
      expect(addresses(bundle([msg('/a', ',')])), ['/a']);
    });

    test('three messages keep their order', () {
      expect(
        addresses(bundle([msg('/c', ','), msg('/a', ',i', i32(1)), msg('/b')])),
        ['/c', '/a', '/b'],
      );
    });

    test('a bundle inside a bundle inside a bundle', () {
      final inner = bundle([msg('/deep', ',')]);
      final middle = bundle([msg('/m1', ','), inner]);
      expect(addresses(bundle([msg('/top', ','), middle, msg('/end')])), [
        '/top',
        '/m1',
        '/deep',
        '/end',
      ]);
    });

    test('a bundle with no elements has no addresses', () {
      expect(addresses(bundle([])), isEmpty);
    });

    test('works on a view into a larger buffer', () {
      final bytes = bundle([msg('/a', ',')]);
      final big = Uint8List(bytes.length + 8)
        ..setRange(4, 4 + bytes.length, bytes);
      expect(addresses(Uint8List.sublistView(big, 4, 4 + bytes.length)), [
        '/a',
      ]);
    });
  });

  group('errors', () {
    test('empty packet', () {
      expect(error([]), contains('empty'));
    });

    test('garbage first byte', () {
      expect(error([0x41, 0x42, 0, 0]), contains('neither'));
    });

    test('unterminated address', () {
      expect(error([...utf8.encode('/pgrid/all')]), contains('not terminated'));
    });

    test('a #bundle header without its time tag', () {
      expect(error(str('#bundle')), contains('time tag'));
      expect(error([...str('#bundle'), 0, 0, 0]), contains('time tag'));
    });

    test('a truncated element', () {
      expect(error([...bundle([]), 0, 0]), contains('cut off'));
    });

    test('an element size larger than what is left', () {
      final e = msg('/a', ',');
      expect(error(bundle([e], size: e.length + 4)), contains('only'));
    });

    test('a negative size', () {
      expect(
        error(bundle([msg('/a', ',')], size: -4 & 0xFFFFFFFF)),
        contains('size'),
      );
      expect(
        error([...bundle([]), ...i32(-8), ...msg('/a', ',')]),
        contains('size -8'),
      );
    });

    test('a zero size', () {
      expect(error([...bundle([]), ...i32(0)]), contains('size 0'));
    });

    test('a size that is not a multiple of 4 is still read', () {
      // Out of spec, but the size says where the next element starts, and
      // only the address is needed.
      final unpadded = [...utf8.encode('/abc'), 0];
      final next = msg('/b', ',');
      expect(
        addresses([
          ...bundle([]),
          ...i32(unpadded.length),
          ...unpadded,
          ...i32(next.length),
          ...next,
        ]),
        ['/abc', '/b'],
      );
    });

    test('an element that is neither a message nor a bundle', () {
      expect(error(bundle([str('xyz')])), contains('neither'));
    });

    test('an unterminated address inside an element', () {
      expect(error(bundle([utf8.encode('/abc')])), contains('not terminated'));
    });

    test('nesting deeper than the guard', () {
      var packet = msg('/a', ',');
      for (var i = 0; i < oscMaxBundleDepth; i++) {
        packet = bundle([packet]);
      }
      // oscMaxBundleDepth levels of bundles are fine ...
      expect(addresses(packet), ['/a']);
      // ... one more is not.
      expect(error(bundle([packet])), contains('nested'));
    });
  });
}
