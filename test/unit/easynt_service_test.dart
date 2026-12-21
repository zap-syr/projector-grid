import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

/// An obviously fake device setup account, never the build's own.
const _setup = EasyntAccount(id: 'TEST_SETUP_ID', password: 'test-setup-key');

EasyntService _serviceFor(EasyntFakeUnit unit, {EasyntAccount? setupAccount}) =>
    EasyntService(
      broadcastAddress: _lo,
      port: unit.port,
      setupAccount: setupAccount ?? _setup,
    );

void main() {
  late EasyntFakeUnit unit;
  late EasyntService service;

  setUp(() async {
    unit = await EasyntFakeUnit.start();
    service = _serviceFor(unit);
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

    final unitAddress = InternetAddress('192.168.0.9');
    final otherAddress = InternetAddress('192.168.0.77');

    test('a Z05IPACK before the SET was sent is ignored', () async {
      final session = EasyntSetSession('b8208e0000f2');
      session.onDatagram(reply, unitAddress);
      expect(session.found.isCompleted, isTrue);

      session.onDatagram(ackOk, unitAddress);
      expect(session.ack.isCompleted, isFalse);

      session.markSetSent();
      session.onDatagram(ackRejected, unitAddress);
      expect((await session.ack.future).code, '3');
    });

    test('the first answer after the SET wins', () async {
      final session = EasyntSetSession('B8208E0000F2')
        ..onDatagram(reply, unitAddress);
      session.markSetSent();
      session.onDatagram(ackRejected, unitAddress);
      session.onDatagram(ackOk, unitAddress);
      expect((await session.ack.future).code, '3');
    });

    test('an answer before the unit was found is ignored', () {
      final session = EasyntSetSession('B8208E0000F2')
        ..markSetSent()
        ..onDatagram(ackOk, unitAddress);
      expect(session.found.isCompleted, isFalse);
      expect(session.ack.isCompleted, isFalse);
    });

    test('a reply of another MAC does not find the unit', () {
      final session = EasyntSetSession('B8208E0000F2')
        ..onDatagram(easyntFakeReply(mac: 'B8208E0000F3'), unitAddress);
      expect(session.found.isCompleted, isFalse);
    });

    test('an answer from another address is not the unit\'s', () async {
      final session = EasyntSetSession('B8208E0000F2')
        ..onDatagram(reply, unitAddress);
      session.markSetSent();

      session.onDatagram(ackOk, otherAddress);
      expect(session.ack.isCompleted, isFalse);

      session.onDatagram(ackRejected, unitAddress);
      expect((await session.ack.future).code, '3');
    });

    test('the unit is the address its discovery reply came from', () async {
      final session = EasyntSetSession('B8208E0000F2');
      // Another unit's reply and a stray one never set the address.
      session.onDatagram(easyntFakeReply(mac: 'B8208E0000F3'), otherAddress);
      session.onDatagram(reply, unitAddress);
      session.markSetSent();
      session.onDatagram(ackOk, otherAddress);
      expect(session.ack.isCompleted, isFalse);
      session.onDatagram(ackOk, unitAddress);
      expect((await session.ack.future).code, '0');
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
      service = _serviceFor(unit);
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
      service = _serviceFor(unit);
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
      // Stays: proves no further packet is sent after the cancel.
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
        setupAccount: _setup,
        newAccount: _account,
      );
      expect(unit.setPackets, [expected]);
    });

    test(
      'passes the network fields into the packet, at their offsets',
      () async {
        final attempt = await service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newName: 'STAGE1',
          newIp: '10.0.0.50',
          newSubnet: '255.255.0.0',
          newGateway: '10.0.0.1',
          newDns1: '10.0.0.2',
          newDns2: '0.0.0.0',
          dhcp: false,
          findWait: _short,
          ackWait: _short,
        );
        expect(attempt.status, EasyntSetStatus.applied);
        final packet = unit.setPackets.single;
        String at(int from) => ascii.decode(packet.sublist(from, from + 8));
        expect(ascii.decode(packet.sublist(107, 108)), '0');
        expect(at(108), '0A000032');
        expect(at(116), 'FFFF0000');
        expect(at(124), '0A000001');
        expect(at(132), '0A000002');
        expect(at(140), '00000000');
        // Name and network share the one packet: mode 1, no credential block.
        expect(packet.length, 150);
        expect(packet.sublist(73, 79), ascii.encode('STAGE1'));
      },
    );

    test(
      'dhcp true sets the flag and leaves the static fields alone',
      () async {
        await service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          dhcp: true,
          findWait: _short,
          ackWait: _short,
        );
        final packet = unit.setPackets.single;
        String at(int from) => ascii.decode(packet.sublist(from, from + 8));
        expect(ascii.decode(packet.sublist(107, 108)), '1');
        // The reply's own address and mask; its unset gateway and DNS go out
        // as ASCII zeros.
        expect(at(108), 'C0A800FA');
        expect(at(116), 'FFFFFF00');
        expect(at(124), '00000000');
      },
    );

    test('without network arguments the unit\'s own values go back', () async {
      await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newName: 'STAGE1',
        findWait: _short,
        ackWait: _short,
      );
      final packet = unit.setPackets.single;
      String at(int from) => ascii.decode(packet.sublist(from, from + 8));
      expect(ascii.decode(packet.sublist(107, 108)), '0');
      expect(at(108), 'C0A800FA');
      expect(at(116), 'FFFFFF00');
    });

    test(
      'a new account and a network change share one mode 3 packet',
      () async {
        await service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newAccount: _account,
          newIp: '10.0.0.50',
          newSubnet: '255.255.255.0',
          findWait: _short,
          ackWait: _short,
        );
        final packet = unit.setPackets.single;
        expect(packet.length, 183);
        expect(ascii.decode(packet.sublist(108, 116)), '0A000032');
      },
    );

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

    test('a unit that is set up now, asked without its account, is '
        'accountNowSetUp and nothing is sent', () async {
      unit.flag = '0';
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        newAccount: _account,
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.accountNowSetUp);
      expect(attempt.device!.accountStatus, EasyntAccountStatus.setUp);
      expect(unit.setPackets, isEmpty);
    });

    test('a set-up unit given its account is set as usual', () async {
      unit.flag = '0';
      final attempt = await service.set(
        interfaceAddress: _lo,
        mac: 'B8208E0000F2',
        currentAccount: _account,
        newName: 'X',
        findWait: _short,
        ackWait: _short,
      );
      expect(attempt.status, EasyntSetStatus.applied);
      expect(unit.setPackets, hasLength(1));
    });

    test('a unit with no IP and a new account throws ArgumentError and '
        'sends nothing', () async {
      await unit.close();
      unit = await EasyntFakeUnit.start(ip: '\x00' * 8);
      service = _serviceFor(unit);
      await expectLater(
        service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newAccount: _account,
          findWait: _short,
          ackWait: _short,
        ),
        throwsArgumentError,
      );
      expect(unit.setPackets, isEmpty);
    });

    test('a not-set-up unit with no setup account throws ArgumentError and '
        'sends nothing', () async {
      await unit.close();
      unit = await EasyntFakeUnit.start();
      service = EasyntService(broadcastAddress: _lo, port: unit.port);
      await expectLater(
        service.set(
          interfaceAddress: _lo,
          mac: 'B8208E0000F2',
          newAccount: _account,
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
