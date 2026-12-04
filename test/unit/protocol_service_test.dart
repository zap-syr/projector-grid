import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/services/warp_transfer.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

import '../helpers/fake_projector_server.dart';

void main() {
  late FakeProjectorServer projector;
  final service = PanasonicProtocolService();

  setUp(() async {
    projector = await FakeProjectorServer.start();
  });
  tearDown(() => projector.close());

  Future<String?> raw(String cmd) => service.sendRawCommand(
    projector.host,
    projector.port,
    'admin1',
    'panasonic',
    cmd,
  );

  /// A port nothing listens on — connect fails instantly with 'Timeout'.
  Future<int> closedPort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    return port;
  }

  group('response prefix stripping', () {
    test('strips exactly the leading 00', () async {
      projector.responses['QID'] = 'PT-RQ25K';
      expect(await raw('QID'), 'PT-RQ25K');
    });

    test('keeps a 00 that is part of the model name', () async {
      projector.responses['QID'] = '00PT-RZ1000';
      expect(await raw('QID'), '00PT-RZ1000');
    });

    test('keeps 00 inside the value', () async {
      projector.responses['QVX:RTMS1'] = 'RTMS1=1000';
      expect(await raw('QVX:RTMS1'), 'RTMS1=1000');
    });
  });

  group('authentication', () {
    test('unprotected mode sends a bare 00 prefix', () async {
      await raw('QID');
      expect(projector.received.single, '00QID');
    });

    test('protected mode prefixes MD5(login:password:token)', () async {
      projector.greeting = 'NTCONTROL 1 1a2b3c4d';
      projector.responses['PON'] = 'PON';
      await service.sendCommand(
        projector.host,
        projector.port,
        'admin1',
        'panasonic',
        'PON',
      );
      final expected = FakeProjectorServer.md5Prefix(
        'admin1',
        'panasonic',
        '1a2b3c4d',
      );
      expect(projector.received.single, '${expected}00PON');
      // Known-answer check so a change to the hash input order is caught.
      expect(expected, '31414862293de76966f47eefb8f365f3');
    });

    test('malformed token in protected mode is not sent', () async {
      projector.greeting = 'NTCONTROL 1 nothex!!';
      expect(await raw('QID'), isNull);
      expect(projector.received, isEmpty);
    });
  });

  group('failure classification', () {
    test('projector ER codes are failures for sendCommand', () async {
      projector.responses['PON'] = 'ERR3';
      expect(
        await service.sendCommand(
          projector.host,
          projector.port,
          '',
          '',
          'PON',
        ),
        isFalse,
      );
    });

    test('sendRawCommand drops ER401', () async {
      projector.responses['QVX:NSGS1'] = 'ER401';
      expect(await raw('QVX:NSGS1'), isNull);
    });

    test('sendRawCommand drops ERR codes and ER402', () async {
      projector.responses['QVX:EUWI0'] = 'ER402';
      projector.responses['QGU'] = 'ERR2';
      projector.responses['QGB'] = 'ERRA';
      expect(await raw('QVX:EUWI0'), isNull);
      expect(await raw('QGU'), isNull);
      expect(await raw('QGB'), isNull);
    });

    test('a reply whose key starts with ER is data, not a code', () async {
      projector.responses['QVX:ERWI0'] = 'ERWI0=+00384';
      projector.responses['QVX:ERRS2'] = 'ERRS2=F305';
      expect(await raw('QVX:ERWI0'), 'ERWI0=+00384');
      expect(await raw('QVX:ERRS2'), 'ERRS2=F305');
    });

    test('preserving variant keeps ER401 as data', () async {
      projector.responses['QVX:NSGS1'] = 'ER401';
      expect(
        await service.sendRawCommandPreservingErrorCodes(
          projector.host,
          projector.port,
          '',
          '',
          'QVX:NSGS1',
        ),
        'ER401',
      );
    });

    test('preserving variant still drops a bad handshake', () async {
      projector.greeting = 'HELLO';
      expect(
        await service.sendRawCommandPreservingErrorCodes(
          projector.host,
          projector.port,
          '',
          '',
          'QVX:NSGS1',
        ),
        isNull,
      );
    });

    test('connection refused is a transport failure', () async {
      final port = await closedPort();
      expect(
        await service.sendRawCommandPreservingErrorCodes(
          projector.host,
          port,
          '',
          '',
          'QID',
        ),
        isNull,
      );
      expect(
        await service.sendCommand(projector.host, port, '', '', 'PON'),
        isFalse,
      );
    });
  });

  group('sendBinaryCommand', () {
    final save = buildSaveFrame(WarpSlot.pc1);

    Future<Uint8List> binary(Uint8List frame, {int? port}) =>
        service.sendBinaryCommand(
          projector.host,
          port ?? projector.port,
          'admin1',
          'panasonic',
          frame,
        );

    test(
      'unprotected: the line is 01 and the frame as upper-case hex',
      () async {
        final reply = await binary(save);
        expect(projector.received.single, '010200AAE103');
        expect(reply, warpHexToBytes('0200AAE10003'));
      },
    );

    test('protected: the MD5 hash, then 01 and the hex', () async {
      projector.greeting = 'NTCONTROL 1 1a2b3c4d';
      await binary(save);
      final hash = FakeProjectorServer.md5Prefix(
        'admin1',
        'panasonic',
        '1a2b3c4d',
      );
      expect(projector.received.single, '${hash}010200AAE103');
    });

    test('a 4096-byte READ reply arrives whole', () async {
      final block = Uint8List.fromList([
        for (var i = 0; i < 4096; i++) (i * 13 + 5) & 0xFF,
      ]);
      projector.warp.setBlock(0x72, block);
      final reply = await binary(buildReadFrame(0x72, top: true));
      expect(reply.length, 9 + 4096 + 2);
      final packet = parseReadReply(reply);
      expect(packet.checksumOk, isTrue);
      expect(packet.location, 3);
      expect(packet.data, block);
    });

    test('FF 8B is a WarpProtocolException with its code', () async {
      await expectLater(
        binary(buildReadFrame(0x72, top: true)),
        throwsA(
          isA<WarpProtocolException>().having((e) => e.code, 'code', 0x8B),
        ),
      );
    });

    test('an ASCII error reply is a WarpProtocolException', () async {
      projector.warp.script(0, 'ERRA');
      await expectLater(
        binary(save),
        throwsA(
          isA<WarpProtocolException>().having((e) => e.code, 'code', isNull),
        ),
      );
    });

    test('a reply that is not hex is a WarpProtocolException', () async {
      projector.warp.script(0, '01ZZ');
      await expectLater(binary(save), throwsA(isA<WarpProtocolException>()));
    });

    test('connection refused is a WarpTransportException', () async {
      await expectLater(
        binary(save, port: await closedPort()),
        throwsA(isA<WarpTransportException>()),
      );
    });

    test('a bad handshake is a WarpTransportException', () async {
      projector.greeting = 'HELLO';
      await expectLater(binary(save), throwsA(isA<WarpTransportException>()));
      expect(projector.received, isEmpty);
    });

    test('an unreadable auth token is a WarpTransportException', () async {
      projector.greeting = 'NTCONTROL 1 nothex!!';
      await expectLater(binary(save), throwsA(isA<WarpTransportException>()));
      expect(projector.received, isEmpty);
    });

    test('a dropped connection is a WarpTransportException', () async {
      projector.warp.dropFrame(0);
      await expectLater(binary(save), throwsA(isA<WarpTransportException>()));
      // The wait is the reply timeout of the service.
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('ASCII commands still use the 00 marker', () async {
      projector.responses['QID'] = 'PT-RQ25K';
      expect(await raw('QID'), 'PT-RQ25K');
      expect(projector.received.single, '00QID');
    });

    test('a store and a reload round trip over the wire', () async {
      final caps = lookupWarpModelCaps('001c_00_26')!;
      final link = ProtocolWarpLink(
        service,
        ip: projector.host,
        port: projector.port,
        login: 'admin1',
        password: 'panasonic',
      );
      final full = identityWarpTable(caps.geometry);
      final result = await storeWarpMemory(
        link,
        slot: WarpSlot.pc1,
        caps: caps,
        full: full,
        gridColumns: 9,
        gridRows: 5,
        now: DateTime.utc(2026, 11, 28, 9, 30, 5),
      );
      expect(result.complete, isTrue);
      expect(result.frames, 21);
      // Every frame and command went over its own connection.
      expect(projector.warp.frames, hasLength(21));
      expect(projector.received, hasLength(23));

      final reloaded = await reloadWarpMemory(link, WarpSlot.pc1, caps);
      expect(reloaded.storedAt, DateTime.utc(2026, 11, 28, 9, 30, 5));
      expect(reloaded.gridCounts, (columns: 9, rows: 5));
      final table = decodeTable(
        (reloaded.read as WarpBlockRead).block,
        WarpEncoding.triple,
        caps.bits,
      );
      expect(table.planes.single.points, full.planes.single.points);
      expect(table.header, defaultWarpHeader(1));
    });
  });

  group('checkConnection', () {
    test('true when the port accepts', () async {
      expect(
        await service.checkConnection(projector.host, projector.port),
        isTrue,
      );
    });

    test('false when refused', () async {
      expect(
        await service.checkConnection(projector.host, await closedPort()),
        isFalse,
      );
    });
  });

  group('probeProjector', () {
    Future<Map<String, dynamic>?> probe({int? port}) => service.probeProjector(
      projector.host,
      port ?? projector.port,
      'operator',
      'stage2',
    );

    test('a protected projector that takes the login is online', () async {
      projector.greeting = 'NTCONTROL 1 1a2b3c4d';
      projector.responses['QID'] = 'PT-FAKE1';
      expect(await probe(), {
        'ip': projector.host,
        'name': 'PT-FAKE1',
        'status': 'online',
      });
      expect(
        projector.received.single,
        '${FakeProjectorServer.md5Prefix('operator', 'stage2', '1a2b3c4d')}'
        '00QID',
      );
    });

    test('a rejected login is auth_error', () async {
      projector.greeting = 'NTCONTROL 1 1a2b3c4d';
      projector.responses['QID'] = 'ERRA';
      expect(await probe(), {
        'ip': projector.host,
        'name': projector.host,
        'status': 'auth_error',
      });
    });

    test('a projector with no protection is unprotected', () async {
      projector.responses['QID'] = 'PT-FAKE1';
      expect((await probe())!['status'], 'unprotected');
    });

    test('no answer is null', () async {
      expect(await probe(port: await closedPort()), isNull);
    });

    test('another ER code is null', () async {
      projector.responses['QID'] = 'ERR1';
      expect(await probe(), isNull);
    });
  });

  group('pollProjectorTelemetry', () {
    Future<(ProbeResult, Map<String, dynamic>?)> poll() =>
        service.pollProjectorTelemetry(
          projector.host,
          projector.port,
          'admin1',
          'panasonic',
        );

    test('unprotected projector reports all fields', () async {
      projector.responses.addAll({
        'QID': 'PT-RQ25K',
        'QSN': 'SN123',
        'QVX:POWI1': 'POWI1=+00003',
        'QSH': '0',
        'QIN': 'HD1',
        'QVX:NSGS1': 'NSGS1=1080/60p',
        'QVX:RTMS1': 'RTMS1=2185',
        'QVX:LRTS3=00': 'LRTS3=00:1577',
        'QTM:0': '0030/0086',
        'QTM:1': '0041/0106',
        'QVX:VMOI2': 'VMOI2=+00230',
        'QVX:ERRS2': 'ERRS2=',
        'QTS': '07',
      });
      final (probe, t) = await poll();
      expect(probe, ProbeResult.unprotected);
      expect(t, {
        'modelName': 'PT-RQ25K',
        'serialNumber': 'SN123',
        'power': 'POWI1=+00003',
        'shutter': '0',
        'input': 'HD1',
        'signal': 'NSGS1=1080/60p',
        'runtime': 'RTMS1=2185',
        'lightRuntime': 'LRTS3=00:1577',
        'intakeTemp': '0030/0086',
        'exhaustTemp': '0041/0106',
        'acVoltage': 'VMOI2=+00230',
        'errors': 'ERRS2=',
        'testPattern': '07',
      });
    });

    test('without withSerial QSN is not sent', () async {
      projector.responses.addAll({
        'QID': 'PT-RQ25K',
        'QSN': 'SN123',
        'QSH': '0',
      });
      final (probe, t) = await service.pollProjectorTelemetry(
        projector.host,
        projector.port,
        '',
        '',
        withSerial: false,
      );
      expect(probe, ProbeResult.unprotected);
      expect(t!.containsKey('serialNumber'), isFalse);
      expect(t['shutter'], '0');
      expect(projector.received.any((c) => c.endsWith('QSN')), isFalse);
    });

    test('protected projector reports online', () async {
      projector.greeting = 'NTCONTROL 1 0badf00d';
      projector.responses.addAll({'QID': 'PT-RQ25K', 'QSH': '1'});
      final (probe, t) = await poll();
      expect(probe, ProbeResult.online);
      expect(t!['shutter'], '1');
    });

    test('ER codes on follow-up queries stay as data', () async {
      projector.responses.addAll({'QID': 'PT-RQ25K', 'QSH': '1'});
      final (probe, t) = await poll();
      expect(probe, ProbeResult.unprotected);
      expect(t!['signal'], 'ER401');
      expect(t['lightRuntime'], 'ER401');
    });

    test('every follow-up answering an ER code is offline', () async {
      projector.responses['QID'] = 'PT-RQ25K';
      expect(await poll(), (ProbeResult.offline, null));
    });

    test('ERRA on QID is unauthorized', () async {
      projector.responses['QID'] = 'ERRA';
      expect(await poll(), (ProbeResult.unauthorized, null));
    });

    test('malformed auth token is unauthorized, not offline', () async {
      projector.greeting = 'NTCONTROL 1 zz';
      expect(await poll(), (ProbeResult.unauthorized, null));
    });

    test('ER code on QID is offline', () async {
      projector.responses['QID'] = 'ERR3';
      expect(await poll(), (ProbeResult.offline, null));
    });

    test('unreachable projector is offline', () async {
      final (probe, t) = await service.pollProjectorTelemetry(
        projector.host,
        await closedPort(),
        '',
        '',
      );
      expect(probe, ProbeResult.offline);
      expect(t, isNull);
    });

    test('QID ok but every follow-up failing is offline', () async {
      projector.responses['QID'] = 'PT-RQ25K';
      projector.validHandshakes = 1;
      expect(await poll(), (ProbeResult.offline, null));
    });

    test('a single transport failure becomes null, not a sentinel', () async {
      projector.responses.addAll({'QID': 'PT-RQ25K', 'QSN': 'SN123'});
      // QID + QSN handshake fine; with concurrency 1 the remaining 10
      // queries fail in order.
      projector.validHandshakes = 2;
      final (probe, t) = await service.pollProjectorTelemetry(
        projector.host,
        projector.port,
        '',
        '',
        concurrency: 1,
      );
      expect(probe, ProbeResult.unprotected);
      expect(t!['serialNumber'], 'SN123');
      expect(t['power'], isNull);
      expect(t['errors'], isNull);
    });
  });
}
