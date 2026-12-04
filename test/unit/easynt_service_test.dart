import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

import '../helpers/easynt_fake_data.dart';
import '../helpers/easynt_fake_unit.dart';

const _lo = '127.0.0.1';
const _short = Duration(milliseconds: 300);
const _account = EasyntAccount(id: 'pguser', password: 'pgpass01');

void main() {
  late EasyntFakeUnit unit;
  late EasyntService service;

  setUp(() async {
    unit = await EasyntFakeUnit.start();
    service = EasyntService(broadcastAddress: _lo, port: unit.port);
  });
  tearDown(() => unit.close());

  Future<List<EasyntDevice>> discover({Duration wait = _short}) =>
      service.discover(interfaceAddress: _lo, wait: wait).toList();

  group('setResultStatus', () {
    test('maps the Z05 code', () {
      expect(easyntSetStatusForCode('0'), EasyntSetStatus.applied);
      expect(easyntSetStatusForCode('3'), EasyntSetStatus.rejected);
      expect(easyntSetStatusForCode('7'), EasyntSetStatus.unknownCode);
    });
  });

  // A loopback fake cannot place a datagram between the reply and the SET
  // (the socket delivers them in separate events on Windows), so the order
  // is tested on the session the socket feeds.
  group('EasyntSetSession', () {
    final reply = easyntFakeReply();
    final ackOk = Uint8List.fromList(ascii.encode('Z05IPACK0\r'));
    final ackRejected = Uint8List.fromList(ascii.encode('Z05IPACK3\r'));

    test('a Z05IPACK before the SET was sent is ignored', () async {
      final session = EasyntSetSession('b8208e0000f2');
      session.onDatagram(reply);
      expect(session.found.isCompleted, isTrue);

      session.onDatagram(ackOk);
      expect(session.ack.isCompleted, isFalse);

      session.markSetSent();
      session.onDatagram(ackRejected);
      expect((await session.ack.future).code, '3');
    });

    test('the first answer after the SET wins', () async {
      final session = EasyntSetSession('B8208E0000F2')..onDatagram(reply);
      session.markSetSent();
      session.onDatagram(ackRejected);
      session.onDatagram(ackOk);
      expect((await session.ack.future).code, '3');
    });

    test('an answer before the unit was found is ignored', () {
      final session = EasyntSetSession('B8208E0000F2')
        ..markSetSent()
        ..onDatagram(ackOk);
      expect(session.found.isCompleted, isFalse);
      expect(session.ack.isCompleted, isFalse);
    });

    test('a reply of another MAC does not find the unit', () {
      final session = EasyntSetSession('B8208E0000F2')
        ..onDatagram(easyntFakeReply(mac: 'B8208E0000F3'));
      expect(session.found.isCompleted, isFalse);
    });
  });

  group('discover', () {
    test('emits the unit once even when it answers twice', () async {
      unit.answerTwice = true;
      final devices = await discover();
      expect(devices, hasLength(1));
      expect(devices.single.mac, 'B8208E0000F2');
      expect(unit.probeCount, 1);
    });

    test('two MACs give two devices', () async {
      await unit.close();
      unit = await EasyntFakeUnit.start(macs: ['B8208E0000F2', 'B8208E0000F3']);
      service = EasyntService(broadcastAddress: _lo, port: unit.port);
      final devices = await discover();
      expect(devices.map((d) => d.mac), ['B8208E0000F2', 'B8208E0000F3']);
    });

    test('a burst of 20 MACs gives 20 devices', () async {
      await unit.close();
      final macs = [
        for (var i = 0; i < 20; i++)
          'B8208E0000${i.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      ];
      unit = await EasyntFakeUnit.start(macs: macs);
      service = EasyntService(broadcastAddress: _lo, port: unit.port);
      final devices = await discover();
      expect(devices.map((d) => d.mac).toSet(), macs.toSet());
      expect(devices, hasLength(20));
    });

    test('ignores a packet that is not a reply', () async {
      unit.sendJunkFirst = true;
      final devices = await discover();
      expect(devices, hasLength(1));
    });

    test('closes after the wait', () async {
      final sw = Stopwatch()..start();
      await discover();
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(250));
    });

    test('cancelling early closes the stream and stops traffic', () async {
      final first = Completer<void>();
      final sub = service
          .discover(interfaceAddress: _lo, wait: const Duration(seconds: 30))
          .listen((_) {
            if (!first.isCompleted) first.complete();
          });
      await first.future;
      await sub.cancel();
      final seen = unit.received.length;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(unit.received.length, seen);
    });
  });

  group('set', () {
    test('uses the nonce of its own fresh discovery', () async {
      await discover();
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newAccount: _account,
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.applied);
      expect(attempt.code, '0');
      expect(attempt.device!.mac, 'B8208E0000F2');
      expect(unit.probeCount, 2);
      final expected = buildSetPacket(
        reply: EasyntReply.parse(
          easyntFakeReply(nonce: EasyntFakeUnit.nonceFor(2)),
        )!,
        newAccount: _account,
      );
      expect(unit.setPackets, [expected]);
    });

    test('sends exactly one probe before the SET', () async {
      await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newName: 'STAGE1',
        findWait: _short,
        ackWait: _short,
      );
      expect(unit.probeCount, 1);
      expect(unit.setPackets, hasLength(1));
      expect(latin1.decode(unit.received.first), startsWith('Z02IPSEARCH'));
    });

    test('code 3 is rejected', () async {
      unit.setCode = '3';
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newName: 'X',
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.rejected);
      expect(attempt.code, '3');
    });

    test('code 7 is an unknown code', () async {
      unit.setCode = '7';
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newName: 'X',
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.unknownCode);
      expect(attempt.code, '7');
    });

    test('no answer is noAck after the wait', () async {
      unit.setCode = null;
      final sw = Stopwatch()..start();
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newName: 'X',
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.noAck);
      expect(attempt.code, isNull);
      expect(attempt.device, isNotNull);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(250));
      expect(unit.setPackets, hasLength(1));
    });

    test('an unknown MAC is notFound and nothing is set', () async {
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'AAAAAAAAAAAA',
        newName: 'X',
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.notFound);
      expect(attempt.device, isNull);
      expect(unit.setPackets, isEmpty);
    });

    test('a set-up unit without currentAccount throws ArgumentError', () async {
      unit.flag = '0';
      await expectLater(
        service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newName: 'X',
          findWait: _short,
          ackWait: _short,
        ),
        throwsArgumentError,
      );
      expect(unit.setPackets, isEmpty);
    });

    test('protocol 0002 throws UnsupportedError', () async {
      unit.protocol = '0002';
      await expectLater(
        service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newName: 'X',
          findWait: _short,
          ackWait: _short,
        ),
        throwsUnsupportedError,
      );
      expect(unit.setPackets, isEmpty);
    });
  });
}
