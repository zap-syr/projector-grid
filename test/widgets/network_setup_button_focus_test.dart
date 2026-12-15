import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_result_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.5';
const _ethernet = (name: 'Ethernet', address: _iface);

const _login = 'zq7login';
const _password = 'zq7secret';
const _account = EasyntAccount(id: _login, password: _password);

String _mac(int i) =>
    'B8208E0000${i.toRadixString(16).toUpperCase().padLeft(2, '0')}';

EasyntDevice _unit(
  int i, {
  EasyntAccountStatus status = EasyntAccountStatus.notSetUp,
}) => easyntFakeDevice(
  mac: _mac(i),
  name: 'SCREEN$i',
  serial: 'FAKESN${i.toString().padLeft(4, '0')}',
  ip: '192.168.0.${20 + i}',
  status: status,
);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _open(
  WidgetTester tester, {
  required Widget Function(BuildContext) opener,
  required FakeEasyntService fake,
  Size window = const Size(1600, 1000),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        deviceSetupAccountProvider.overrideWithValue(fakeDeviceSetupAccount),
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: Builder(builder: opener)),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Widget _openButton(Future<void> Function(BuildContext) onOpen) => Builder(
  builder: (context) =>
      TextButton(onPressed: () => onOpen(context), child: const Text('open')),
);

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('Configure projector', () {
    Future<FakeEasyntService> openConfigure(
      WidgetTester tester, {
      FakeEasyntService? fake,
    }) async {
      final service = fake ?? FakeEasyntService();
      await _open(
        tester,
        fake: service,
        opener: (_) => _openButton(
          (context) => EasyntConfigureDialog.show(
            context,
            device: _unit(1),
            interfaceAddress: _iface,
            foundUnits: const [],
          ),
        ),
      );
      return service;
    }

    testWidgets('Cancel wears the pill ring, a click on it none', (
      tester,
    ) async {
      await openConfigure(tester);
      await expectRingedButton(
        tester,
        _key('configure-cancel'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);

    testWidgets('Configure wears the ring once it can send and presses once', (
      tester,
    ) async {
      final fake = await openConfigure(tester);
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await expectRingedButton(
        tester,
        _key('configure-submit'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(fake.setCalls, hasLength(1));
    }, variant: windows);

    testWidgets('Close wears the ring once the result is in', (tester) async {
      await openConfigure(tester, fake: FakeEasyntService(devices: []));
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await tester.tap(_key('configure-submit'));
      await tester.pumpAndSettle();
      expect(_key('configure-close'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      await expectRingedButton(
        tester,
        _key('configure-close'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);

    testWidgets('Show password is a 24 px circle, its ring inside the field', (
      tester,
    ) async {
      await openConfigure(tester);
      final reveal = find.ancestor(
        of: find.byTooltip('Show password'),
        matching: find.byType(IconButton),
      );
      await expectRingedButton(
        tester,
        reveal,
        radius: 12,
        face: const Size(24, 24),
        stationary: false,
      );
      final field = find.ancestor(
        of: reveal,
        matching: find.byType(InputDecorator),
      );
      expect(tester.getSize(field.first).height, 40);
      // 4 px inside the field's border on every side: the ring is 32 px.
      expectRingInside(tester, reveal, field);
      expect(
        tester.getRect(reveal).inflate(4).top - tester.getRect(field.first).top,
        4,
      );
    }, variant: windows);
  });

  group('the bulk result', () {
    EasyntBulkJob job(int i) =>
        EasyntBulkJob(device: _unit(i), newAccount: _account);

    EasyntDevice fresh(int i) => easyntFakeDevice(
      mac: _mac(i),
      name: 'SCREEN$i',
      serial: 'FAKESN${i.toString().padLeft(4, '0')}',
      ip: '192.168.0.${20 + i}',
      status: EasyntAccountStatus.setUp,
    );

    Future<FakeEasyntService> openResult(
      WidgetTester tester,
      FakeEasyntService fake,
      List<EasyntBulkJob> jobs,
    ) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [easyntServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: _openButton(
                (context) => EasyntBulkResultDialog.show(
                  context,
                  jobs: jobs,
                  interfaceAddress: _iface,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // A running dialog never settles (spinners).
      await tester.pump();
      await tester.pump();
      return fake;
    }

    Future<void> finish(WidgetTester tester) async {
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (_key('bulk-stop').evaluate().isEmpty) break;
      }
      await tester.pump();
    }

    testWidgets('Stop wears the ring while the units are sent', (tester) async {
      final jobs = [job(1), job(2)];
      final fake = FakeEasyntService()
        ..devicesForCall = ((_) => [fresh(1), fresh(2)])
        ..setDelay = const Duration(seconds: 30);
      await openResult(tester, fake, jobs);
      await expectRingedButton(
        tester,
        _key('bulk-stop'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      // Leave the held sends for the test's end.
      await tester.pump(const Duration(seconds: 40));
      await finish(tester);
    }, variant: windows);

    testWidgets('Retry failed and Done wear the ring', (tester) async {
      final jobs = [job(1), job(2)];
      final fake = FakeEasyntService()
        ..devicesForCall = ((_) => [fresh(1), fresh(2)]);
      fake.setResultsByMac[_mac(2)] = const EasyntSetAttempt(
        status: EasyntSetStatus.notFound,
      );
      await openResult(tester, fake, jobs);
      await finish(tester);
      expect(find.text('Retry failed (1)'), findsOneWidget);
      await expectRingedButton(
        tester,
        _key('bulk-retry'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await expectRingedButton(
        tester,
        _key('bulk-done'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);
  });

  group('the bulk configure form', () {
    Future<void> openBulk(WidgetTester tester) => _open(
      tester,
      fake: FakeEasyntService(),
      opener: (_) => _openButton(
        (context) => EasyntBulkConfigureDialog.run(
          context,
          devices: [_unit(1), _unit(2)],
          interfaceAddress: _iface,
        ),
      ),
    );

    testWidgets('Cancel and Review wear the pill ring', (tester) async {
      await openBulk(tester);
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await expectRingedButton(
        tester,
        _key('bulk-cancel'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await expectRingedButton(
        tester,
        _key('bulk-review'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);

    testWidgets('Back and Configure on the review step wear the ring', (
      tester,
    ) async {
      await openBulk(tester);
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await expectRingedButton(
        tester,
        _key('bulk-back'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await expectRingedButton(
        tester,
        _key('bulk-submit'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);
  });

  group('the network setup table', () {
    Future<void> openSetup(
      WidgetTester tester,
      List<EasyntDevice> devices,
    ) async {
      await _open(
        tester,
        fake: FakeEasyntService(devices: devices),
        opener: (_) => _openButton(
          (context) => showDialog<void>(
            context: context,
            builder: (_) => ProjectorNetworkSetupDialog(
              loadInterfaces: () async => [_ethernet],
            ),
          ),
        ),
      );
    }

    testWidgets('Scan again is a 40 px pill and keeps its rect', (
      tester,
    ) async {
      await openSetup(tester, [_unit(1)]);
      await expectRingedButton(
        tester,
        _key('network-setup-scan'),
        radius: 20,
        height: 40,
      );
    }, variant: windows);

    testWidgets('the not set up chip wears a 28 px pill ring', (tester) async {
      await openSetup(tester, [_unit(1), _unit(2)]);
      final chip = _key('network-not-set-up-chip');
      expect(chip, findsOneWidget);
      expect(await tabOnto(tester, chip), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      final ring = shownFocusRing(tester, chip);
      expect(ring, isNotNull);
      expect(shownRingCount(tester), 1);
      expect(ring!.outside, isTrue);
      expect(ring.distance, 2);
      expect(ring.radius, 14);
      expect(tester.getSize(find.byWidget(ring)), tester.getSize(chip));
      expect(tester.getSize(chip).height, 28);
      expect(clipCuttingRing(tester, chip), isNull);
      final ink = tester.widget<InkWell>(
        find.descendant(of: chip, matching: find.byType(InkWell)),
      );
      expect(ink.focusColor, Colors.transparent, reason: 'no Material tint');
      await expectRingHidesOnPress(tester, chip);
    }, variant: windows);

    testWidgets('a unit row edit button is a 22 px circle', (tester) async {
      await openSetup(tester, [_unit(1), _unit(2)]);
      await expectRingedButton(
        tester,
        _key('network-edit-${_mac(1)}'),
        radius: 11,
        face: const Size(22, 22),
        stationary: false,
        // A press on the row's button hands the focus to the row.
        focusSurvivesPress: false,
      );
    }, variant: windows);
  });

  group('the add dialog', () {
    Future<void> openAdd(WidgetTester tester) async {
      final units = [
        for (var i = 1; i <= 3; i++)
          _unit(i, status: EasyntAccountStatus.setUp),
      ];
      await _open(
        tester,
        fake: FakeEasyntService(devices: units),
        opener: (_) => _openButton(
          (context) => showDialog<void>(
            context: context,
            builder: (_) => ProjectorNetworkSetupDialog(
              loadInterfaces: () async => [_ethernet],
            ),
          ),
        ),
      );
      for (final i in [1, 2]) {
        await tester.tap(
          find.descendant(
            of: _key('network-row-${_mac(i)}'),
            matching: find.byType(Checkbox),
          ),
        );
        await tester.pump();
      }
      await tester.tap(_key('network-add-selected'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('Cancel and Add to project wear the pill ring', (tester) async {
      await openAdd(tester);
      await expectRingedButton(
        tester,
        _key('add-cancel'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
      await expectRingedButton(
        tester,
        _key('add-primary'),
        radius: RingFocus.buttonRadius,
        height: 32,
      );
    }, variant: windows);

    testWidgets('the pencil is a 22 px circle; the own login buttons ring', (
      tester,
    ) async {
      await openAdd(tester);
      await expectRingedButton(
        tester,
        _key('add-edit-${_mac(1)}'),
        radius: 11,
        face: const Size(22, 22),
        stationary: false,
      );
      await tester.tap(_key('add-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      for (final key in ['add-own-revert', 'add-own-cancel', 'add-own-use']) {
        await expectRingedButton(
          tester,
          _key(key),
          radius: RingFocus.buttonRadius,
          height: 32,
          stationary: false,
        );
      }
      // As the dialogs' footers: 8 px between Cancel and Use, so the two
      // rings keep their air.
      expect(
        tester.getRect(_key('add-own-use')).left -
            tester.getRect(_key('add-own-cancel')).right,
        8,
      );
    }, variant: windows);
  });
}
