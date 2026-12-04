import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/status_pill.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_result_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.5';

/// Typed into the fields: odd enough that nothing else contains them.
const _login = 'zq7login';
const _password = 'zq7secret';
const _currentLogin = 'zq7current';
const _currentPassword = 'zq7oldpass';

const _account = EasyntAccount(id: _login, password: _password);

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

EasyntDevice _unit(int i, {bool setUp = false, String name = 'FAKE01'}) =>
    easyntFakeDevice(
      mac: _mac(i),
      name: name,
      serial: 'FAKESN00$i',
      ip: '192.168.0.$i',
      status: setUp ? EasyntAccountStatus.setUp : EasyntAccountStatus.notSetUp,
    );

/// A job for unit [i]: an account for a not-set-up unit, or a rename.
EasyntBulkJob _job(
  int i, {
  String? newName,
  bool setUp = false,
  bool account = true,
}) => EasyntBulkJob(
  device: _unit(i, setUp: setUp),
  newName: newName,
  newAccount: account ? _account : null,
  currentAccount: setUp
      ? const EasyntAccount(id: _currentLogin, password: _currentPassword)
      : null,
);

/// What a unit shows once its job went through.
EasyntDevice _fresh(EasyntBulkJob job) => easyntFakeDevice(
  mac: job.device.mac,
  name: job.newName ?? job.device.name,
  serial: job.device.serial,
  ip: job.device.ipAddress,
  status: job.newAccount != null || job.wasSetUp
      ? EasyntAccountStatus.setUp
      : EasyntAccountStatus.notSetUp,
);

EasyntSetAttempt _attempt(EasyntSetStatus status, {String? code}) =>
    EasyntSetAttempt(status: status, code: code);

/// A fake whose every discovery round hears every unit as its job made it.
FakeEasyntService _fakeHearing(List<EasyntBulkJob> jobs) =>
    FakeEasyntService()
      ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];

/// What the dialog popped with, and whether it popped.
class _Popped {
  var done = false;
  EasyntBulkResult? result;
}

