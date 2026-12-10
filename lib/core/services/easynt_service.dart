// UDP client for the projector network-setup protocol (port 10000): one
// broadcast probe to find units, and a SET sent to one unit.
//
// Runs in-process like `scanNetwork`, NOT through IsolateProtocolService:
// discovery is one broadcast plus a collect window while a modal dialog is
// open, and a SET is one packet plus one reply on a button press, so there is
// nothing here that could stall the UI.
//
// Transport only: no state, no UI and no logging. Callers log outcomes, and
// the new password must never reach any log.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../features/workspace/domain/easynt_device.dart';
import '../../features/workspace/domain/easynt_packets.dart';

/// How long [EasyntService.discover] collects replies by default.
const Duration kEasyntDiscoveryWait = Duration(seconds: 5);

/// How long [EasyntService.set] waits for its unit to answer the fresh probe.
const Duration kEasyntFindWait = Duration(seconds: 3);

/// How long [EasyntService.set] waits for the `Z05IPACK` answer.
const Duration kEasyntAckWait = Duration(seconds: 5);

/// How a SET ended.
enum EasyntSetStatus {
  /// The unit answered code "0".
  applied,

  /// The unit answered code "3".
  rejected,

  /// The unit answered another code; see [EasyntSetAttempt.code].
  unknownCode,

  /// The SET went out and nothing answered in time. It may or may not have
  /// been applied.
  noAck,

  /// The unit did not answer the fresh probe; no SET was sent.
  notFound,

  /// The fresh probe shows an account on a unit the caller believed had none
  /// (set up meanwhile, or by an earlier SET that went unanswered), and no
  /// account to authenticate with was given; no SET was sent.
  accountNowSetUp,
}

/// The result of one [EasyntService.set].
class EasyntSetAttempt {
  const EasyntSetAttempt({required this.status, this.code, this.device});

  final EasyntSetStatus status;

  /// The raw `Z05IPACK` result character, when one came back.
  final String? code;

  /// The fresh device the SET was built from; null for [EasyntSetStatus.notFound].
  final EasyntDevice? device;
}

/// Maps a `Z05IPACK` result code to a status.
EasyntSetStatus easyntSetStatusForCode(String code) => switch (code) {
  '0' => EasyntSetStatus.applied,
  '3' => EasyntSetStatus.rejected,
  _ => EasyntSetStatus.unknownCode,
};

/// Sorts the datagrams one [EasyntService.set] receives into the unit's
/// discovery reply and the answer to the SET.
///
/// Replies are broadcast, so another PC's SET answer can reach the socket
/// during the probe: an answer counts only after [markSetSent], that is after
/// our own SET went out, and only from the address the unit's own discovery
/// reply came from (it answers both from its own IP). Separate from the
/// socket so that order is testable.
class EasyntSetSession {
  EasyntSetSession(this.mac);

  /// The unit being set, compared case-insensitively.
  final String mac;

  final Completer<EasyntDevice> found = Completer<EasyntDevice>();
  final Completer<EasyntSetResult> ack = Completer<EasyntSetResult>();
  bool _setSent = false;
  String? _unitAddress;

  /// Call right after the SET packet was written to the socket.
  void markSetSent() => _setSent = true;

  /// [data] arrived from [from].
  void onDatagram(Uint8List data, InternetAddress from) {
    if (!found.isCompleted) {
      final device = EasyntDevice.fromBytes(data);
      if (device != null && device.mac.toUpperCase() == mac.toUpperCase()) {
        _unitAddress = from.address;
        found.complete(device);
      }
    } else if (_setSent && !ack.isCompleted && from.address == _unitAddress) {
      final result = EasyntSetResult.parse(data);
      if (result != null) ack.complete(result);
    }
  }
}

class EasyntService {
  /// [broadcastAddress] and [port] exist so tests can aim at a loopback fake
  /// unit; the app always uses the defaults.
  ///
  /// [setupAccount] is the device setup account a unit that is not set up
  /// accepts; without it such a unit cannot be set.
  EasyntService({
    String broadcastAddress = '255.255.255.255',
    int port = kEasyntPort,
    EasyntAccount? setupAccount,
  }) : _broadcastAddress = InternetAddress(broadcastAddress),
       // The fields are private so a fake can implement the class without
       // them.
       // ignore: prefer_initializing_formals
       _port = port,
       // ignore: prefer_initializing_formals
       _setupAccount = setupAccount;

  final InternetAddress _broadcastAddress;
  final int _port;
  final EasyntAccount? _setupAccount;

  /// Binds to the interface's own address so the probe leaves through it and
  /// the projectors' broadcast replies come back to this socket.
  Future<RawDatagramSocket> _bind(String interfaceAddress) async {
    final socket = await RawDatagramSocket.bind(
      InternetAddress(interfaceAddress),
      0,
    );
    socket.broadcastEnabled = true;
    return socket;
  }

