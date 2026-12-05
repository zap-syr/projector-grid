import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_network_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_result_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.50';
const _login = 'zq7login';
const _password = 'zq7secret';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

EasyntDevice _unit(
  int i, {
  String ip = '192.168.0.8',
  String model = 'PT-FAKE1',
  String? gateway,
  String? name,
}) => easyntFakeDevice(
  mac: _mac(i),
  model: model,
  name: name ?? 'FAKE$i',
  serial: 'FAKESN00$i',
  ip: ip,
  gateway: gateway,
);

/// The units of board 4: six reset units on 192.168.0.8, then two that have
/// addresses of their own.
List<EasyntDevice> _board() => [
  for (var i = 1; i <= 4; i++) _unit(i, model: 'PT-RQ25KE'),
  for (var i = 5; i <= 6; i++) _unit(i, model: 'PT-RZ34K'),
  _unit(7, model: 'PT-MZ20K', ip: '192.168.0.107'),
  _unit(8, model: 'PT-MZ20K', ip: '192.168.0.32'),
];

/// What the bulk form makes of [devices] with the addresses from [start].
List<EasyntBulkJob> _jobs(
  List<EasyntDevice> devices, {
  String start = '192.168.0.121',
  String gateway = '',
  String pattern = '',
}) => checkEasyntBulk(
  devices: devices,
  pattern: pattern,
  start: '1',
  login: _login,
  password: _password,
  currentLogin: '',
  currentPassword: '',
  network: EasyntBulkNetworkInput(
    startIp: start,
    mask: '255.255.255.0',
    gateway: gateway,
  ),
  networkContext: EasyntBulkNetworkContext(
    interfaceAddress: _iface,
    foundUnits: devices,
  ),
).jobs;

/// What a unit shows once its job went through.
EasyntDevice _fresh(EasyntBulkJob job, {String? gateway}) {
  final net = job.network;
  return easyntFakeDevice(
    mac: job.device.mac,
    model: job.device.model,
    name: job.newName ?? job.device.name,
    serial: job.device.serial,
    ip: net?.ip ?? job.device.ipAddress,
    mask: net?.mask ?? '255.255.255.0',
    gateway: gateway ?? (net != null && !job.gatewayKept ? net.gateway : null),
    status: EasyntAccountStatus.setUp,
  );
}

/// A unit that still shows what it had.
EasyntDevice _old(EasyntBulkJob job) => easyntFakeDevice(
  mac: job.device.mac,
  model: job.device.model,
  name: job.device.name,
  serial: job.device.serial,
  ip: job.device.ipAddress,
  gateway: job.device.gateway,
  status: EasyntAccountStatus.setUp,
);

Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeEasyntService fake,
  List<EasyntBulkJob> jobs, {
  List<EasyntDevice>? found,
  List<ProjectorNode> cards = const [],
  ThemeData? theme,
  Size window = const Size(1280, 720),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => EasyntBulkResultDialog.show(
                context,
                jobs: jobs,
                interfaceAddress: _iface,
                foundUnits: found ?? [for (final j in jobs) j.device],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold)),
  );
  if (cards.isNotEmpty) {
    container.read(workspaceProvider.notifier).setNodes(cards);
  }
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: a running dialog never settles (spinners).
  await tester.pump();
  await tester.pump();
  return container;
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _dialog => _key('easynt-bulk-result-dialog');
Finder get _cardLine => _key('bulk-result-card-line');

/// Pumps until nothing is running: Stop is gone (the check may take 12 s of
/// the fake clock).
Future<void> _finish(WidgetTester tester) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (_key('bulk-stop').evaluate().isEmpty) break;
  }
  await tester.pump();
}

/// Presses Retry failed once the double-click lock of the end of the run has
/// run out (a press inside it is ignored), and lets that run end.
Future<void> _retry(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(_key('bulk-retry'));
  await _finish(tester);
}

/// Ends the test with the dialog gone, so no timer outlives it.
Future<void> _end(WidgetTester tester) => tester.pumpWidget(const SizedBox());

