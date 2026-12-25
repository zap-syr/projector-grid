import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/christie_simulator.dart';

SimChristie _projector({String model = 'M 4K25 RGB', int language = 0}) {
  final p = SimChristie(1, '127.0.0.1', model: model, language: language);
  addTearDown(p.dispose);
  return p;
}

final _session = SimSession((_) {});

extension on SimChristie {
  /// Sends one message, brackets included, and gives back the whole answer.
  String ask(String message, [SimSession? session]) => handle(
    ChristieFrameScanner().add(utf8.encode(message)).single,
    session ?? _session,
  );
}

void main() {
  test('answers like the documents and the recorded projectors', () {
    final p = _projector();
    expect(p.ask('(PWR?)'), '(PWR!001 "On")');
    expect(p.ask('(pwr ?)'), '(PWR!001 "On")');
    expect(p.ask('(PNG?)'), '(PNG!070 001 000 000)');
    expect(p.ask('(LAS+POWR?)'), '(LAS+POWR!750)');
    expect(p.ask('(ZOM?m)'), '(ZOM!M-1022 1040)');
    expect(p.ask('(ITP?E)'), '(ITP!E000)');
    expect(p.ask('(ITP)'), '(65535 00000 ERR00005 "ITP: Too Few Parameters")');
    expect(p.ask('(65535 1001ADR?)'), '(01001 00000ADR!000)');
    expect(
      p.ask('(SST+TEMP?2)'),
      '(SST+TEMP!002 000 "12 \u00B0C" "Air Intake Temperature")',
    );
    expect(
      p.ask('(SST+SIGN?5001)'),
      r'(SST+SIGN!5001 000 "HDMI, 3840x2160 @ 60.00Hz \(Good signal\)" '
      '"HDMI Port 1")',
    );
    expect(p.ask('(LAS+STAT?)'), '(LAS+STAT!003 "Enabled")');
    expect(p.ask('(UID?)'), '(UID!"Default User" 04)');
  });

  test('cuts a number to the range of the control', () {
    final p = _projector()..ask('(LAS+POWR 1200)');
    expect(p.ask('(LAS+POWR?)'), '(LAS+POWR!1000)');
  });

  test('the laser setpoints need LiteLOC off', () {
    final p = _projector();
    expect(p.ask('(LAS+REDP 500)'), contains('ERR00105'));
    expect(p.ask('(LAS+STAT 1)'), contains('ERR00105'));
    p.ask('(LAS+MODE 1)');
    expect(p.ask('(LAS+STAT?)'), '(LAS+STAT!001 "Disabled")');
    expect(p.ask(r'($LAS+REDP 500)'), r'$');
  });

  test('a list ends with its own mark and tells what cannot be picked', () {
    final inputs = _projector().ask('(SIN?L)');
    expect(inputs, startsWith('(SIN!L001 000 00000 "None")'));
    expect(inputs, contains('(SIN!L001 001 00013 "Christie Link [B]")'));
    expect(inputs, endsWith('(SIN!L111 "--END--")'));
    expect(_projector().ask('(SIN 0)'), contains('ERR00104'));
  });

  test('acknowledges with a dollar sign, an echo or a caret', () {
    final p = _projector();
    expect(p.ask('(SHU 0)'), isEmpty);
    expect(p.ask(r'($SHU 1)'), r'$');
    expect(p.ask('(#SHU 0)'), '(#SHU 0)');
    expect(p.ask(r'($SIN 99)'), endsWith('^'));
  });

  test('an error stands for no alarms', () {
    final p = _projector();
    const none = '(65535 00000 ERR00009 "No status items")';
    expect(p.ask('(SST+ALRM?)'), none);
    expect(p.ask(r'($SST+ALRM?)'), '$none^');
  });

  test('drops a message with a wrong checksum', () {
    final p = _projector();
    expect(christieChecksum('&con64 '), 240);
    expect(christieChecksum('&CON64 '), 144);
    final sum = christieChecksum('&SHU 0 ');
    expect(p.ask('(&SHU 0 ${sum + 1})'), isEmpty);
    expect(p.valueOf('SHU'), 1);
    p.ask('(&SHU 0 $sum)');
    expect(p.valueOf('SHU'), 0);
  });

  test('answers only its own address and the broadcast one', () {
    final p = _projector()..setValue('ADR', 5);
    expect(p.ask('(5PWR?)'), isNotEmpty);
    expect(p.ask('(65535 PWR?)'), isNotEmpty);
    expect(p.ask('(6 PWR?)'), isEmpty);
  });

  test('texts follow the language, numbers do not', () {
    final en = _projector();
    final ru = _projector(language: 8);
    expect(ru.ask('(PWR?)'), '(PWR!001 "Вкл.")');
    final numbers = RegExp(r'\(SST\+[A-Z]{4}!\d+ \d+');
    List<String?> of(SimChristie p) => [
      for (final m in numbers.allMatches(p.ask('(SST?)'))) m[0],
    ];
    expect(of(ru), of(en));
    expect(of(ru), isNotEmpty);
    expect(ru.ask('(SST+SYST?0)'), contains('Часы работы проектора'));
  });

  test('powers on and off through the states between', () {
    fakeAsync((async) {
      final p = _projector();
      p.ask('(PWR 0)');
      expect(p.ask('(PWR?)'), '(PWR!010 "Cooling Down")');
      expect(p.ask('(SHU?)'), '(SHU!001)');
      async.elapse(const Duration(seconds: 10));
      expect(p.power, 0);
      for (final refused in ['(SHU 0)', '(SIN 2)', '(ITP 1)', '(LHO 5)']) {
        expect(p.ask(refused), contains('ERR00105'), reason: refused);
      }
      expect(p.ask('(SST+SIGN?5001)'), contains('"N/A"'));
      p.ask('(PWR 1)');
      expect(p.power, 11);
      async.elapse(const Duration(seconds: 10));
      expect(p.power, 1);
    });
  });

  test('keeps the electronics on in standby when told to', () {
    fakeAsync((async) {
      final p = _projector()
        ..ask('(PWR+ELEC 1)')
        ..ask('(PWR 0)');
      async.elapse(const Duration(seconds: 10));
      expect(p.ask(r'($ITP 1)'), r'$');
      expect(p.ask('(SHU 0)'), contains('ERR00105'));
    });
  });

  test('moves the lens by steps, by running and to a position', () {
    fakeAsync((async) {
      final p = _projector()..ask('(LMV 100 200 300 400)');
      expect(
        [
          for (final a in ['LHO', 'LVO', 'ZOM', 'FCS']) p.valueOf(a),
        ],
        [100, 200, 300, 400],
      );
      p.ask('(LMV+HSTP -45)');
      expect(p.ask('(LHO?)'), '(LHO!055)');
      p.ask('(LMV+VRUN 1)');
      async.elapse(const Duration(seconds: 1));
      p.ask('(LMV+VRUN 0)');
      final stopped = p.valueOf('LVO');
      expect(stopped, greaterThan(200));
      async.elapse(const Duration(seconds: 1));
      expect(p.valueOf('LVO'), stopped);
      p.ask('(LMV+FSTP 9999)');
      expect(p.valueOf('FCS'), 1050);
      p.ask('(LCB+LOCK 1)');
      expect(p.ask('(LMV+HSTP 1)'), contains('ERR00105'));
    });
  });

  test('refuses what must never reach a projector', () {
    final warnings = <String>[];
    final p = _projector()..log = warnings.add;
    for (final m in ['LAS+EBLU 0', 'LAS+EGRN 0', 'LAS+ERED 1', 'DEF 111']) {
      expect(p.ask('($m)'), contains('ERR00'), reason: m);
    }
    expect(warnings, hasLength(4));
  });

  test('without a login only reads when the site asks for one', () {
    final p = _projector()
      ..login = 'user'
      ..password = 'secret'
      ..setValue('RAL', 1);
    final session = SimSession((_) {});
    expect(p.ask('(PWR?)', session), '(PWR!001 "On")');
    expect(p.ask('(SHU 0)', session), contains('ERR00116'));
    expect(p.ask('(UID "user" "wrong")', session), contains('ERR00116'));
    expect(p.ask(r'($UID "user" "secret")', session), r'$');
    expect(p.ask(r'($SHU 0)', session), r'$');
  });

  test('tells about a status change unless told not to', () {
    final sent = <String>[];
    final p = _projector()..open(SimSession(sent.add));
    expect(p.setStatus('TEMP', 2, 1, value: '41'), isTrue);
    expect(
      sent.single,
      r'(65535 00000 ERR00000 "System Warning: \(SST+TEMP?002\) '
      'Air Intake Temperature = 41 \u00B0C")',
    );
    // Escaped or not, brackets inside the quotes do not end the message.
    for (final text in [sent.single, sent.single.replaceAll(r'\', '')]) {
      expect(ChristieFrameScanner().add(utf8.encode(text)), hasLength(1));
    }
    const alarm = '(SST+ALRM!000 001 "41 \u00B0C" "Air Intake Temperature")';
    expect(p.ask('(SST+ALRM?)'), alarm);
    expect(p.ask('(SST+ALRM?0)'), alarm);
    expect(p.ask('(SST+ALRM?1)'), contains('ERR00003'));
    expect(p.ask('(SST+TEMP?2)'), startsWith('(SST+TEMP!002 001 '));
    p.ask('(EME 0)');
    p.setStatus('TEMP', 2, 0);
    expect(sent, hasLength(1));
  });

  test('cuts messages out of any chunks', () {
    final scanner = ChristieFrameScanner();
    expect(scanner.add(utf8.encode('noise(PW')), isEmpty);
    expect(scanner.add(utf8.encode('R?)(SHU?)(IT')), ['PWR?', 'SHU?']);
    expect(scanner.add(utf8.encode('(UID "a)b" "c\\"d")')), [
      'UID "a)b" "c\\"d"',
    ]);
  });

  test('keeps one connection open for many messages', () async {
    final server = ChristieSimServer(_projector(), 0);
    await server.start();
    final socket = await Socket.connect('127.0.0.1', server.boundPort);
    addTearDown(() async {
      socket.destroy();
      await server.stop();
    });
    final received = StringBuffer();
    final done = Completer<void>();
    socket.listen((bytes) {
      received.write(utf8.decode(bytes));
      if ('$received'.endsWith(r'$')) done.complete();
    });
    socket.add(utf8.encode(r'(SHU 0)(SHU?)($PWR?)'));
    await done.future.timeout(const Duration(seconds: 5));
    expect('$received', r'(SHU!000)(PWR!001 "On")$');
  });
}
