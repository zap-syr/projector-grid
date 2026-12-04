import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'easynt_fake_data.dart';

/// A fake projector on loopback that speaks the network-setup UDP protocol.
/// It answers a probe with one reply per configured MAC, each probe carrying
/// a new nonce (a counter), and answers a SET with a scripted result code.
/// Replies go unicast to the sender, so nothing leaves the machine.
class EasyntFakeUnit {
  EasyntFakeUnit._(
    this._socket, {
    required this.macs,
    this.setCode = '0',
    required this.ip,
  }) {
    _sub = _socket.listen(_onEvent);
  }

  static Future<EasyntFakeUnit> start({
    List<String> macs = const ['B8208E0000F2'],
    String? setCode = '0',
    String ip = 'C0A800FA',
  }) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    return EasyntFakeUnit._(socket, macs: macs, setCode: setCode, ip: ip);
  }

  /// The IP field of the replies, 8 hex characters (NUL bytes: unset).
  final String ip;

  final RawDatagramSocket _socket;
  late final StreamSubscription<RawSocketEvent> _sub;

  final List<String> macs;

  /// The code in the `Z05IPACK` answer; null means no answer at all.
  String? setCode;

  /// Account flag and protocol of the replies.
  String flag = '2';
  String protocol = '0001';

  /// Answer every probe twice (a duplicate reply).
  bool answerTwice = false;

  /// Send a junk packet before the real reply.
  bool sendJunkFirst = false;

  /// Every packet received, in order.
  final List<Uint8List> received = [];

  int _probes = 0;

  int get port => _socket.port;

  int get probeCount => _probes;

  /// The nonce the reply to probe number [n] (1-based) carries.
  static String nonceFor(int n) => n.toString().padLeft(8, '0');

  List<Uint8List> get setPackets => [
    for (final p in received)
      if (_startsWith(p, 'Z04IPSET')) p,
  ];

  bool _startsWith(Uint8List p, String prefix) =>
      p.length >= prefix.length &&
      latin1.decode(p.sublist(0, prefix.length)) == prefix;

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    while (true) {
      final dg = _socket.receive();
      if (dg == null) return;
      _handle(dg);
    }
  }

  void _handle(Datagram dg) {
    final data = Uint8List.fromList(dg.data);
    received.add(data);
    if (_startsWith(data, 'Z02IPSEARCH')) {
      _probes++;
      if (sendJunkFirst) _enqueue(ascii.encode('junk'), dg);
      for (var i = 0; i < (answerTwice ? 2 : 1); i++) {
        for (final mac in macs) {
          _enqueue(
            easyntFakeReply(
              mac: mac,
              nonce: nonceFor(_probes),
              flag: flag,
              protocol: protocol,
              ip: ip,
            ),
            dg,
          );
        }
      }
    } else if (_startsWith(data, 'Z04IPSET') && setCode != null) {
      _enqueue(ascii.encode('Z05IPACK$setCode\r'), dg);
    }
  }

  // A send that returns 0 (full buffer) is retried, so a burst of replies is
  // never lost by the fake and the tests measure the service only.
  final _outbox = <(List<int>, InternetAddress, int)>[];
  Timer? _retry;
  bool _closed = false;

  void _enqueue(List<int> data, Datagram to) {
    _outbox.add((data, to.address, to.port));
    _flush();
  }

  void _flush() {
    _retry = null;
    while (!_closed && _outbox.isNotEmpty) {
      final (data, address, port) = _outbox.first;
      if (_socket.send(data, address, port) == 0) {
        _retry = Timer(const Duration(milliseconds: 1), _flush);
        return;
      }
      _outbox.removeAt(0);
    }
  }

  Future<void> close() async {
    _closed = true;
    _retry?.cancel();
    await _sub.cancel();
    _socket.close();
  }
}