String _cardText(WidgetTester tester) {
  final text = find.descendant(
    of: _cardLine,
    matching: find.byKey(const ValueKey('bulk-result-card-text')),
  );
  return text.evaluate().isEmpty ? '' : tester.widget<Text>(text).data!;
}

Color? _ipColor(WidgetTester tester, int i) => tester
    .widget<Text>(
      find.descendant(
        of: _key('bulk-result-ip-${_mac(i)}'),
        matching: find.byType(Text),
      ),
    )
    .style
    ?.color;

String _ipText(WidgetTester tester, int i) => tester
    .widget<Text>(
      find.descendant(
        of: _key('bulk-result-ip-${_mac(i)}'),
        matching: find.byType(Text),
      ),
    )
    .data!;

/// The reason a row's pill gives in its tooltip.
String? _reason(WidgetTester tester, int i) => tester
    .widget<CustomTooltip>(
      find
          .descendant(
            of: _key('bulk-result-badge-${_mac(i)}'),
            matching: find.byType(CustomTooltip),
          )
          .first,
    )
    .message;

String _badge(WidgetTester tester, int i) => tester
    .widget<Text>(
      find.descendant(
        of: _key('bulk-result-badge-${_mac(i)}'),
        matching: find.byType(Text),
      ),
    )
    .data!;