  /// A send that wrote nothing (a full socket buffer) is an error, never
  /// ignored; the caller must not resend a SET on its own.
  void _send(RawDatagramSocket socket, List<int> packet) {
    if (socket.send(packet, _broadcastAddress, _port) != packet.length) {
      throw const SocketException('Datagram was not sent');
    }
  }

  /// One read event can stand for many queued datagrams (about twenty units
  /// answer a probe at once), and a single receive() would leave the rest
  /// unread until the next event, which may never come.
  Iterable<Datagram> _drain(RawDatagramSocket socket) sync* {
    while (true) {
      final dg = socket.receive();
      if (dg == null) return;
      yield dg;
    }
  }

  /// Sends one probe and emits each unit that answers once (first reply wins,
  /// by MAC) until [wait] ends. Cancelling the subscription stops everything
  /// at once.
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) {
    late final StreamController<EasyntDevice> controller;
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? sub;
    Timer? timer;
    var stopped = false;

    void stop() {
      stopped = true;
      timer?.cancel();
      sub?.cancel();
      socket?.close();
    }

    Future<void> start() async {
      final seen = <String>{};
      try {
        final bound = await _bind(interfaceAddress);
        if (stopped) {
          bound.close();
          return;
        }
        socket = bound;
        sub = bound.listen((event) {
          if (event != RawSocketEvent.read) return;
          for (final dg in _drain(bound)) {
            final device = EasyntDevice.fromBytes(Uint8List.fromList(dg.data));
            if (device != null && seen.add(device.mac)) controller.add(device);
          }
        });
        _send(bound, buildSearchPacket());
        timer = Timer(wait, () {
          stop();
          controller.close();
        });
      } on SocketException catch (e, st) {
        stop();
        controller.addError(e, st);
        controller.close();
      }
    }

    controller = StreamController<EasyntDevice>(
      onListen: start,
      onCancel: stop,
    );
    return controller.stream;
  }

  /// Sets the unit with [mac]: a fresh probe first (the reply's nonce feeds
  /// the auth hash, so an old reply is useless), then one SET packet, then a
  /// wait for the unit's answer. Never retries, and never reports success
  /// without the unit's own answer.
  ///
  /// The network fields ([newIp], [newSubnet], [newGateway], [newDns1],
  /// [newDns2] as dotted addresses, and [dhcp]) travel in the same packet as
  /// the name and the account. Each left null keeps what the unit's own reply
  /// says, so a caller that does not touch the network sends the unit's
  /// values back unchanged.
  ///
  /// Throws [UnsupportedError] or [ArgumentError] from [buildSetPacket] when
  /// the unit cannot be set this way; callers gate on [EasyntDevice.canSet].
  Future<EasyntSetAttempt> set({
    required String interfaceAddress,
    required String mac,
    EasyntAccount? currentAccount,
    EasyntAccount? newAccount,
    String? newName,
    String? newIp,
    String? newSubnet,
    String? newGateway,
    String? newDns1,
    String? newDns2,
    bool? dhcp,
    Duration findWait = kEasyntFindWait,
    Duration ackWait = kEasyntAckWait,
  }) async {
    final socket = await _bind(interfaceAddress);
    StreamSubscription<RawSocketEvent>? sub;
    try {
      final session = EasyntSetSession(mac);
      sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        for (final dg in _drain(socket)) {
          session.onDatagram(Uint8List.fromList(dg.data), dg.address);
        }
      });

      _send(socket, buildSearchPacket());
      final device = await session.found.future
          .then<EasyntDevice?>((d) => d)
          .timeout(findWait, onTimeout: () => null);
      if (device == null) {
        return const EasyntSetAttempt(status: EasyntSetStatus.notFound);
      }

      // The caller's account fields were built for a unit with no account;
      // without the current one, the set-up unit would only be refused.
      if (currentAccount == null &&
          device.accountStatus == EasyntAccountStatus.setUp) {
        return EasyntSetAttempt(
          status: EasyntSetStatus.accountNowSetUp,
          device: device,
        );
      }

      final packet = buildSetPacket(
        reply: device.reply,
        currentAccount: currentAccount,
        setupAccount: _setupAccount,
        newAccount: newAccount,
        newName: newName,
        newIp: newIp,
        newSubnet: newSubnet,
        newGateway: newGateway,
        newDns1: newDns1,
        newDns2: newDns2,
        dhcp: dhcp,
      );
      _send(socket, packet);
      session.markSetSent();

      final result = await session.ack.future
          .then<EasyntSetResult?>((r) => r)
          .timeout(ackWait, onTimeout: () => null);
      if (result == null) {
        return EasyntSetAttempt(status: EasyntSetStatus.noAck, device: device);
      }
      return EasyntSetAttempt(
        status: easyntSetStatusForCode(result.code),
        code: result.code,
        device: device,
      );
    } finally {
      await sub?.cancel();
      socket.close();
    }
  }
}
