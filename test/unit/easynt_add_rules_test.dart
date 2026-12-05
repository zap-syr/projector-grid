import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_add_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

import '../helpers/easynt_fake_device.dart';

void main() {
  group('addRowKindOf', () {
    final project = {'192.168.0.21'};

    test('a set up unit outside the project is addable', () {
      final d = easyntFakeDevice(
        ip: '192.168.0.22',
        status: EasyntAccountStatus.setUp,
      );
      expect(addRowKindOf(d, project), AddRowKind.addable);
    });

    test('a not set up unit needs configuring first', () {
      final d = easyntFakeDevice(ip: '192.168.0.22');
      expect(addRowKindOf(d, project), AddRowKind.notSetUp);
    });

    test('a unit whose IP is in the project is skipped', () {
      final d = easyntFakeDevice(
        ip: '192.168.0.21',
        status: EasyntAccountStatus.setUp,
      );
      expect(addRowKindOf(d, project), AddRowKind.inProject);
    });

    test('the project wins over the account state', () {
      final d = easyntFakeDevice(ip: '192.168.0.21');
      expect(addRowKindOf(d, project), AddRowKind.inProject);
    });
  });

  group('addableUnitCount', () {
    test('counts the units the Add dialog would check and add', () {
      final project = {'192.168.0.21'};
      final units = [
        easyntFakeDevice(
          mac: 'B8208E000001',
          ip: '192.168.0.22',
          status: EasyntAccountStatus.setUp,
        ),
        // Not set up: configure first, not counted.
        easyntFakeDevice(mac: 'B8208E000002', ip: '192.168.0.23'),
        // Already in the project: skipped, not counted.
        easyntFakeDevice(
          mac: 'B8208E000003',
          ip: '192.168.0.21',
          status: EasyntAccountStatus.setUp,
        ),
      ];
      expect(addableUnitCount(units, project), 1);
      expect(addableUnitCount(units, {}), 2);
      expect(addableUnitCount(const [], project), 0);
    });
  });

  group('resolveAddLogin', () {
    const card = (login: 'operator', password: 'card1');
    const setNow = {
      'B8208E0000F2': EasyntAccount(id: 'stage2', password: 's2'),
    };
    const own = {'B8208E0000F2': (login: 'crew', password: 'own1')};

    test('a unit with nothing of its own uses the card', () {
      final choice = resolveAddLogin(
        mac: 'B8208E0000F9',
        setJustNow: setNow,
        own: own,
        card: card,
      );
      expect(choice.source, AddLoginSource.card);
      expect(choice.login, card);
    });

    test('a login set in this session beats the card', () {
      final choice = resolveAddLogin(
        mac: 'b8208e0000f2',
        setJustNow: setNow,
        own: const {},
        card: card,
      );
      expect(choice.source, AddLoginSource.setJustNow);
      expect(choice.login, (login: 'stage2', password: 's2'));
    });

    test('a login typed for the unit beats both', () {
      final choice = resolveAddLogin(
        mac: 'B8208E0000F2',
        setJustNow: setNow,
        own: own,
        card: card,
      );
      expect(choice.source, AddLoginSource.own);
      expect(choice.login, (login: 'crew', password: 'own1'));
    });

    test('keys are looked up by upper case MAC', () {
      expect(addMacKey('b8208e0000f2'), 'B8208E0000F2');
    });
  });

  group('status words', () {
    test('an answer keeps its word', () {
      for (final word in ['online', 'unprotected', 'auth_error']) {
        expect(addStatusWord({'ip': '1.2.3.4', 'status': word}), word);
      }
    });

    test('no answer is offline', () {
      expect(addStatusWord(null), 'offline');
    });

    test('a word maps to the badge the node gets', () {
      expect(addConnectionStatus('online'), ConnectionStatus.connected);
      expect(addConnectionStatus('unprotected'), ConnectionStatus.unprotected);
      expect(addConnectionStatus('auth_error'), ConnectionStatus.unauthorized);
      expect(addConnectionStatus('offline'), ConnectionStatus.offline);
    });
  });

  group('wording', () {
    test('the title and the footer lines', () {
      expect(addDialogTitle(8), 'Add 8 projectors');
      expect(addDialogTitle(1), 'Add 1 projector');
      expect(addReadyMessage(6, 8), '6 of 8 can be added');
      expect(addReadyMessage(0, 2), '0 of 2 can be added');
      expect(addCheckingMessage(3, 6), 'Checking logins: 3 of 6 done');
    });

    test('the summary names what went wrong, in the board order', () {
      final s = addSummary(
        added: 6,
        total: 8,
        wrongLogin: 1,
        offline: 1,
        skipped: 2,
      );
      expect(s.title, '6 of 8 added');
      expect(s.detail, '1 with a wrong login, 1 offline, 2 skipped');
      expect(s.problems, isTrue);
    });

    test('the summary leaves out what did not happen', () {
      final s = addSummary(
        added: 3,
        total: 4,
        wrongLogin: 0,
        offline: 0,
        skipped: 1,
      );
      expect(s.detail, '1 skipped');
      expect(s.problems, isFalse);
    });

    test('a clean add says so', () {
      final s = addSummary(
        added: 4,
        total: 4,
        wrongLogin: 0,
        offline: 0,
        skipped: 0,
      );
      expect(s.detail, 'No problems found');
      expect(addLogText(s), 'Projector Network Setup: 4 of 4 added');
    });

    test('the log line carries the counts and no login', () {
      final s = addSummary(
        added: 6,
        total: 8,
        wrongLogin: 1,
        offline: 1,
        skipped: 2,
      );
      expect(
        addLogText(s),
        'Projector Network Setup: 6 of 8 added '
        '(1 with a wrong login, 1 offline, 2 skipped)',
      );
    });
  });

  group('runLimited', () {
    test('never runs more than the limit and keeps the order', () async {
      var running = 0;
      var most = 0;
      final done = <int>[];
      final tasks = [
        for (var i = 0; i < 20; i++)
          () async {
            running++;
            if (running > most) most = running;
            await Future<void>.delayed(Duration(milliseconds: 1 + i % 3));
            running--;
            return i * 2;
          },
      ];
      final results = await runLimited(
        tasks,
        kAddCheckConcurrency,
        onDone: (i, _) => done.add(i),
      );
      expect(most, kAddCheckConcurrency);
      expect(results, [for (var i = 0; i < 20; i++) i * 2]);
      expect(done.toSet(), {for (var i = 0; i < 20; i++) i});
    });

    test('an empty list finishes at once', () async {
      expect(await runLimited<int>(const [], 8), isEmpty);
    });
  });

  test('the burst size is the app cap', () {
    expect(kAddCheckConcurrency, 8);
    expect(kAddPort, 1024);
  });
}