List<LogEvent> _log(ProviderContainer c) => c.read(eventLogProvider);

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  /// The run of board 4: the project has cards at .8, .107 and .32, unit 6
  /// answered OK and is never seen at its new address.
  Future<ProviderContainer> board(
    WidgetTester tester, {
    Size window = const Size(1280, 720),
    ThemeData? theme,
  }) async {
    final devices = _board();
    final jobs = _jobs(devices);
    final fake = FakeEasyntService()
      ..setDelay = const Duration(seconds: 1)
      ..devicesForCall = (_) => [
        for (final j in jobs)
          if (j.device.mac != _mac(6)) _fresh(j),
      ];
    final c = await _open(
      tester,
      fake,
      jobs,
      cards: [
        node('a', ip: '192.168.0.8'),
        node('b', ip: '192.168.0.107'),
        node('c', ip: '192.168.0.32'),
      ],
      window: window,
      theme: theme,
    );
    await _finish(tester);
    return c;
  }

  group('the New IP column', () {
    testWidgets('shows each unit\'s new address next to the one it had', (
      tester,
    ) async {
      await board(tester);
      expect(find.text('New IP'), findsOneWidget);
      for (var i = 1; i <= 8; i++) {
        expect(_ipText(tester, i), '192.168.0.${120 + i}');
      }
      // The Projector cell keeps the address the unit had.
      expect(find.textContaining('PT-RQ25KE  192.168.0.8'), findsWidgets);
      expect(find.textContaining('PT-MZ20K  192.168.0.107'), findsOneWidget);
      // The names were kept: no New name column.
      expect(find.text('New name'), findsNothing);
      await _end(tester);
    });

    testWidgets('is dim until the unit\'s own reply shows the address', (
      tester,
    ) async {
      final devices = [_unit(1), _unit(2)];
      final jobs = _jobs(devices);
      final fake = FakeEasyntService()
        ..setDelay = const Duration(seconds: 2)
        ..holdOpen = true
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(seconds: 1));
      final t = AppText.of(tester.element(_dialog));
      expect(_ipColor(tester, 1), t.tertiary);
      expect(_ipColor(tester, 2), t.tertiary);
      await fake.finishDiscovery();
      await _finish(tester);
      await fake.finishDiscovery();
      await _finish(tester);
      expect(_ipColor(tester, 1), t.primary);
      expect(_ipColor(tester, 2), t.primary);
      await _end(tester);
    });

    testWidgets('a unit that was not seen at its address stays dim and says '
        'where it was looked for', (tester) async {
      await board(tester);
      final t = AppText.of(tester.element(_dialog));
      expect(_badge(tester, 6), 'Not confirmed');
      expect(_ipColor(tester, 6), t.tertiary);
      expect(_ipColor(tester, 5), t.primary);
      expect(
        _reason(tester, 6),
        'Not found at 192.168.0.126 after the change.',
      );
      await _end(tester);
    });

    testWidgets('a unit whose address does not change shows it, settled', (
      tester,
    ) async {
      final devices = [_unit(1, ip: '192.168.0.121'), _unit(2)];
      final jobs = _jobs(devices);
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await tester.pump();
      final t = AppText.of(tester.element(_dialog));
      expect(_ipText(tester, 1), '192.168.0.121');
      expect(_ipColor(tester, 1), t.primary);
      await _finish(tester);
      await _end(tester);
    });

    testWidgets('no New IP column when no address was assigned', (
      tester,
    ) async {
      final job = EasyntBulkJob(
        device: _unit(1),
        newAccount: const EasyntAccount(id: _login, password: _password),
      );
      final fake = FakeEasyntService()..devicesForCall = (_) => [_fresh(job)];
      await _open(tester, fake, [job]);
      await _finish(tester);
      expect(find.text('New IP'), findsNothing);
      expect(_cardLine, findsNothing);
      await _end(tester);
    });
  });

  group('the SETs', () {
    testWidgets('one unit at a time, the address and mask in each, the '
        'gateway left to the unit', (tester) async {
      final devices = [
        _unit(1, gateway: '192.168.0.1'),
        _unit(2, gateway: '192.168.0.1'),
      ];
      final jobs = _jobs(devices);
      final fake = FakeEasyntService()
        ..setDelay = const Duration(milliseconds: 200)
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(fake.maxSetsInFlight, 1);
      expect(fake.setCalls.map((c) => c.newIp), [
        '192.168.0.121',
        '192.168.0.122',
      ]);
      expect(fake.setCalls.map((c) => c.newSubnet).toSet(), {'255.255.255.0'});
      expect(fake.setCalls.map((c) => c.newGateway).toSet(), {null});
      expect(fake.setCalls.map((c) => c.dhcp).toSet(), {false});
      expect(fake.setCalls.every((c) => c.newDns1 == null), isTrue);
      expect(fake.setCalls.every((c) => c.newDns2 == null), isTrue);
      await _end(tester);
    });

    testWidgets('a typed gateway goes to every unit', (tester) async {
      final jobs = _jobs([_unit(1), _unit(2)], gateway: '192.168.0.254');
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(fake.setCalls.map((c) => c.newGateway).toSet(), {'192.168.0.254'});
      await _end(tester);
    });
  });

  group('project cards follow the units, in one undo step', () {
    testWidgets('board 4: two cards follow, one stays, the line says so', (
      tester,
    ) async {
      final c = await board(tester);
      final ips = c.read(workspaceProvider).map((n) => n.ipAddress).toList();
      expect(ips, ['192.168.0.8', '192.168.0.127', '192.168.0.128']);
      expect(
        _cardText(tester),
        '2 project cards updated. 1 card not updated: several projectors used '
        '192.168.0.8',
      );
      expect(find.text('7 of 8 succeeded'), findsOneWidget);
      await _end(tester);
    });

    testWidgets('all the moves of a run are one undo step', (tester) async {
      final c = await board(tester);
      final ws = c.read(workspaceProvider.notifier);
      expect(ws.canUndo, isTrue);
      ws.undo();
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.8',
        '192.168.0.107',
        '192.168.0.32',
      ]);
      // One step: nothing is left to undo, and redo brings both back.
      expect(ws.canUndo, isFalse);
      ws.redo();
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.8',
        '192.168.0.127',
        '192.168.0.128',
      ]);
      await _end(tester);
    });

    testWidgets('the event log says which unit moved from what to what, and '
        'whether its card followed', (tester) async {
      final c = await board(tester);
      final lines = _log(c).map((e) => e.message).toList();
      expect(
        lines,
        contains(
          'Projector Network Setup: PT-MZ20K IP changed from 192.168.0.107 to '
          '192.168.0.127, project card updated',
        ),
      );
      expect(
        lines,
        contains(
          'Projector Network Setup: PT-MZ20K IP changed from 192.168.0.32 to '
          '192.168.0.128, project card updated',
        ),
      );
      // The six that shared .8: the card stayed, and why.
      expect(
        lines.where(
          (l) =>
              l.contains('IP changed from 192.168.0.8 to') &&
              l.endsWith(
                'project card not updated: several projectors used '
                '192.168.0.8',
              ),
        ),
        hasLength(5),
      );
      // A unit not seen at its address moves no card and logs no IP change.
      expect(lines.any((l) => l.contains('to 192.168.0.126')), isFalse);
      await _end(tester);
    });

    testWidgets('the Configure lines name the unit, its address and MAC, the '
        'new address, the mask and the gateway, and never the login', (
      tester,
    ) async {
      final c = await board(tester);
      final configure = _log(c)
          .where((e) => e.message.startsWith('Configure '))
          .toList();
      expect(configure, hasLength(8));
      final first = configure.firstWhere(
        (e) => e.message.contains('B8:20:8E:00:00:01'),
      );
      expect(
        first.message,
        'Configure PT-RQ25KE (192.168.0.8, B8:20:8E:00:00:01): '
        'account set, IP 192.168.0.8 -> 192.168.0.121, mask 255.255.255.0, '
        'gateway kept (none): Configured',
      );
      expect(first.severity, LogSeverity.success);
      // The unit that was not confirmed is a warning that says why.
      final sixth = configure.firstWhere(
        (e) => e.message.contains('B8:20:8E:00:00:06'),
      );
      expect(sixth.severity, LogSeverity.warning);
      expect(
        sixth.message,
        endsWith('Not confirmed: Not found at 192.168.0.126 after the change.'),
      );
      for (final e in _log(c)) {
        expect(e.message, isNot(contains(_login)));
        expect(e.message, isNot(contains(_password)));
      }
      await _end(tester);
    });

    testWidgets('a typed gateway is logged as set', (tester) async {
      final jobs = _jobs([_unit(1)], gateway: '192.168.0.254');
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      final c = await _open(tester, fake, jobs);
      await _finish(tester);
      expect(
        _log(c).map((e) => e.message),
        contains(
          'Configure PT-FAKE1 (192.168.0.8, B8:20:8E:00:00:01): '
          'account set, IP 192.168.0.8 -> 192.168.0.121, mask 255.255.255.0, '
          'gateway 192.168.0.254: Configured',
        ),
      );
      await _end(tester);
    });

    testWidgets('a card is never moved onto an address another card has', (
      tester,
    ) async {
      final devices = [_unit(1, ip: '192.168.0.50')];
      final jobs = _jobs(devices, start: '192.168.0.51');
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      final c = await _open(
        tester,
        fake,
        jobs,
        cards: [
          node('a', ip: '192.168.0.50'),
          node('b', ip: '192.168.0.51'),
        ],
      );
      await _finish(tester);
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.50',
        '192.168.0.51',
      ]);
      expect(
        _cardText(tester),
        '1 card not updated: 192.168.0.51 is already in the project',
      );
      expect(
        _log(c).map((e) => e.message),
        contains(
          'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.50 to '
          '192.168.0.51, project card not updated: 192.168.0.51 is already in '
          'the project',
        ),
      );
      expect(c.read(workspaceProvider.notifier).canUndo, isFalse);
      await _end(tester);
    });

    testWidgets('the line is one line, empty when no card was at any '
        'address that changed', (tester) async {
      final jobs = _jobs([_unit(1)]);
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_cardLine, findsOneWidget);
      expect(_cardText(tester), isEmpty);
      expect(tester.getSize(_cardLine).height, 18);
      await _end(tester);
    });

    testWidgets('a card follows a unit that is seen only after a retry, in '
        'a second undo step', (tester) async {
      final devices = [
        _unit(1, ip: '192.168.0.50'),
        _unit(2, ip: '192.168.0.60'),
      ];
      final jobs = _jobs(devices, start: '192.168.0.71');
      var call = 0;
      final fake = FakeEasyntService()
        ..devicesForCall = (_) {
          call++;
          // The first pass never hears unit 2.
          return [
            for (final j in jobs)
              if (call >= 5 || j.device.mac != _mac(2)) _fresh(j),
          ];
        };
      final c = await _open(
        tester,
        fake,
        jobs,
        cards: [
          node('a', ip: '192.168.0.50'),
          node('b', ip: '192.168.0.60'),
        ],
      );
      await _finish(tester);
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.71',
        '192.168.0.60',
      ]);
      await _retry(tester);
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.71',
        '192.168.0.72',
      ]);
      final ws = c.read(workspaceProvider.notifier);
      ws.undo();
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.71',
        '192.168.0.60',
      ]);
      ws.undo();
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.50',
        '192.168.0.60',
      ]);
      await _end(tester);
    });
  });

  group('A2: only the unit\'s own reply confirms an address', () {
    testWidgets('a reply from the old state is not a confirmation, the unit '
        'is asked again', (tester) async {
      final jobs = _jobs([_unit(1)]);
      var call = 0;
      final fake = FakeEasyntService()
        ..devicesForCall = (_) {
          call++;
          return [call <= 3 ? _old(jobs.single) : _fresh(jobs.single)];
        };
      final c = await _open(
        tester,
        fake,
        jobs,
        cards: [node('a', ip: '192.168.0.8')],
      );
      await _finish(tester);
      expect(_badge(tester, 1), 'Configured');
      // Three stale answers, then the new one.
      expect(fake.discoverAddresses, hasLength(4));
      expect(c.read(workspaceProvider).single.ipAddress, '192.168.0.121');
      await _end(tester);
    });

    testWidgets('a unit that never leaves its old state is not confirmed at '
        'the deadline, and no card moves', (tester) async {
      final jobs = _jobs([_unit(1)]);
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [_old(jobs.single)];
      final c = await _open(
        tester,
        fake,
        jobs,
        cards: [node('a', ip: '192.168.0.8')],
      );
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');
      expect(
        _reason(tester, 1),
        'Not found at 192.168.0.121 after the change.',
      );
      expect(c.read(workspaceProvider).single.ipAddress, '192.168.0.8');
      // It asked for the 12 s window, not for a count of replies.
      expect(fake.discoverAddresses.length, greaterThan(4));
      final lines = _log(c).map((e) => e.message).toList();
      expect(lines.single, contains('Not confirmed'));
      expect(_log(c).single.severity, LogSeverity.warning);
      expect(lines.any((l) => l.contains('IP changed')), isFalse);
      await _end(tester);
    });

    testWidgets('a unit at its new address with another gateway counts as '
        'moved, and says what it does not show', (tester) async {
      final jobs = _jobs([_unit(1)], gateway: '192.168.0.254');
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [_fresh(jobs.single, gateway: '192.168.0.1')];
      final c = await _open(
        tester,
        fake,
        jobs,
        cards: [node('a', ip: '192.168.0.8')],
      );
      await _finish(tester);
      expect(_badge(tester, 1), 'Not confirmed');
      expect(
        _reason(tester, 1),
        'At the new address. Gateway or DNS not shown as set.',
      );
      // The unit is certainly at the new address: its card follows.
      expect(c.read(workspaceProvider).single.ipAddress, '192.168.0.121');
      final change = _log(c)
          .firstWhere((e) => e.message.contains('IP changed'));
      expect(change.severity, LogSeverity.warning);
      expect(change.message, endsWith('gateway or DNS not shown as set'));
      await _end(tester);
    });

    testWidgets('Retry failed writes again only a unit that shows the old '
        'state', (tester) async {
      final jobs = _jobs([_unit(1), _unit(2)]);
      var phase = 0;
      final fake = FakeEasyntService()
        ..devicesForCall = (_) => [
          // Unit 2 is not heard in the first pass; on the retry check it
          // answers with its old state.
          if (phase == 0 || phase == 2) _fresh(jobs.first),
          if (phase == 2) _old(jobs.last),
        ];
      await _open(tester, fake, jobs);
      await _finish(tester);
      expect(_badge(tester, 2), 'Not confirmed');
      expect(fake.setCalls, hasLength(2));
      phase = 2;
      await _retry(tester);
      // Written again: its reply clearly showed the old address.
      expect(fake.setCalls, hasLength(3));
      expect(fake.setCalls.last.mac, _mac(2));
      await _end(tester);
    });
  });

  group('the dialog frame', () {
    testWidgets('keeps the review\'s size with the addresses on', (
      tester,
    ) async {
      await board(tester);
      // The review's frame: 960 wide, and the window's height less the
      // dialog's own margin.
      expect(tester.getSize(_dialog), const Size(960, 672));
      await _end(tester);
    });

    testWidgets('the card line and the note keep their rects through the '
        'run', (tester) async {
      final devices = [_unit(1), _unit(2)];
      final jobs = _jobs(devices);
      final fake = FakeEasyntService()
        ..setDelay = const Duration(seconds: 1)
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 300));
      final note = find.text(
        'Each result is confirmed by a fresh broadcast discovery, '
        'matched by MAC address.',
      );
      final running = (tester.getRect(_cardLine), tester.getRect(note));
      expect(
        _cardText(tester),
        'Project cards follow each projector once it is confirmed',
      );
      await _finish(tester);
      expect((tester.getRect(_cardLine), tester.getRect(note)), running);
      expect(tester.getSize(_dialog).height, 672);
      await _end(tester);
    });

    testWidgets('the footer keeps Done where it is', (tester) async {
      final jobs = _jobs([_unit(1), _unit(2)]);
      final fake = FakeEasyntService()
        ..setDelay = const Duration(seconds: 1)
        ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
      await _open(tester, fake, jobs);
      await tester.pump(const Duration(milliseconds: 300));
      final done = tester.getRect(_key('bulk-done'));
      await _finish(tester);
      expect(tester.getRect(_key('bulk-done')), done);
      await _end(tester);
    });

    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('the New IP column holds the widest address at '
          '${window.width.toInt()} x ${window.height.toInt()}, with a '
          'rename too', (tester) async {
        final devices = [
          for (var i = 1; i <= 3; i++)
            _unit(
              i,
              ip: '192.168.100.${200 + i}',
              model: 'PT-RQ25KE',
              name: 'StageLeftUpper$i',
            ),
        ];
        final jobs = _jobs(devices, start: '192.168.100.101', pattern: 'PJ{n}');
        final fake = FakeEasyntService()
          ..devicesForCall = (_) => [for (final j in jobs) _fresh(j)];
        await _open(tester, fake, jobs, window: window);
        await _finish(tester);
        final cell = tester.getRect(_key('bulk-result-ip-${_mac(1)}'));
        final text = tester.getRect(
          find.descendant(
            of: _key('bulk-result-ip-${_mac(1)}'),
            matching: find.byType(Text),
          ),
        );
        // Whole: the text is inside its cell and no tooltip is on.
        expect(text.right, lessThanOrEqualTo(cell.right));
        for (final e
            in find
                .descendant(
                  of: _key('bulk-result-ip-${_mac(1)}'),
                  matching: find.byType(CustomTooltip),
                )
                .evaluate()) {
          expect((e.widget as CustomTooltip).enabled, isFalse);
        }
        // The widest address (192.168.100.201, 15 characters) is 122 px; the
        // column is 150 with its 16 px padding.
        expect(text.width.roundToDouble(), 122);
        expect(cell.width, lessThanOrEqualTo(150 - 16));
        // The Projector cell keeps room for the name.
        expect(
          tester.getSize(_key('bulk-result-projector-${_mac(1)}')).width,
          greaterThan(60),
        );
        await _end(tester);
      });
    }

    testWidgets('both themes build the result with a retry and a card line', (
      tester,
    ) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        await board(tester, theme: theme, window: const Size(800, 600));
        expect(tester.takeException(), isNull);
        await _end(tester);
      }
    });
  });
}