Future<_Popped> _open(
  WidgetTester tester,
  FakeEasyntService fake,
  List<EasyntBulkJob> jobs, {
  ThemeData? theme,
  Size window = const Size(1600, 1000),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final popped = _Popped();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [easyntServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped.result = await EasyntBulkResultDialog.show(
                  context,
                  jobs: jobs,
                  interfaceAddress: _iface,
                );
                popped.done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: a running dialog never settles (spinners).
  await tester.pump();
  await tester.pump();
  return popped;
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _done => _key('bulk-done');
Finder get _dialog => _key('easynt-bulk-result-dialog');

bool _doneEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_done).onPressed != null;

/// Pumps until the dialog has finished: nothing is running, so Stop is gone
/// (Done is live during the check already, as closing ends the check).
Future<void> _finish(WidgetTester tester) async {
  for (var i = 0; i < 200; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (_key('bulk-stop').evaluate().isEmpty) break;
  }
  await tester.pump();
}

String _badge(WidgetTester tester, int i) => tester
    .widget<StatusPill>(
      find.descendant(
        of: _key('bulk-result-badge-${_mac(i)}'),
        matching: find.byType(StatusPill),
      ),
    )
    .label;

String? _tip(WidgetTester tester, int i) {
  final tip = find.descendant(
    of: _key('bulk-result-badge-${_mac(i)}'),
    matching: find.byType(CustomTooltip),
  );
  return tip.evaluate().isEmpty
      ? null
      : tester.widget<CustomTooltip>(tip).message;
}

String _header(WidgetTester tester) => tester
    .widget<Text>(
      find
          .descendant(
            of: _key('bulk-result-header'),
            matching: find.byType(Text),
          )
          .first,
    )
    .data!;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold)));

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('running', () {
    testWidgets('sends one unit at a time, in order, and shows where it is', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2), _job(3)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      await _open(tester, fake, jobs);

      expect(_header(tester), 'Configuring 1 of 3');
      expect(fake.setEvents, ['start ${_mac(1)}']);
      expect(_badge(tester, 1), 'Sending');
      expect(_badge(tester, 2), 'Waiting');
      expect(_badge(tester, 3), 'Waiting');
      expect(_doneEnabled(tester), isFalse);
      expect(find.text('Stop'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      // Still the first one's turn: the second has not started.
      expect(fake.setEvents, ['start ${_mac(1)}']);

      await tester.pump(const Duration(seconds: 1));
      expect(fake.setEvents, [
        'start ${_mac(1)}',
        'end ${_mac(1)}',
        'start ${_mac(2)}',
      ]);
      expect(_header(tester), 'Configuring 2 of 3');
      expect(_badge(tester, 1), 'Checking');
      expect(_badge(tester, 2), 'Sending');

      await _finish(tester);
      expect(fake.setEvents, [
        'start ${_mac(1)}',
        'end ${_mac(1)}',
        'start ${_mac(2)}',
        'end ${_mac(2)}',
        'start ${_mac(3)}',
        'end ${_mac(3)}',
      ]);
      expect(fake.maxSetsInFlight, 1);
    });

    testWidgets('the SETs are the jobs, as they came', (tester) async {
      final jobs = [_job(1, newName: 'PJ1'), _job(2, setUp: true)];
      final fake = _fakeHearing(jobs);
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(fake.setCalls.length, 2);
      expect(fake.setCalls[0].mac, _mac(1));
      expect(fake.setCalls[0].interfaceAddress, _iface);
      expect(fake.setCalls[0].newName, 'PJ1');
      expect(fake.setCalls[0].newAccount, same(jobs[0].newAccount));
      expect(fake.setCalls[0].currentAccount, isNull);
      expect(fake.setCalls[1].newName, isNull);
      expect(fake.setCalls[1].currentAccount!.id, _currentLogin);
    });

    testWidgets('the check starts once the last SET is done, and its rows say '
        'Checking until a round sees them', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = FakeEasyntService()
        ..holdOpen = true
        ..devicesForCall = (_) => [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 100));

      // Both SETs are out, the round is open and has heard one unit.
      expect(fake.setCalls.length, 2);
      expect(_header(tester), 'Checking the projectors');
      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Checking');
      // The check only looks, so Done may end it.
      expect(_doneEnabled(tester), isTrue);

      // Every round runs its wait out without hearing the second unit.
      for (var round = 0; round < 4; round++) {
        await fake.finishDiscovery();
        await tester.pump();
      }
      await _finish(tester);
      expect(_badge(tester, 2), 'Not confirmed');
      expect(fake.discoverAddresses.length, 4);
    });
  });

  group('results', () {
    testWidgets('all confirmed: the header, the check and Done only', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2), _job(3)];
      await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);

      expect(_header(tester), '3 of 3 succeeded');
      expect(find.byIcon(Icons.check), findsWidgets);
      expect(find.textContaining('need a retry'), findsNothing);
      expect(find.textContaining('needs a retry'), findsNothing);
      for (final i in [1, 2, 3]) {
        expect(_badge(tester, i), 'Configured');
        expect(_tip(tester, i), isNull);
      }
      expect(_key('bulk-retry'), findsNothing);
      expect(_key('bulk-stop'), findsNothing);
      expect(_doneEnabled(tester), isTrue);
      expect(
        find.text(
          'Each result is confirmed by a fresh broadcast discovery, matched '
          'by MAC address.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('every kind of failure has its badge and its reason', (
      tester,
    ) async {
      final jobs = [
        _job(1, setUp: true), // refused
        _job(2), // unknown code
        _job(3), // no answer
        _job(4), // not found
        _job(5), // has an account now
        _job(6), // the SET could not be sent
        _job(7), // fine
      ];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      fake.setResultsByMac[_mac(2)] = _attempt(
        EasyntSetStatus.unknownCode,
        code: '7',
      );
      fake.setResultsByMac[_mac(3)] = _attempt(EasyntSetStatus.noAck);
      fake.setResultsByMac[_mac(4)] = _attempt(EasyntSetStatus.notFound);
      fake.setResultsByMac[_mac(5)] = _attempt(EasyntSetStatus.accountNowSetUp);
      fake.setErrorsByMac[_mac(6)] = ArgumentError('Bad value');
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 1), 'Failed');
      expect(
        _tip(tester, 1),
        'Account change not supported by this projector.',
      );
      expect(_badge(tester, 2), 'Failed');
      expect(_tip(tester, 2), 'The projector answered with error code 7.');
      expect(_badge(tester, 3), 'Response timeout');
      expect(_tip(tester, 3), contains('No answer from the projector'));
      expect(_badge(tester, 4), 'Not found');
      expect(
        _tip(tester, 4),
        'The projector did not answer, so nothing was sent.',
      );
      expect(_badge(tester, 5), 'Has an account now');
      expect(
        _tip(tester, 5),
        'Close and scan again, then configure it with the login it has now.',
      );
      expect(_badge(tester, 6), 'Failed');
      expect(_tip(tester, 6), 'Could not send: Bad value');
      // Only code 0 plus the confirming discovery is a success, even though
      // every unit would have answered the check.
      expect(_badge(tester, 7), 'Configured');
      expect(_header(tester), '1 of 7 succeeded');
      expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
      // Everything but the unit that needs its current login can be retried.
      expect(find.text('5 need a retry'), findsOneWidget);
      expect(find.text('Retry failed (5)'), findsOneWidget);
    });

    testWidgets('a unit that answered OK but was not seen in any round is Not '
        'confirmed', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Not confirmed');
      expect(
        _tip(tester, 2),
        'Applied, but the projector has not answered a scan yet. Scan again in '
        'a few seconds.',
      );
      // Four rounds, then it gave up.
      expect(fake.discoverAddresses.length, 4);
      expect(fake.discoverAddresses.toSet(), {_iface});
      expect(find.text('1 needs a retry'), findsOneWidget);
    });

    testWidgets('a unit seen in a later round is Configured', (tester) async {
      final jobs = [_job(1)];
      final fake = FakeEasyntService()
        ..devicesForCall = (call) => call < 2 ? [] : [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 1), 'Configured');
      expect(fake.discoverAddresses.length, 3);
    });

    testWidgets('the check stops early once every unit was seen', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs)..holdOpen = true;
      await _open(tester, fake, jobs);
      await _finish(tester);

      // One round, closed by the dialog before the wait ran out.
      expect(fake.discoverAddresses.length, 1);
      expect(fake.discoverCancelCount, 1);
      expect(_header(tester), '2 of 2 succeeded');
    });

    testWidgets('a unit seen with another name is Not confirmed and says '
        'which', (tester) async {
      final jobs = [_job(1, newName: 'PJ1')];
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [
          easyntFakeDevice(
            mac: _mac(1),
            name: 'OLD',
            status: EasyntAccountStatus.setUp,
          ),
        ];
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 1), 'Not confirmed');
      expect(
        _tip(tester, 1),
        'The projector answered OK but still reports the name OLD.',
      );
    });

    testWidgets('an account sent to a unit that still has none is Not '
        'confirmed', (tester) async {
      final jobs = [_job(1)];
      final fake = FakeEasyntService()..devicesForCall = (_) => [_unit(1)];
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 1), 'Not confirmed');
      expect(_tip(tester, 1), contains('no account'));
    });

    testWidgets('the New name column is there only when a rename was asked '
        'for', (tester) async {
      final plain = [_job(1), _job(2)];
      await _open(tester, _fakeHearing(plain), plain);
      await _finish(tester);
      expect(find.text('New name'), findsNothing);
      expect(find.text('Projector'), findsOneWidget);
      expect(find.text('MAC'), findsOneWidget);
      expect(find.text('Result'), findsOneWidget);
      expect(find.text('New IP'), findsNothing);
      expect(find.text('B8:20:8E:00:00:01'), findsOneWidget);

      final renamed = [_job(1, newName: 'PJ1'), _job(2, newName: 'PJ2')];
      await _open(tester, _fakeHearing(renamed), renamed);
      await _finish(tester);
      expect(find.text('New name'), findsOneWidget);
      expect(find.text('PJ1'), findsOneWidget);
      expect(find.text('PJ2'), findsOneWidget);
    });

    testWidgets('the new name is dim until the unit confirms it', (
      tester,
    ) async {
      final jobs = [_job(1, newName: 'PJ1'), _job(2, newName: 'PJ2')];
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await _finish(tester);

      Color? colorOf(String text) =>
          tester.widget<Text>(find.text(text)).style?.color;
      expect(colorOf('PJ1'), isNot(colorOf('PJ2')));
    });
  });

  group('Stop', () {
    testWidgets('stops after the SET in flight, leaves the rest Not sent and '
        'still checks the one that went through', (tester) async {
      final jobs = [_job(1), _job(2), _job(3)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(_key('bulk-stop'));
      await tester.pump();
      expect(tester.widget<TextButton>(_key('bulk-stop')).onPressed, isNull);
      expect(_doneEnabled(tester), isFalse);
      await _finish(tester);

      expect(fake.setCalls.length, 1);
      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Not sent');
      expect(_badge(tester, 3), 'Not sent');
      expect(_header(tester), '1 of 3 succeeded');
      expect(find.text('Retry failed (2)'), findsOneWidget);
      expect(find.text('2 need a retry'), findsOneWidget);
      expect(_container(tester).read(eventLogProvider).length, 1);
    });

    testWidgets('during the check it ends the check', (tester) async {
      final jobs = [_job(1), _job(2)];
      // Rounds that never end by themselves.
      final fake = FakeEasyntService()
        ..holdOpen = true
        ..devicesForCall = (_) => [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_header(tester), 'Checking the projectors');
      expect(tester.widget<TextButton>(_key('bulk-stop')).onPressed, isNotNull);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_key('bulk-stop'));
      await tester.pump();
      await tester.pump();

      expect(_doneEnabled(tester), isTrue);
      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Not confirmed');
      expect(_tip(tester, 2), contains('checking was stopped'));
      expect(fake.setCalls.length, 2);
    });
  });

  group('Retry failed', () {
    testWidgets('sends only the failed units, one at a time, and says so when '
        'it is done', (tester) async {
      final jobs = [_job(1), _job(2), _job(3)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.notFound);
      fake.setResultsByMac[_mac(3)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(fake.setCalls.length, 3);
      expect(find.text('Retry failed (2)'), findsOneWidget);

      fake.setResultsByMac.clear();
      fake.setDelay = const Duration(seconds: 1);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('bulk-retry'));
      await tester.pump();
      await tester.pump();

      expect(_header(tester), 'Configuring 1 of 2');
      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Sending');
      expect(_badge(tester, 3), 'Waiting');
      await _finish(tester);

      expect(
        [for (final c in fake.setCalls.skip(3)) c.mac],
        [_mac(2), _mac(3)],
      );
      expect(fake.maxSetsInFlight, 1);
      expect(_header(tester), '3 of 3 succeeded');
      expect(_key('bulk-retry'), findsNothing);
    });

    testWidgets('a double click on Retry failed runs it once', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.notFound);
      await _open(tester, fake, jobs);
      await _finish(tester);
      fake.setResultsByMac.clear();
      await tester.pump(const Duration(milliseconds: 600));

      Future<void> click(Offset at) async {
        final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
        await g.up();
      }

      final at = tester.getCenter(_key('bulk-retry'));
      await click(at);
      await tester.pump(const Duration(milliseconds: 100));
      await click(at);
      await tester.pump();
      await _finish(tester);

      expect(
        [for (final c in fake.setCalls) c.mac],
        [_mac(1), _mac(2), _mac(2)],
      );
    });

    testWidgets('a unit that has an account now is not retried', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.accountNowSetUp);
      await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_badge(tester, 2), 'Has an account now');
      expect(_key('bulk-retry'), findsNothing);
      expect(find.textContaining('retry'), findsNothing);
    });
  });

  group('Retry failed checks before it writes', () {
    Future<void> clickAt(WidgetTester tester, Offset at) async {
      final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
      await g.up();
    }

    // Past the double-click lock that follows the end of a run.
    Future<void> retry(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      await clickAt(tester, tester.getCenter(_key('bulk-retry')));
      await tester.pump();
      await _finish(tester);
    }

    int setsTo(FakeEasyntService fake, int i) =>
        fake.setCalls.where((c) => c.mac == _mac(i)).length;

    testWidgets('a Not confirmed unit is only checked: no second SET, and it '
        'stays Not confirmed while it is not seen', (tester) async {
      final jobs = [_job(1, setUp: true, newName: 'PJ1'), _job(2)];
      final fake = FakeEasyntService()..devicesForCall = (_) => [];
      fake.setResultsByMac[_mac(2)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');
      expect(find.text('Retry failed (2)'), findsOneWidget);

      await retry(tester);
      expect(setsTo(fake, 1), 1);
      expect(setsTo(fake, 2), 2);
      expect(_badge(tester, 1), 'Not confirmed');
    });

    testWidgets('a Not confirmed unit that still shows the old name is sent '
        'its SET again, and becomes Configured when it takes', (tester) async {
      final jobs = [_job(1, setUp: true, newName: 'PJ1', account: false)];
      final old = _unit(1, setUp: true);
      // Code 0 but the rename did not take: the first run hears the old name.
      final fake = FakeEasyntService()..devicesForCall = (_) => [old];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');
      expect(_tip(tester, 1), contains('still reports the name FAKE01'));
      final seen = fake.discoverAddresses.length;
      // The retry check still hears the old name; the check after the SET
      // hears the new one.
      fake.devicesForCall = (call) => call == seen ? [old] : [_fresh(jobs[0])];

      await retry(tester);
      expect(fake.setCalls, hasLength(2));
      expect(_badge(tester, 1), 'Configured');
    });

    testWidgets('a Not confirmed unit seen with the change becomes Configured'
        'without a SET', (tester) async {
      final jobs = [_job(1, newName: 'PJ1')];
      // Not seen while the SET is checked, seen on the retry.
      final fake = FakeEasyntService()
        ..devicesForCall = (call) => call < 4 ? [] : [_fresh(jobs[0])];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');

      await retry(tester);
      expect(_badge(tester, 1), 'Configured');
      expect(fake.setCalls, hasLength(1));
    });

    testWidgets('a set-up unit whose new account was applied is not sent its '
        'old login again', (tester) async {
      final jobs = [_job(1, setUp: true)];
      final fake = FakeEasyntService()..devicesForCall = (_) => [];
      await _open(tester, fake, jobs);
      await _finish(tester);
      // The unit now answers to the new login; the old one is refused.
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      await retry(tester);
      expect(fake.setCalls, hasLength(1));
      expect(_badge(tester, 1), 'Not confirmed');
    });

    testWidgets('a Response timeout whose reply shows the new name is '
        'Configured, no SET', (tester) async {
      final jobs = [_job(1, setUp: true, newName: 'PJ1')];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Response timeout');

      await retry(tester);
      expect(_badge(tester, 1), 'Configured');
      expect(fake.setCalls, hasLength(1));
    });

    testWidgets('a Response timeout whose reply shows the old name is written '
        'again', (tester) async {
      final jobs = [_job(1, setUp: true, newName: 'PJ1')];
      final old = _unit(1, setUp: true);
      // The first round (the retry check) hears the old name, later ones the
      // new one.
      final fake = FakeEasyntService()
        ..devicesForCall = (call) => call == 0 ? [old] : [_fresh(jobs[0])];
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Response timeout');
      fake.setResultsByMac.clear();

      await retry(tester);
      expect(fake.setCalls, hasLength(2));
      expect(fake.setCalls.last.newName, 'PJ1');
      expect(_badge(tester, 1), 'Configured');
    });

    testWidgets('a Response timeout of a reset unit that is still not set up '
        'is written again', (tester) async {
      final jobs = [_job(1)];
      final fake = FakeEasyntService()
        ..devicesForCall = (call) => call == 0 ? [_unit(1)] : [_fresh(jobs[0])];
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);
      fake.setResultsByMac.clear();

      await retry(tester);
      expect(fake.setCalls, hasLength(2));
      expect(_badge(tester, 1), 'Configured');
    });

    testWidgets('a Response timeout of a set-up unit sent only an account '
        'cannot be told: no SET and the tooltip says why', (tester) async {
      final jobs = [_job(1, setUp: true)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);

      await retry(tester);
      expect(fake.setCalls, hasLength(1));
      expect(_badge(tester, 1), 'Response timeout');
      expect(
        _tip(tester, 1),
        'Could not tell whether the new login was applied. Try the new and '
        'the old login on the projector.',
      );
    });

    testWidgets('a Response timeout whose unit is not seen gets no SET', (
      tester,
    ) async {
      final jobs = [_job(1, newName: 'PJ1')];
      final fake = FakeEasyntService()..devicesForCall = (_) => [];
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);

      await retry(tester);
      expect(fake.setCalls, hasLength(1));
      expect(_badge(tester, 1), 'Response timeout');
    });

    testWidgets('Failed, Not found and Not sent rows get a normal SET, one at '
        'a time and in order', (tester) async {
      final jobs = [_job(1), _job(2), _job(3), _job(4)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.notFound);
      fake.setResultsByMac[_mac(3)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      await _finish(tester);
      fake.setResultsByMac.clear();
      // Unit 3 timed out and is heard not applied (the retry check is the
      // next discovery call).
      final check = fake.discoverAddresses.length;
      fake.devicesForCall = (call) =>
          call == check ? [_unit(3)] : [for (final j in jobs) _fresh(j)];

      await retry(tester);
      expect(
        [for (final c in fake.setCalls.skip(4)) c.mac],
        [_mac(1), _mac(2), _mac(3)],
      );
      expect(fake.maxSetsInFlight, 1);
    });

    testWidgets('a unit that ever answered code 0 keeps the rescan when its '
        'retry ends in Not found', (tester) async {
      final jobs = [_job(1)];
      final fake = FakeEasyntService()..devicesForCall = (_) => [];
      final popped = await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');
      await retry(tester);
      await tester.tap(_done);
      await tester.pumpAndSettle();
      expect(popped.result!.rescan, isTrue);
    });

    testWidgets('a Response timeout retried into a refusal keeps the rescan', (
      tester,
    ) async {
      final jobs = [_job(1, setUp: true, newName: 'PJ1')];
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [_unit(1, setUp: true)];
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      final popped = await _open(tester, fake, jobs);
      await _finish(tester);
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      await retry(tester);
      expect(_badge(tester, 1), 'Failed');
      await tester.tap(_done);
      await tester.pumpAndSettle();
      expect(popped.result!.rescan, isTrue);
    });

    testWidgets('a 400 ms double click on Stop sends nothing more', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2), _job(3), _job(4)];
      final fake = FakeEasyntService()
        ..setDelay = const Duration(milliseconds: 200)
        ..setResult = _attempt(EasyntSetStatus.rejected, code: '3');
      await _open(tester, fake, jobs);
      // Past the open lock; unit 2 is in flight.
      await tester.pump(const Duration(milliseconds: 600));
      final at = tester.getCenter(_key('bulk-stop'));
      await clickAt(tester, at);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final sentAtStop = fake.setCalls.length;
      expect(_doneEnabled(tester), isTrue);
      expect(_key('bulk-retry'), findsOneWidget);
      // Stop sits at the slot's right edge, inside the area Retry takes over.
      expect(tester.getRect(_key('bulk-retry')).contains(at), isTrue);

      await clickAt(tester, at);
      await tester.pump();
      await _finish(tester);
      expect(fake.setCalls.length, sentAtStop);
    });

    testWidgets('Retry failed ignores a press right after the run ended, '
        'whenever Stop was pressed', (tester) async {
      final jobs = [_job(1)];
      final fake = FakeEasyntService()
        ..setResult = _attempt(EasyntSetStatus.rejected, code: '3');
      await _open(tester, fake, jobs);
      // Stop was never pressed: only the change of the slot locks it.
      await _finish(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await clickAt(tester, tester.getCenter(_key('bulk-retry')));
      await tester.pump();
      await _finish(tester);
      expect(fake.setCalls, hasLength(1));

      await tester.pump(const Duration(milliseconds: 300));
      await clickAt(tester, tester.getCenter(_key('bulk-retry')));
      await tester.pump();
      await _finish(tester);
      expect(fake.setCalls, hasLength(2));
    });
  });

  group('closing', () {
    testWidgets('Done returns the confirmed units and no rescan when all '
        'went through', (tester) async {
      final jobs = [_job(1, newName: 'PJ1'), _job(2, newName: 'PJ2')];
      final popped = await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);
      await tester.tap(_done);
      await tester.pumpAndSettle();

      expect(_dialog, findsNothing);
      expect(popped.done, isTrue);
      expect(
        [for (final d in popped.result!.devices) d.mac],
        [_mac(1), _mac(2)],
      );
      expect([for (final d in popped.result!.devices) d.name], ['PJ1', 'PJ2']);
      expect(popped.result!.rescan, isFalse);
    });

    testWidgets('a unit that may have changed asks for a rescan', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.noAck);
      final popped = await _open(tester, fake, jobs);
      await _finish(tester);
      await tester.tap(_done);
      await tester.pumpAndSettle();

      expect(popped.result!.devices.length, 1);
      expect(popped.result!.rescan, isTrue);
    });

    testWidgets('refused and not found units need no rescan', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.notFound);
      final popped = await _open(tester, fake, jobs);
      await _finish(tester);
      await tester.tap(_done);
      await tester.pumpAndSettle();

      expect(popped.result!.devices, isEmpty);
      expect(popped.result!.rescan, isFalse);
    });

    testWidgets('Escape and the cross do nothing while a SET is in flight', (
      tester,
    ) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      final popped = await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 500));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(_dialog, findsOneWidget);
      expect(popped.done, isFalse);

      await _finish(tester);
      expect(popped.done, isFalse);
    });

    final closers = <String, Future<void> Function(WidgetTester)>{
      'Escape': (t) => t.sendKeyEvent(LogicalKeyboardKey.escape),
      'the cross': (t) async => t.tap(
        find.widgetWithIcon(IconButton, Icons.close),
        kind: PointerDeviceKind.mouse,
      ),
      'Done': (t) async => t.tap(_done, kind: PointerDeviceKind.mouse),
      'the barrier': (t) async {
        final g = await t.startGesture(
          const Offset(5, 5),
          kind: PointerDeviceKind.mouse,
        );
        await g.up();
      },
    };
    for (final entry in closers.entries) {
      testWidgets('${entry.key} during the check ends it and closes with a '
          'rescan', (tester) async {
        final jobs = [_job(1), _job(2)];
        // The first unit is heard, the second never: the round stays open.
        final fake = FakeEasyntService()
          ..holdOpen = true
          ..devicesForCall = (_) => [_fresh(jobs[0])];
        final popped = await _open(tester, fake, jobs);
        await tester.pump(const Duration(milliseconds: 700));
        expect(_header(tester), 'Checking the projectors');
        expect(_badge(tester, 2), 'Checking');
        // The cross is live while only the check runs.
        expect(
          tester
              .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))
              .onPressed,
          isNotNull,
        );

        await entry.value(tester);
        await tester.pumpAndSettle();

        expect(_dialog, findsNothing);
        expect(popped.done, isTrue);
        expect(popped.result!.rescan, isTrue);
        expect(popped.result!.devices, hasLength(1));
        // The round was cancelled and no other one started.
        expect(fake.discoverAddresses, hasLength(1));
        expect(fake.discoverCancelCount, 1);
        expect(fake.setCalls, hasLength(2));
      });
    }

    testWidgets('the unseen row of a check closed on is Not confirmed with the '
        'stopped reason', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = FakeEasyntService()
        ..holdOpen = true
        ..devicesForCall = (_) => [_fresh(jobs[0])];
      final popped = await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(_done, kind: PointerDeviceKind.mouse);
      // One frame: the dialog is still on screen as it pops.
      await tester.pump();
      await tester.pump();
      expect(_badge(tester, 1), 'Configured');
      expect(_badge(tester, 2), 'Not confirmed');
      expect(_tip(tester, 2), contains('checking was stopped'));
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });

    testWidgets('once finished, Escape and the cross close it with the '
        'result', (tester) async {
      final jobs = [_job(1)];
      final popped = await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);
      await tester.pump(const Duration(milliseconds: 500));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(popped.result!.devices.length, 1);

      final again = await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(again.result!.devices.length, 1);
    });
  });

  group('event log', () {
    testWidgets('one entry per unit outcome, with no login or password', (
      tester,
    ) async {
      final jobs = [
        _job(1, newName: 'PJ1'),
        _job(2, newName: 'PJ2', setUp: true),
        _job(3, newName: 'PJ3'),
        _job(4, newName: 'PJ4'),
      ];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      fake.setResultsByMac[_mac(3)] = _attempt(EasyntSetStatus.noAck);
      fake.setErrorsByMac[_mac(4)] = ArgumentError('needs a login');
      await _open(tester, fake, jobs);
      await _finish(tester);

      final events = _container(tester).read(eventLogProvider);
      expect(events, hasLength(4));
      for (final e in events) {
        final text = [
          e.message,
          e.projectorIp,
          e.projectorName,
          e.command,
          e.groupDetail,
        ].join('\n');
        for (final secret in [
          _login,
          _password,
          _currentLogin,
          _currentPassword,
        ]) {
          expect(text, isNot(contains(secret)));
        }
        expect(e.message, contains('PT-FAKE1'));
        expect(e.message, contains('192.168.0.'));
        expect(e.message, contains('B8:20:8E:00:00:0'));
        expect(e.message, contains('rename FAKE01 -> PJ'));
      }
      // Newest first.
      final byMac = {for (final e in events) e.projectorIp!: e};
      expect(byMac['192.168.0.1']!.severity, LogSeverity.success);
      expect(byMac['192.168.0.1']!.message, endsWith('Configured'));
      expect(byMac['192.168.0.2']!.severity, LogSeverity.error);
      expect(byMac['192.168.0.2']!.message, contains('account changed'));
      expect(byMac['192.168.0.3']!.severity, LogSeverity.warning);
      expect(byMac['192.168.0.3']!.message, contains('Response timeout'));
      expect(byMac['192.168.0.4']!.severity, LogSeverity.error);
    });
  });

  group('stable size', () {
    testWidgets('the dialog, the table and Done keep their size and place '
        'through every state', (tester) async {
      final jobs = [_job(1), _job(2), _job(3)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 1);
      fake.setResultsByMac[_mac(3)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);

      final size = tester.getSize(_dialog);
      final done = tester.getRect(_done);
      final card = tester.getRect(_key('bulk-result-card'));
      final header = tester.getTopLeft(_key('bulk-result-header'));
      void same(String state) {
        expect(tester.getSize(_dialog), size, reason: state);
        expect(tester.getRect(_done), done, reason: state);
        expect(tester.getRect(_key('bulk-result-card')), card, reason: state);
        expect(tester.getTopLeft(_key('bulk-result-header')), header);
      }

      same('sending');
      await tester.pump(const Duration(seconds: 3));
      same('checking');
      await _finish(tester);
      // One failed row: Retry failed takes the Stop slot.
      expect(_key('bulk-retry'), findsOneWidget);
      same('finished with a retry');

      // The row cells line up across the states too.
      final badge = tester.getTopLeft(_key('bulk-result-badge-${_mac(1)}')).dx;
      expect(tester.getTopLeft(_key('bulk-result-badge-${_mac(3)}')).dx, badge);
    });

    testWidgets('Retry failed and Stop share one slot, so Done never moves', (
      tester,
    ) async {
      final jobs = [_job(1)];
      final fake = _fakeHearing(jobs)
        ..setDelay = const Duration(seconds: 1)
        ..setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      final stop = tester.getRect(_key('bulk-stop'));
      final done = tester.getRect(_done);
      await _finish(tester);
      final retry = tester.getRect(_key('bulk-retry'));

      expect(tester.getRect(_done), done);
      expect(retry.right, stop.right);
      expect(retry.width, greaterThanOrEqualTo(stop.width));
    });

    testWidgets('both themes at 800 x 600', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        final jobs = [_job(1, newName: 'PJ1'), _job(2, newName: 'PJ2')];
        final fake = _fakeHearing(jobs);
        fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.noAck);
        await _open(
          tester,
          fake,
          jobs,
          theme: theme,
          window: const Size(800, 600),
        );
        await _finish(tester);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(_dialog).height, lessThanOrEqualTo(600));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a long list scrolls inside the card', (tester) async {
      final jobs = [for (var i = 1; i <= 30; i++) _job(i)];
      final fake = _fakeHearing(jobs);
      await _open(tester, fake, jobs, window: const Size(800, 600));
      await _finish(tester);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(_dialog).height, lessThanOrEqualTo(600));
      expect(_header(tester), '30 of 30 succeeded');
    });
  });

  group('QA-060: every ticked unit has a row', () {
    testWidgets('a unit with no change gets a neutral row from the start, no '
        'SET and no log line, and is not counted', (tester) async {
      final jobs = [_noChange(1), _job(2)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      final popped = await _open(tester, fake, jobs);

      expect(_header(tester), 'Configuring 1 of 1');
      expect(_badge(tester, 1), 'No change');
      expect(_badge(tester, 2), 'Sending');
      expect(_tip(tester, 1), isNull);

      await _finish(tester);
      expect([for (final c in fake.setCalls) c.mac], [_mac(2)]);
      expect(_badge(tester, 1), 'No change');
      expect(_badge(tester, 2), 'Configured');
      expect(_header(tester), '1 of 1 succeeded');
      expect(_container(tester).read(eventLogProvider), hasLength(1));
      expect(_key('bulk-retry'), findsNothing);
      expect(find.textContaining('retry'), findsNothing);

      await tester.tap(_done);
      await tester.pumpAndSettle();
      expect(popped.result!.rescan, isFalse);
      expect(popped.result!.devices, hasLength(1));
    });

    testWidgets('No change is not in Retry failed and does not rescan', (
      tester,
    ) async {
      final jobs = [_noChange(1), _job(2)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(2)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      final popped = await _open(tester, fake, jobs);
      await _finish(tester);

      expect(_header(tester), '0 of 1 succeeded');
      expect(find.text('Retry failed (1)'), findsOneWidget);
      expect(find.text('1 needs a retry'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('bulk-retry'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await _finish(tester);
      expect([for (final c in fake.setCalls) c.mac], [_mac(2), _mac(2)]);
      expect(_badge(tester, 1), 'No change');

      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_done);
      await tester.pumpAndSettle();
      expect(popped.result!.rescan, isFalse);
    });
  });

  group('UI-R-70: the Projector cell', () {
    testWidgets('the current name over the model and IP in mono, MAC in its '
        'own column, no IP column', (tester) async {
      final jobs = [_job(1, newName: 'PJ1')];
      await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);

      final cell = _key('bulk-result-projector-${_mac(1)}');
      final name = tester.widget<Text>(
        find.descendant(of: cell, matching: find.text('FAKE01')),
      );
      final body = AppText.of(tester.element(_dialog)).body;
      expect(name.style!.fontWeight, FontWeight.w600);
      expect(name.style!.fontSize, body.fontSize);
      final sub = tester.widget<Text>(
        find.descendant(of: cell, matching: find.text('PT-FAKE1  192.168.0.1')),
      );
      final mono = AppText.of(tester.element(_dialog)).monoSmall;
      expect(sub.style!.fontFamily, mono.fontFamily);
      expect(sub.style!.fontSize, mono.fontSize);
      expect(find.text('PT-FAKE1'), findsNothing);
      expect(find.text('B8:20:8E:00:00:01'), findsOneWidget);
      expect(find.text('IP'), findsNothing);
      expect(find.text('New IP'), findsNothing);
    });

    testWidgets('columns: New name 130, MAC 160, Result 188, rows 44', (
      tester,
    ) async {
      final jobs = [_job(1, newName: 'PJ1')];
      await _open(tester, _fakeHearing(jobs), jobs);
      await _finish(tester);

      final nameX = tester.getTopLeft(find.text('New name')).dx;
      final macX = tester.getTopLeft(find.text('MAC')).dx;
      final resultX = tester.getTopLeft(find.text('Result')).dx;
      expect(macX - nameX, 130);
      expect(resultX - macX, 160);
      final card = tester.getRect(_key('bulk-result-card'));
      expect(card.right - resultX, closeTo(188 - 16, 2));
      // A full MAC in mono fits its cell (160 less the 16 px inset).
      final macWidth = tester.getSize(find.text('B8:20:8E:00:00:01')).width;
      expect(macWidth, lessThanOrEqualTo(160 - 16));
      expect(tester.getSize(_key('bulk-result-row-${_mac(1)}')).height, 44);
    });

    testWidgets('a tooltip with both lines only when something is cut', (
      tester,
    ) async {
      final long = easyntFakeDevice(
        mac: _mac(1),
        model: 'PT-VERYLONGMODEL-NAME-TOO',
        name: 'FAKE01',
        ip: '192.168.0.1',
      );
      final jobs = [
        // A rename gives the New name column, which narrows the Projector one.
        EasyntBulkJob(device: long, newName: 'PJ1', newAccount: _account),
        _job(2, newName: 'PJ2'),
      ];
      await _open(
        tester,
        _fakeHearing(jobs),
        jobs,
        window: const Size(800, 600),
      );
      await _finish(tester);

      CustomTooltip tip(int i) => tester.widget<CustomTooltip>(
        find.descendant(
          of: _key('bulk-result-projector-${_mac(i)}'),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(tip(1).enabled, isTrue);
      expect(tip(1).message, 'FAKE01');
      expect(tip(1).detail, 'PT-VERYLONGMODEL-NAME-TOO  192.168.0.1');
      expect(tip(2).enabled, isFalse);
    });
  });

  group('UI-R-71: Stop answers at once', () {
    testWidgets('the header says it is stopping and the rest is Not sent '
        'while the SET in flight is still out', (tester) async {
      final jobs = [_job(1), _job(2), _job(3)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('bulk-stop'), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(_header(tester), 'Stopping after this projector');
      expect(
        find.descendant(
          of: _key('bulk-result-header'),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(_badge(tester, 1), 'Sending');
      expect(_badge(tester, 2), 'Not sent');
      expect(_badge(tester, 3), 'Not sent');
      expect(fake.setCalls, hasLength(1));

      await _finish(tester);
      expect(_header(tester), '1 of 3 succeeded');
      expect(fake.setCalls, hasLength(1));
    });
  });

  group('UI-R-76: Stop sits next to Done', () {
    testWidgets('at the slot\'s right edge at its own width, so Retry failed '
        'keeps the whole slot', (tester) async {
      final jobs = [_job(1)];
      final fake = _fakeHearing(jobs)
        ..setDelay = const Duration(seconds: 1)
        ..setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.noAck);
      await _open(tester, fake, jobs);
      final stop = tester.getRect(_key('bulk-stop'));
      final done = tester.getRect(_done);
      await _finish(tester);
      final retry = tester.getRect(_key('bulk-retry'));

      expect(stop.right, retry.right);
      expect(stop.width, lessThan(retry.width));
      expect(done.left - stop.right, done.left - retry.right);
      expect(tester.getRect(_done), done);
    });
  });

  group('UI-R-77: a reason has a cue', () {
    testWidgets('an info icon after the badge, and the tooltip on both', (
      tester,
    ) async {
      final jobs = [_job(1, setUp: true), _job(2), _job(3)];
      final fake = _fakeHearing(jobs);
      fake.setResultsByMac[_mac(1)] = _attempt(
        EasyntSetStatus.rejected,
        code: '3',
      );
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.accountNowSetUp);
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(tester.takeException(), isNull);

      Finder icon(int i) => find.descendant(
        of: _key('bulk-result-badge-${_mac(i)}'),
        matching: find.byIcon(Icons.info_outline),
      );
      expect(icon(1), findsOneWidget);
      expect(icon(2), findsOneWidget);
      expect(icon(3), findsNothing);
      final pill1 = tester.getRect(
        find.descendant(
          of: _key('bulk-result-badge-${_mac(1)}'),
          matching: find.byType(StatusPill),
        ),
      );
      expect(tester.getRect(icon(1)).left, greaterThanOrEqualTo(pill1.right));

      const reason = 'Account change not supported by this projector.';
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(icon(1)));
      await tester.pump();
      expect(find.text(reason), findsOneWidget);

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(find.text(reason), findsNothing);

      await mouse.moveTo(
        tester.getCenter(
          find.descendant(
            of: _key('bulk-result-badge-${_mac(1)}'),
            matching: find.text('Failed'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(reason), findsOneWidget);
    });

    testWidgets('every badge with a reason fits its column at 800 x 600', (
      tester,
    ) async {
      final jobs = [
        _job(1, newName: 'PJ1'),
        _job(2, newName: 'PJ2'),
        _job(3, newName: 'PJ3'),
        _job(4, newName: 'PJ4'),
      ];
      final fake = FakeEasyntService()..devicesForCall = (_) => [];
      fake.setResultsByMac[_mac(1)] = _attempt(EasyntSetStatus.accountNowSetUp);
      fake.setResultsByMac[_mac(2)] = _attempt(EasyntSetStatus.noAck);
      fake.setResultsByMac[_mac(3)] = _attempt(EasyntSetStatus.notFound);
      await _open(tester, fake, jobs, window: const Size(800, 600));
      await _finish(tester);

      expect(_badge(tester, 1), 'Has an account now');
      expect(_badge(tester, 2), 'Response timeout');
      expect(_badge(tester, 4), 'Not confirmed');
      expect(tester.takeException(), isNull);

      // Unscaled: no FittedBox in the cell, and the icon ends inside the card.
      final card = tester.getRect(_key('bulk-result-card'));
      for (final i in [1, 2, 3, 4]) {
        final badge = _key('bulk-result-badge-${_mac(i)}');
        expect(
          find.descendant(of: badge, matching: find.byType(FittedBox)),
          findsNothing,
        );
        final icon = find.descendant(
          of: badge,
          matching: find.byIcon(Icons.info_outline),
        );
        expect(tester.getRect(icon).right, lessThan(card.right));
      }
    });
  });

  group('UI-R-78: the end of the run', () {
    testWidgets('the cross is drawn disabled while closing is blocked', (
      tester,
    ) async {
      final jobs = [_job(1)];
      final fake = _fakeHearing(jobs)..setDelay = const Duration(seconds: 2);
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 500));
      final cross = find.widgetWithIcon(IconButton, Icons.close);
      expect(tester.widget<IconButton>(cross).onPressed, isNull);

      await _finish(tester);
      expect(tester.widget<IconButton>(cross).onPressed, isNotNull);
    });

    testWidgets('focus moves to Done when the run ends', (tester) async {
      final jobs = [_job(1), _job(2)];
      final fake = _fakeHearing(jobs);
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(
        tester.widget<FilledButton>(_done).focusNode?.hasPrimaryFocus,
        isTrue,
      );
    });

    testWidgets('Enter presses Done', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final jobs = [_job(1)];
        final popped = await _open(tester, _fakeHearing(jobs), jobs);
        await _finish(tester);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}

/// A unit that is set up with nothing asked of it: no rename, no account.
EasyntBulkJob _noChange(int i) => EasyntBulkJob(
  device: _unit(i, setUp: true),
  currentAccount: const EasyntAccount(
    id: _currentLogin,
    password: _currentPassword,
  ),
);
