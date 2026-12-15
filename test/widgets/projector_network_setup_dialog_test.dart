import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/skeleton.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/network_setup_columns.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');
const _wifi = (name: 'Wi-Fi', address: '10.0.4.9');

/// Three not-set-up units on the chosen network, two of them sharing an IP.
List<EasyntDevice> _units() => [
  easyntFakeDevice(
    mac: 'B8208E0000F3',
    name: 'FAKE02',
    serial: 'FAKESN0002',
    ip: '192.168.0.250',
  ),
  easyntFakeDevice(
    mac: 'B8208E0000F2',
    name: 'FAKE01',
    serial: 'FAKESN0001',
    ip: '192.168.0.9',
  ),
  easyntFakeDevice(
    mac: 'B8208E0000F4',
    name: 'FAKE03',
    serial: 'FAKESN0003',
    ip: '192.168.0.10',
    status: EasyntAccountStatus.setUp,
  ),
];

Future<void> _open(
  WidgetTester tester,
  FakeEasyntService fake, {
  Size window = const Size(1600, 1000),
  ThemeData? theme,
  Future<List<NetInterface>> Function()? loader,

  /// False builds the app the way a build without the device setup values
  /// is: the account is missing.
  bool setupAccount = true,
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // A test that opens the dialog twice starts from a clean tree.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        deviceSetupAccountProvider.overrideWithValue(
          setupAccount ? fakeDeviceSetupAccount : null,
        ),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ProjectorNetworkSetupDialog(
                  loadInterfaces: loader ?? () async => [_ethernet],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: a running scan never settles (spinner, countdown).
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder _row(String mac) => _key('network-row-$mac');
Finder _checkbox(String mac) =>
    find.descendant(of: _row(mac), matching: find.byType(Checkbox));
Finder get _footer => find.byType(DialogFooter);

bool _checked(WidgetTester tester, String mac) =>
    tester.widget<Checkbox>(_checkbox(mac)).value ?? false;

bool _enabled(WidgetTester tester, Finder checkbox) =>
    tester.widget<Checkbox>(checkbox).onChanged != null;

Finder _footerText(String text) =>
    find.descendant(of: _footer, matching: find.text(text, findRichText: true));

String _scanLabel(WidgetTester tester) {
  final button = find.descendant(
    of: _key('network-setup-scan'),
    matching: find.byType(Text),
  );
  // The widest label sits invisibly under the real one: the visible one is
  // the Text that is not hidden.
  final visible = [
    for (final e in button.evaluate())
      if (!_isHidden(e)) (e.widget as Text).data,
  ];
  return visible.single!;
}

bool _isHidden(Element e) {
  var hidden = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Visibility && !w.visible) hidden = true;
    return !hidden;
  });
  return hidden;
}

Future<void> _hover(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump();
}

void main() {
  final configDir = useTempConfigDir();

  setUpAll(loadAppFonts);

  group('remembered interface', () {
    File settingsFile() =>
        File('${configDir().path}${Platform.pathSeparator}app_settings.json');

    void remember(String address) => settingsFile().writeAsStringSync(
      jsonEncode({'networkSetupInterface': address}),
    );

    String? stored() {
      if (!settingsFile().existsSync()) return null;
      final json = jsonDecode(settingsFile().readAsStringSync()) as Map;
      return json['networkSetupInterface'] as String?;
    }

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(ProjectorNetworkSetupDialog)),
        );

    Future<void> pickWifi(WidgetTester tester) async {
      await tester.tap(_key('network-setup-network'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Wi-Fi').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('opens and scans on the remembered interface', (tester) async {
      remember(_wifi.address);
      final fake = FakeEasyntService(devices: _units(), holdOpen: true);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);

      expect(fake.discoverAddresses, ['10.0.4.9']);
      expect(find.text('broadcast on 10.0.4.9'), findsOneWidget);
      expect(stored(), '10.0.4.9');
    });

    testWidgets('a remembered interface that is gone falls back to the first '
        'and stays remembered', (tester) async {
      remember('172.16.0.3');
      final fake = FakeEasyntService(devices: _units(), holdOpen: true);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);

      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(stored(), '172.16.0.3');
      expect(
        containerOf(tester).read(appSettingsProvider).networkSetupInterface,
        '172.16.0.3',
      );
    });

    testWidgets('picking another interface remembers it', (tester) async {
      final fake = FakeEasyntService(devices: _units(), holdOpen: true);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);
      await pickWifi(tester);

      expect(fake.discoverAddresses, ['192.168.0.5', '10.0.4.9']);
      expect(
        containerOf(tester).read(appSettingsProvider).networkSetupInterface,
        '10.0.4.9',
      );
      expect(stored(), '10.0.4.9');
    });

    testWidgets('nothing remembered: first interface, and opening stores '
        'nothing', (tester) async {
      final fake = FakeEasyntService(devices: _units(), holdOpen: true);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);

      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(
        containerOf(tester).read(appSettingsProvider).networkSetupInterface,
        isNull,
      );
      expect(stored(), isNull);
    });
  });

  group('scan', () {
    testWidgets('starts on open on the first interface and lists the rows', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(find.text('3 projectors answered'), findsOneWidget);
      expect(find.text('broadcast on 192.168.0.5'), findsOneWidget);
      expect(_scanLabel(tester), 'Scan again');
      // Sorted by IP numerically: .9, .10, .250.
      final tops = [
        for (final mac in ['B8208E0000F2', 'B8208E0000F4', 'B8208E0000F3'])
          tester.getTopLeft(_row(mac)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(tops.toSet().length, 3);
      expect(find.text('B8:20:8E:00:00:F2'), findsOneWidget);
      expect(find.text('FAKESN0001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a single unit reads in the singular', (tester) async {
      await _open(tester, FakeEasyntService(devices: [_units().first]));
      await tester.pumpAndSettle();
      expect(find.text('1 projector answered'), findsOneWidget);
    });

    testWidgets('scanning shows skeleton rows, the countdown and Stop', (
      tester,
    ) async {
      final fake = FakeEasyntService(holdOpen: true);
      await _open(tester, fake);

      expect(find.text('Scanning'), findsOneWidget);
      expect(_scanLabel(tester), 'Stop');
      expect(find.byType(Skeleton), findsWidgets);
      expect(_footerText('Listening for replies'), findsOneWidget);
      expect(find.text('5 s'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNotNull);
      expect(bar.minHeight, 3);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('4 s'), findsOneWidget);

      await fake.finishDiscovery();
      await tester.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('the first found row replaces the skeleton rows', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_units().first], holdOpen: true);
      await _open(tester, fake);

      expect(find.byType(Skeleton), findsNothing);
      expect(_row('B8208E0000F3'), findsOneWidget);
      expect(find.text('Scanning'), findsOneWidget);
    });

    testWidgets('Stop keeps what was found and the button reads Scan again', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: _units().take(2).toList(),
        holdOpen: true,
      );
      await _open(tester, fake);
      await tester.tap(_key('network-setup-scan'));
      await tester.pumpAndSettle();

      expect(fake.discoverCancelCount, 1);
      expect(_scanLabel(tester), 'Scan again');
      expect(find.text('2 projectors answered'), findsOneWidget);
      expect(_row('B8208E0000F3'), findsOneWidget);
      expect(_row('B8208E0000F2'), findsOneWidget);
    });

    testWidgets('Scan again clears the old rows and the selection', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.pump();
      // Not set up: counted as selected, not as one that can be added.
      expect(find.text('1 selected'), findsOneWidget);
      expect(
        _footerText('The selected projector cannot be added'),
        findsOneWidget,
      );

      fake.devices = [_units().last];
      await tester.tap(_key('network-setup-scan'));
      await tester.pumpAndSettle();

      expect(fake.discoverAddresses.length, 2);
      expect(_row('B8208E0000F2'), findsNothing);
      expect(_row('B8208E0000F4'), findsOneWidget);
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
      expect(_key('network-configure'), findsNothing);
    });

    testWidgets('changing the network stops the scan, clears and rescans', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units(), holdOpen: true);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);
      expect(_row('B8208E0000F2'), findsOneWidget);

      fake.devices = [_units().last];
      await tester.tap(_key('network-setup-network'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Wi-Fi').last);
      await tester.pump(const Duration(milliseconds: 300));
      // The pick lands after the menu closes, so one more frame shows it.
      await tester.pump(const Duration(milliseconds: 300));

      expect(fake.discoverCancelCount, 1);
      expect(fake.discoverAddresses, ['192.168.0.5', '10.0.4.9']);
      expect(_row('B8208E0000F2'), findsNothing);
      expect(_row('B8208E0000F4'), findsOneWidget);
      expect(find.text('broadcast on 10.0.4.9'), findsOneWidget);
    });

    testWidgets('closing the dialog during a scan cancels the stream', (
      tester,
    ) async {
      final fake = FakeEasyntService(holdOpen: true);
      await _open(tester, fake);
      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(ProjectorNetworkSetupDialog), findsNothing);
      expect(fake.discoverCancelCount, 1);
      // The countdown must not tick on after dispose.
      await tester.pump(const Duration(seconds: 6));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed scan says so inline, never in a SnackBar', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        discoverError: const SocketException('Interface went away'),
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      // The header line and the empty state's own title.
      expect(find.text('Scan failed'), findsNWidgets(2));
      expect(find.textContaining('Interface went away'), findsOneWidget);
      expect(
        find.text(
          'Check that the network is connected, then press Scan again.',
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(_scanLabel(tester), 'Scan again');
    });

    testWidgets('no interfaces: says so, and Scan reads the list again', (
      tester,
    ) async {
      var calls = 0;
      final fake = FakeEasyntService(devices: [_units().first]);
      await _open(
        tester,
        fake,
        loader: () async {
          calls++;
          return calls == 1 ? [] : [_ethernet];
        },
      );
      await tester.pumpAndSettle();

      expect(find.text('No active network interfaces found'), findsOneWidget);
      // The header line and the empty state's own title.
      expect(find.text('No network to scan'), findsNWidgets(2));
      expect(
        find.text(
          'Connect a network cable or turn on a network adapter, then press '
          'Scan.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.error_outline), findsWidgets);
      expect(fake.discoverAddresses, isEmpty);
      expect(_scanLabel(tester), 'Scan');

      await tester.tap(_key('network-setup-scan'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(find.text('No network to scan'), findsNothing);
      expect(find.text('1 projector answered'), findsOneWidget);
    });
  });

  group('states', () {
    testWidgets('nothing answered shows the empty state', (tester) async {
      await _open(tester, FakeEasyntService());
      await tester.pumpAndSettle();

      // The summary and the empty state's own title.
      expect(find.text('No projectors answered'), findsNWidgets(2));
      expect(
        find.text(
          'Check the cable, that the projectors are on, and that the chosen '
          'network reaches them.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('network-not-set-up-chip')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('network-configure')), findsNothing);
    });

    testWidgets('every unit on another subnet: strip and footer text', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'It answered the broadcast but is on another subnet, so it is not '
          'reachable until its IP is changed. Select it and use Configure to '
          'put it on this subnet.',
        ),
        findsOneWidget,
      );
      expect(
        _footerText('Change its IP to this subnet before adding it'),
        findsOneWidget,
      );
    });

    testWidgets('several units on another subnet use the plural texts', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'B8208E0000F6', ip: '10.0.4.16'),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('They answered the broadcast'),
        findsOneWidget,
      );
      expect(
        _footerText('Change their IP to this subnet before adding them'),
        findsOneWidget,
      );
    });

    testWidgets('no strip while some unit is on the chosen network', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'B8208E0000F6', ip: '192.168.0.20'),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(find.textContaining('another subnet, so'), findsNothing);
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
    });

    testWidgets('header row, card and footer stay put across states', (
      tester,
    ) async {
      Future<List<Rect>> frame() async => [
        tester.getRect(_key('network-setup-header')),
        tester.getRect(_key('network-setup-card')),
        tester.getRect(_key('network-setup-card-header')),
        tester.getRect(_footer),
        tester.getRect(_key('network-setup-scan')),
      ];

      Future<List<Rect>> state(
        FakeEasyntService fake, {
        Future<List<NetInterface>> Function()? loader,
        Future<void> Function()? then,
      }) async {
        await _open(tester, fake, loader: loader);
        await then?.call();
        await tester.pumpAndSettle();
        return frame();
      }

      final scanning = await (() async {
        await _open(tester, FakeEasyntService(holdOpen: true));
        return frame();
      })();
      final pending = Completer<List<NetInterface>>();
      await _open(tester, FakeEasyntService(), loader: () => pending.future);
      final loadingFrame = await frame();
      final states = {
        'loading the interface list': loadingFrame,
        'results': await state(FakeEasyntService(devices: _units())),
        'empty': await state(FakeEasyntService()),
        'stopped': await state(
          FakeEasyntService(holdOpen: true),
          then: () async => tester.tap(_key('network-setup-scan')),
        ),
        'failed': await state(
          FakeEasyntService(discoverError: const SocketException('gone')),
        ),
        'other subnet': await state(
          FakeEasyntService(
            devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
          ),
        ),
        'no network': await state(FakeEasyntService(), loader: () async => []),
        'list error': await state(
          FakeEasyntService(),
          loader: () async => throw const SocketException('unavailable'),
        ),
      };
      // Scanning with rows already in, last: it never settles.
      await _open(tester, FakeEasyntService(devices: _units(), holdOpen: true));
      states['scanning with rows'] = await frame();

      for (final entry in states.entries) {
        expect(entry.value, scanning, reason: entry.key);
      }
    });

    testWidgets('the Scan button keeps its width in every label', (
      tester,
    ) async {
      final loading = Completer<List<NetInterface>>();
      final fake = FakeEasyntService(holdOpen: true);
      await _open(tester, fake, loader: () => loading.future);
      // The list is still loading: the button already reads Stop.
      expect(_scanLabel(tester), 'Stop');
      final loadingSize = tester.getSize(_key('network-setup-scan'));

      loading.complete([_ethernet]);
      await tester.pump();
      expect(_scanLabel(tester), 'Stop');
      final stop = tester.getSize(_key('network-setup-scan'));

      await fake.finishDiscovery();
      await tester.pumpAndSettle();
      expect(_scanLabel(tester), 'Scan again');
      final again = tester.getSize(_key('network-setup-scan'));

      await _open(tester, FakeEasyntService(), loader: () async => []);
      await tester.pumpAndSettle();
      expect(_scanLabel(tester), 'Scan');
      final scan = tester.getSize(_key('network-setup-scan'));

      expect(stop, loadingSize);
      expect(again, loadingSize);
      expect(scan, loadingSize);
    });
  });

  group('rows', () {
    testWidgets('a shared IP is amber and carries a shared pill', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F2', ip: '192.168.0.8'),
          easyntFakeDevice(mac: 'B8208E0000F3', ip: '192.168.0.8'),
          easyntFakeDevice(mac: 'B8208E0000F4', ip: '192.168.0.9'),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('shared'), findsNWidgets(2));
      final warning = AppStatusColors.dark.warning;
      final shared = tester.widget<Text>(
        find.descendant(
          of: _row('B8208E0000F2'),
          matching: find.text('192.168.0.8'),
        ),
      );
      final plain = tester.widget<Text>(
        find.descendant(
          of: _row('B8208E0000F4'),
          matching: find.text('192.168.0.9'),
        ),
      );
      expect(shared.style!.color, warning);
      expect(plain.style!.color, isNot(warning));

      await _hover(
        tester,
        find.descendant(
          of: _row('B8208E0000F2'),
          matching: find.text('shared'),
        ),
      );
      expect(
        find.text('Shares 192.168.0.8 with other units; told apart by MAC'),
        findsOneWidget,
      );
    });

    testWidgets('another subnet: dim IP and pill, and the row can be ticked', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'B8208E0000F6', ip: '192.168.0.20'),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('other subnet'), findsOneWidget);
      expect(_enabled(tester, _checkbox('B8208E0000F5')), isTrue);
      expect(_enabled(tester, _checkbox('B8208E0000F6')), isTrue);
      final ip = tester.widget<Text>(
        find.descendant(
          of: _row('B8208E0000F5'),
          matching: find.text('10.0.4.15'),
        ),
      );
      expect(
        ip.style!.color,
        AppText.of(tester.element(_row('B8208E0000F5'))).tertiary,
      );

      // No hover tooltip on a checkbox that works.
      await _hover(tester, _checkbox('B8208E0000F5'));
      expect(find.textContaining('another subnet;'), findsNothing);
      expect(find.textContaining('change its IP'), findsNothing);
    });

    testWidgets('a shared IP on another subnet says other subnet and keeps '
        'the amber IP', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F2', ip: '192.168.0.20'),
          easyntFakeDevice(mac: 'B8208E0000F3', ip: '10.0.4.20'),
          easyntFakeDevice(mac: 'B8208E0000F4', ip: '10.0.4.20'),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      for (final mac in ['B8208E0000F3', 'B8208E0000F4']) {
        expect(
          find.descendant(of: _row(mac), matching: find.text('other subnet')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: _row(mac), matching: find.text('shared')),
          findsNothing,
        );
        final ip = tester.widget<Text>(
          find.descendant(of: _row(mac), matching: find.text('10.0.4.20')),
        );
        expect(ip.style!.color, AppStatusColors.dark.warning);
      }
    });

    testWidgets('a unit with no usable IP is dim, has no pill and can be '
        'ticked, but cannot be added', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F2', ip: null),
          easyntFakeDevice(mac: 'B8208E0000F3', ip: '0.0.0.0', mask: '0.0.0.0'),
          easyntFakeDevice(mac: 'B8208E0000F4', ip: '0.0.0.0', mask: '0.0.0.0'),
          easyntFakeDevice(
            mac: 'B8208E0000F5',
            ip: '10.1.2.3',
            mask: '0.0.0.0',
          ),
          easyntFakeDevice(
            mac: 'B8208E0000F6',
            ip: '192.168.0.20',
            status: EasyntAccountStatus.setUp,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('other subnet'), findsNothing);
      expect(find.text('shared'), findsNothing);
      final dash = tester.widget<Text>(
        find.descendant(of: _row('B8208E0000F2'), matching: find.text('-')),
      );
      expect(
        dash.style!.color,
        AppText.of(tester.element(_row('B8208E0000F2'))).tertiary,
      );
      for (final mac in [
        'B8208E0000F2',
        'B8208E0000F3',
        'B8208E0000F4',
        'B8208E0000F5',
      ]) {
        expect(_enabled(tester, _checkbox(mac)), isTrue, reason: mac);
      }

      await tester.tap(_key('network-select-all'));
      await tester.pump();
      expect(find.text('5 selected'), findsOneWidget);
      expect(_footerText('1 of the selected can be added'), findsOneWidget);
    });

    testWidgets('the other subnet pill explains itself on hover', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await _hover(tester, find.text('other subnet'));
      expect(
        find.text(
          'Answered the broadcast but is on another subnet; not routable '
          'until its IP is changed',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unsupported unit is dimmed with nothing to tick or edit', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            model: 'PT-FAKE9',
            ip: '192.168.0.60',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      expect(find.text('Unsupported'), findsOneWidget);
      expect(_enabled(tester, _checkbox('B8208E0000F7')), isFalse);
      final pencil = tester.widget<IconButton>(
        _key('network-edit-B8208E0000F7'),
      );
      expect(pencil.onPressed, isNull);
      final model = tester.widget<Text>(
        find.descendant(
          of: _row('B8208E0000F7'),
          matching: find.text('PT-FAKE9'),
        ),
      );
      expect(
        model.style!.color,
        AppText.of(tester.element(_row('B8208E0000F7'))).disabled,
      );

      await _hover(tester, _checkbox('B8208E0000F7'));
      expect(find.text('Protocol 0003 is not supported yet'), findsOneWidget);
    });

    testWidgets('account pills: not set up, set up', (tester) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      expect(find.text('Not set up'), findsNWidgets(2));
      expect(find.text('Set up'), findsOneWidget);
    });
  });

  group('selection', () {
    testWidgets('the not set up chip counts and selects the same units, '
        'another subnet included', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          ..._units(),
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            ip: '192.168.0.60',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      // Three units have no login; one of them is on another subnet.
      expect(find.text('3 not set up'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('network-not-set-up-chip')));
      await tester.pump();

      expect(_checked(tester, 'B8208E0000F2'), isTrue);
      expect(_checked(tester, 'B8208E0000F3'), isTrue);
      expect(_checked(tester, 'B8208E0000F4'), isFalse);
      expect(_checked(tester, 'B8208E0000F5'), isTrue);
      expect(_checked(tester, 'B8208E0000F7'), isFalse);
      // All three have no login yet, so none can go into the project.
      expect(_footerText('None of the selected can be added'), findsOneWidget);
      // The bar takes the chip's place.
      expect(find.text('3 selected'), findsOneWidget);
      expect(_key('network-configure'), findsOneWidget);
      expect(_key('network-not-set-up-chip'), findsNothing);
    });

    testWidgets('the chip is hidden when no unit lacks a login', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F2',
            status: EasyntAccountStatus.setUp,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();
      expect(_key('network-not-set-up-chip'), findsNothing);
      // Nothing ticked: no bar and no Configure, only the scan result.
      expect(_key('network-configure'), findsNothing);
      expect(find.text('1 projector answered'), findsOneWidget);
    });

    testWidgets('select all ticks every unit but an unsupported one, and '
        'clears on a second tap', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          ..._units(),
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            ip: '192.168.0.60',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('network-select-all')));
      await tester.pump();
      // Three are on this network; one of those has a login.
      expect(find.text('4 selected'), findsOneWidget);
      expect(_footerText('1 of the selected can be added'), findsOneWidget);
      expect(_checked(tester, 'B8208E0000F5'), isTrue);
      expect(_checked(tester, 'B8208E0000F7'), isFalse);

      // Past the double-click interval: the second click of a double click
      // does nothing, a later one clears.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const ValueKey('network-select-all')));
      await tester.pump();
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
    });

    testWidgets('the footer says none can be added when the ticked units '
        'cannot be', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F2',
            ip: '192.168.0.8',
            status: EasyntAccountStatus.setUp,
          ),
          easyntFakeDevice(
            mac: 'B8208E0000F3',
            ip: '192.168.0.8',
            status: EasyntAccountStatus.setUp,
          ),
          easyntFakeDevice(
            mac: 'B8208E0000F4',
            ip: '192.168.0.9',
            status: EasyntAccountStatus.setUp,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.tap(_checkbox('B8208E0000F3'));
      await tester.pump();
      // They share an IP, so neither can go into the project yet.
      expect(_footerText('None of the selected can be added'), findsOneWidget);

      await tester.tap(_checkbox('B8208E0000F4'));
      await tester.pump();
      expect(_footerText('1 of the selected can be added'), findsOneWidget);
    });

    testWidgets('Configure comes with a ticked row, and nothing can be ticked '
        'when only unsupported units answered', (tester) async {
      await _open(
        tester,
        FakeEasyntService(
          devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('network-configure'), findsNothing);
      await tester.tap(_checkbox('B8208E0000F5'));
      await tester.pump();
      expect(_key('network-configure'), findsOneWidget);

      await _open(
        tester,
        FakeEasyntService(
          devices: [
            easyntFakeDevice(
              mac: 'B8208E0000F7',
              ip: '192.168.0.60',
              protocol: '0003',
              status: EasyntAccountStatus.unsupported,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('network-configure'), findsNothing);
    });

    testWidgets('once something is ticked the footer counts it, also when '
        'every unit is on another subnet', (tester) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tester.tap(_checkbox('B8208E0000F5'));
      await tester.pump();
      expect(
        _footerText('The selected projector cannot be added'),
        findsOneWidget,
      );
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('a click on the row or its checkbox toggles it once', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('FAKESN0001'));
      await tester.pump();
      expect(_checked(tester, 'B8208E0000F2'), isTrue);

      // After the double-click interval: a second click on the same row
      // inside it does nothing.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.pump();
      expect(_checked(tester, 'B8208E0000F2'), isFalse);
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
    });

    testWidgets('the not set up chip shows no ink or press highlight', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      final ink = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const ValueKey('network-not-set-up-chip')),
          matching: find.byType(InkWell),
        ),
      );
      expect(ink.splashFactory, NoSplash.splashFactory);
      expect(ink.highlightColor, Colors.transparent);
    });

    testWidgets('a checkbox shows no highlight or ink on click', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      final overlay = tester
          .widget<Checkbox>(_checkbox('B8208E0000F2'))
          .overlayColor;
      expect(overlay?.resolve({WidgetState.pressed}), Colors.transparent);
      expect(overlay?.resolve({WidgetState.hovered}), Colors.transparent);
      expect(
        find.descendant(
          of: _checkbox('B8208E0000F2'),
          matching: find.byType(InkResponse),
        ),
        findsNothing,
      );
    });
  });

  group('read only', () {
    testWidgets('Configure and Add selected wait for a ticked unit', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      expect(_key('network-configure'), findsNothing);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );

      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.pump();

      expect(find.text('Configure'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('network-configure')).onPressed,
        isNotNull,
      );
      // A unit with no login yet cannot go into the project.
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );

      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.tap(_checkbox('B8208E0000F4'));
      await tester.pump();
      // A set up unit on this network without a shared IP can.
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNotNull,
      );
      expect(find.text('Close'), findsWidgets);
    });

    testWidgets('Close and Add selected ring on Tab and not on a click', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      await tester.tap(_checkbox('B8208E0000F4'));
      await tester.pump();

      final close = find.widgetWithText(TextButton, 'Close');
      final add = _key('network-add-selected');
      for (final button in [close, add]) {
        for (var i = 0; i < 200 && !hasFocusInside(tester, button); i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        expect(hasFocusInside(tester, button), isTrue);
        expect(shownFocusRing(tester, button), isNotNull);
      }

      // A mouse press takes the ring away, and no other footer button has it.
      final mouse = await tester.startGesture(
        tester.getCenter(close),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(shownFocusRing(tester, close), isNull);
      expect(shownFocusRing(tester, add), isNull);
      await mouse.cancel();
      await tester.pump();
    });

    testWidgets('the pencil is named Configure', (tester) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      await _hover(tester, _key('network-edit-B8208E0000F2'));
      expect(find.text('Configure'), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('both themes build without exceptions', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        final fake = FakeEasyntService(
          devices: [
            ..._units(),
            easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
            easyntFakeDevice(
              mac: 'B8208E0000F7',
              ip: '192.168.0.60',
              protocol: '0003',
              status: EasyntAccountStatus.unsupported,
            ),
          ],
        );
        await _open(tester, fake, theme: theme);
        await tester.pumpAndSettle();
        expect(find.text('5 projectors answered'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the 800 x 600 window: no overflow, the table scrolls', (
      tester,
    ) async {
      await _open(
        tester,
        FakeEasyntService(devices: _units()),
        window: const Size(800, 600),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dialog = tester.getRect(_key('network-setup-dialog'));
      expect(dialog.width, lessThanOrEqualTo(800));
      expect(dialog.height, lessThanOrEqualTo(600));
      expect(tester.getRect(_footer).bottom, lessThanOrEqualTo(600));
      final scroll = tester.widget<SingleChildScrollView>(
        _key('network-setup-table-scroll'),
      );
      expect(scroll.scrollDirection, Axis.horizontal);
      final view = tester.getSize(_key('network-setup-table-scroll'));
      final content = tester.getSize(_key('network-setup-table-content'));
      expect(content.width, greaterThan(view.width));
    });

    testWidgets('the dialog is 1020 x 700 when the window allows it', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(_key('network-setup-dialog')),
        const Size(1020, 700),
      );
    });
  });

  group('review fixes', () {
    testWidgets('an interface list that fails to load says so and retries on '
        'Scan', (tester) async {
      var calls = 0;
      final fake = FakeEasyntService(devices: [_units().first]);
      await _open(
        tester,
        fake,
        loader: () async {
          calls++;
          if (calls == 1) {
            throw const SocketException('Interface list unavailable');
          }
          return [_ethernet];
        },
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'Could not list network interfaces: Interface list unavailable',
        ),
        findsOneWidget,
      );
      expect(_scanLabel(tester), 'Scan');
      expect(fake.discoverAddresses, isEmpty);

      await tester.tap(_key('network-setup-scan'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(find.textContaining('Could not list'), findsNothing);
      expect(find.text('1 projector answered'), findsOneWidget);
    });

    testWidgets('a double click on Scan again starts one scan, not a stopped '
        'one', (tester) async {
      final fake = FakeEasyntService(
        devices: [_units().first],
        discoverDelay: const Duration(seconds: 1),
      );
      await _open(tester, fake);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('1 projector answered'), findsOneWidget);
      // The fake counts a stream that ended by itself too.
      final cancelled = fake.discoverCancelCount;

      await tester.tap(_key('network-setup-scan'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(_key('network-setup-scan'));
      await tester.pump();

      expect(fake.discoverAddresses.length, 2);
      expect(fake.discoverCancelCount, cancelled);
      expect(_scanLabel(tester), 'Stop');
      expect(find.text('Scan stopped'), findsNothing);

      // A press after the double-click interval works again.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_key('network-setup-scan'));
      await tester.pump();
      expect(fake.discoverCancelCount, cancelled + 1);
      // Lets the fake's own delay run out.
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a double click on Stop keeps the rows found so far', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_units().first], holdOpen: true);
      await _open(tester, fake);

      await tester.tap(_key('network-setup-scan'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(_key('network-setup-scan'));
      await tester.pump();

      expect(fake.discoverAddresses.length, 1);
      expect(_scanLabel(tester), 'Scan again');
      expect(_row('B8208E0000F3'), findsOneWidget);
      expect(find.text('1 projector answered'), findsOneWidget);
    });

    testWidgets('Stop before the first reply says the scan was stopped, not '
        'that nothing answered', (tester) async {
      final fake = FakeEasyntService(holdOpen: true);
      await _open(tester, fake);
      await tester.tap(_key('network-setup-scan'));
      await tester.pumpAndSettle();

      expect(find.text('No projectors answered'), findsNothing);
      expect(find.text('Scan stopped'), findsOneWidget);
      expect(find.text('No reply before the scan was stopped'), findsOneWidget);
      expect(find.text('Scan again to listen for 5 seconds.'), findsOneWidget);
      expect(find.textContaining('cable'), findsNothing);
      expect(_scanLabel(tester), 'Scan again');
    });

    testWidgets('IP and serial columns hold the longest values', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F2',
            ip: '255.255.255.255',
            serial: 'FAKESN0123456789',
          ),
        ],
      );
      await _open(tester, fake, loader: () async => [_wifi]);
      await tester.pumpAndSettle();

      expect(find.text('other subnet'), findsOneWidget);
      for (final text in ['255.255.255.255', 'FAKESN0123456789']) {
        final p = tester.renderObject<RenderParagraph>(find.text(text));
        expect(p.didExceedMaxLines, isFalse, reason: '$text is cut');
      }
      // The columns fit the dialog: no sideways scroll at 1020 px.
      final view = tester.getSize(_key('network-setup-table-scroll'));
      final content = tester.getSize(_key('network-setup-table-content'));
      expect(content.width, view.width);
    });

    testWidgets('the model cell shows the full model and name on hover', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F2',
            model: 'PT-FAKE-LONG-MODEL-NAME-X',
            name: 'FAKE-LONG-NAME-0001',
            ip: '192.168.0.20',
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await _hover(tester, find.text('PT-FAKE-LONG-MODEL-NAME-X'));
      expect(find.text('PT-FAKE-LONG-MODEL-NAME-X'), findsNWidgets(2));
      expect(find.text('FAKE-LONG-NAME-0001'), findsNWidgets(2));
    });

    testWidgets('picking the network that is already chosen changes nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_units().last]);
      await _open(tester, fake, loader: () async => [_ethernet, _wifi]);
      await tester.pumpAndSettle();
      await tester.tap(_checkbox('B8208E0000F4'));
      await tester.pump();
      expect(
        _footerText('The selected projector can be added'),
        findsOneWidget,
      );

      await tester.tap(_key('network-setup-network'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Ethernet').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(fake.discoverAddresses, ['192.168.0.5']);
      expect(
        _footerText('The selected projector can be added'),
        findsOneWidget,
      );
    });

    testWidgets('the bar keeps its Configure and Clear rects with 100 or more '
        'selected', (tester) async {
      final devices = [
        for (var i = 0; i < 120; i++)
          easyntFakeDevice(
            mac: 'B8208E00${i.toRadixString(16).padLeft(4, '0').toUpperCase()}',
            ip: '192.168.0.${i + 10}',
          ),
      ];
      await _open(tester, FakeEasyntService(devices: devices));
      await tester.pumpAndSettle();

      await tester.tap(_checkbox('B8208E000000'));
      await tester.pump();
      final configure = tester.getRect(_key('network-configure'));
      final clear = tester.getRect(_key('network-clear-selection'));

      // One row ticked is the dash: the header clears it, the next click
      // (after the double-click interval) ticks all.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('network-select-all'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('network-select-all'));
      await tester.pump();
      // None has a login yet.
      expect(find.text('120 selected'), findsOneWidget);
      expect(_footerText('None of the selected can be added'), findsOneWidget);
      expect(tester.getRect(_key('network-configure')), configure);
      expect(tester.getRect(_key('network-clear-selection')), clear);
    });
  });

  group('look and order', () {
    testWidgets('rows: this network first, then other subnets, then '
        'unsupported units', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            ip: '192.168.0.2',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'B8208E0000F2', ip: '192.168.0.200'),
          easyntFakeDevice(mac: 'B8208E0000F3', ip: '192.168.0.9'),
          easyntFakeDevice(mac: 'B8208E0000F6', ip: null),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      final macs = [
        'B8208E0000F3',
        'B8208E0000F2',
        'B8208E0000F5',
        'B8208E0000F6',
        'B8208E0000F7',
      ];
      final tops = [for (final m in macs) tester.getTopLeft(_row(m)).dy];
      expect(tops, [...tops]..sort());
      expect(tops.toSet().length, 5);
    });

    testWidgets('MAC and serial are quiet, dimmer still on an unsupported '
        'unit; the IP is not', (tester) async {
      final fake = FakeEasyntService(
        devices: [
          easyntFakeDevice(mac: 'B8208E0000F2', ip: '192.168.0.9'),
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            serial: 'FAKESN0007',
            ip: '192.168.0.60',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();
      final t = AppText.of(tester.element(_row('B8208E0000F2')));

      Color? colorIn(String mac, String text) => tester
          .widget<Text>(
            find.descendant(of: _row(mac), matching: find.text(text)),
          )
          .style!
          .color;
      expect(colorIn('B8208E0000F2', 'B8:20:8E:00:00:F2'), t.tertiary);
      expect(colorIn('B8208E0000F2', 'FAKESN0001'), t.tertiary);
      expect(colorIn('B8208E0000F2', '192.168.0.9'), t.primary);
      expect(colorIn('B8208E0000F7', 'FAKESN0007'), t.disabled);
    });

    testWidgets('the other subnet strip is a neutral band, not a blue one', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15')],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      final strip = _key('network-setup-strip');
      final context = tester.element(strip);
      final surfaces = DialogSurfaces.of(context);
      final decoration =
          tester.widget<Container>(strip).decoration! as BoxDecoration;
      expect(decoration.color, surfaces.soft);
      final icon = tester.widget<Icon>(
        find.descendant(of: strip, matching: find.byIcon(Icons.info_outline)),
      );
      expect(icon.size, 16);
      expect(icon.color, AppText.of(context).secondary);
      final text = tester.widget<Text>(
        find.descendant(of: strip, matching: find.byType(Text)),
      );
      expect(text.style!.color, AppText.of(context).primary);
    });

    testWidgets('the vertical bar is on the viewport, the horizontal bar '
        'stays on while the table is wider than the card', (tester) async {
      Future<void> pumpAt(Size window) =>
          _open(tester, FakeEasyntService(devices: _units()), window: window);

      await pumpAt(const Size(1600, 1000));
      await tester.pumpAndSettle();
      var vertical = tester.widget<Scrollbar>(
        _key('network-setup-scrollbar-vertical'),
      );
      var horizontal = tester.widget<AppScrollbar>(
        _key('network-setup-scrollbar-horizontal'),
      );
      expect(horizontal.thumbVisibility, isFalse);
      // The vertical bar wraps the sideways scroll view, not the list.
      expect(
        find.descendant(
          of: _key('network-setup-scrollbar-vertical'),
          matching: _key('network-setup-table-scroll'),
        ),
        findsOneWidget,
      );
      // It follows the list, which is one scrollable below the sideways one.
      final context = tester.element(_key('network-setup-scrollbar-vertical'));
      expect(
        vertical.notificationPredicate!(_notification(context, 1)),
        isTrue,
      );
      expect(
        vertical.notificationPredicate!(_notification(context, 0)),
        isFalse,
      );

      await pumpAt(const Size(800, 600));
      await tester.pumpAndSettle();
      horizontal = tester.widget<AppScrollbar>(
        _key('network-setup-scrollbar-horizontal'),
      );
      expect(horizontal.thumbVisibility, isTrue);
    });

    /// How far the icon + label group's centre is from the button's centre.
    double centreOffset(WidgetTester tester, String key) {
      final button = tester.getRect(_key(key));
      final icon = tester.getRect(
        find.descendant(of: _key(key), matching: find.byType(Icon)),
      );
      final label = tester.getRect(
        find.descendant(of: _key(key), matching: find.byType(Text)),
      );
      return (icon.left + label.right) / 2 - button.center.dx;
    }

    testWidgets('the scan button is one fixed rect and its icon and word sit '
        'in the middle of it in every state', (tester) async {
      await _open(tester, FakeEasyntService(holdOpen: true));
      final stop = tester.getRect(_key('network-setup-scan'));
      expect(_scanLabel(tester), 'Stop');
      expect(centreOffset(tester, 'network-setup-scan').abs(), lessThan(1));

      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();
      final again = tester.getRect(_key('network-setup-scan'));
      expect(_scanLabel(tester), 'Scan again');
      expect(centreOffset(tester, 'network-setup-scan').abs(), lessThan(1));

      await _open(tester, FakeEasyntService(), loader: () async => []);
      await tester.pumpAndSettle();
      final scan = tester.getRect(_key('network-setup-scan'));
      expect(_scanLabel(tester), 'Scan');
      expect(centreOffset(tester, 'network-setup-scan').abs(), lessThan(1));

      expect(again, stop);
      expect(scan, stop);
    });

    testWidgets('Configure keeps its rect, with its icon and word in the '
        'middle, for one and for many selected', (tester) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.pump();
      expect(find.text('Configure'), findsOneWidget);
      final one = tester.getRect(_key('network-configure'));
      expect(centreOffset(tester, 'network-configure').abs(), lessThan(1));

      // One row ticked is the dash: the header clears it, the next click
      // (after the double-click interval) ticks all.
      await tester.tap(_key('network-select-all'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('network-select-all'));
      await tester.pump();
      expect(find.text('3 selected'), findsOneWidget);
      expect(find.text('Configure'), findsOneWidget);
      expect(tester.getRect(_key('network-configure')), one);
      expect(centreOffset(tester, 'network-configure').abs(), lessThan(1));
    });

    testWidgets('the network field shows the address in mono beside the '
        'name, at the same height', (tester) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      final field = _key('network-setup-network');
      final name = tester.widget<Text>(
        find.descendant(of: field, matching: find.text('Ethernet')),
      );
      final address = tester.widget<Text>(
        find.descendant(of: field, matching: find.text('192.168.0.5')),
      );
      final context = tester.element(field);
      expect(name.style!.fontSize, AppText.of(context).body.fontSize);
      expect(address.style!.fontFamily, AppTheme.monoStyle.fontFamily);
      expect(address.style!.fontSize, AppText.of(context).monoSmall.fontSize);
      expect(tester.getSize(field).height, dialogFieldHeight);
    });

    testWidgets('the card header shows the broadcast address in mono', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      await tester.pumpAndSettle();

      final header = tester.widget<Text>(
        find.descendant(
          of: _key('network-setup-card-header'),
          matching: find.textContaining('broadcast on'),
        ),
      );
      final spans = <TextSpan>[];
      header.textSpan!.visitChildren((s) {
        if (s is TextSpan) spans.add(s);
        return true;
      });
      final ip = spans.firstWhere((s) => s.text == '192.168.0.5');
      expect(ip.style!.fontFamily, AppTheme.monoStyle.fontFamily);
    });
  });

  group('opening', () {
    testWidgets('the Scan button does not fade between its enabled and '
        'disabled colours', (tester) async {
      await _open(tester, FakeEasyntService(devices: _units()));
      final button = tester.widget<FilledButton>(_key('network-setup-scan'));
      expect(button.style!.animationDuration, Duration.zero);
    });

    testWidgets('while the interface list loads the dialog looks like a scan '
        'that has begun', (tester) async {
      final loading = Completer<List<NetInterface>>();
      await _open(
        tester,
        FakeEasyntService(holdOpen: true),
        loader: () => loading.future,
      );

      expect(find.text('Not scanned yet'), findsNothing);
      expect(find.text('Scanning'), findsOneWidget);
      expect(find.byType(Skeleton), findsWidgets);
      expect(_scanLabel(tester), 'Stop');
      expect(_footerText('Listening for replies'), findsOneWidget);
      final button = tester.widget<FilledButton>(_key('network-setup-scan'));
      expect(button.onPressed, isNotNull);
      // The field slot is a placeholder of the field's own height.
      expect(
        tester.getSize(_key('network-setup-network-loading')).height,
        dialogFieldHeight,
      );

      loading.complete([_ethernet]);
      await tester.pump();
      expect(find.text('Scanning'), findsOneWidget);
      expect(_key('network-setup-network-loading'), findsNothing);
      expect(_key('network-setup-network'), findsOneWidget);
    });

    testWidgets('Stop while the list loads means no scan once it is there', (
      tester,
    ) async {
      final loading = Completer<List<NetInterface>>();
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake, loader: () => loading.future);
      await tester.tap(_key('network-setup-scan'));
      await tester.pump();

      loading.complete([_ethernet]);
      await tester.pumpAndSettle();

      expect(fake.discoverAddresses, isEmpty);
      expect(find.text('Scan stopped'), findsOneWidget);
      expect(_scanLabel(tester), 'Scan again');
    });
  });

  group('sideways scroll track', () {
    List<EasyntDevice> many() => [
      for (var i = 0; i < 20; i++)
        easyntFakeDevice(
          mac: 'B8208E00${i.toRadixString(16).padLeft(4, '0').toUpperCase()}',
          ip: '192.168.0.${i + 10}',
        ),
    ];

    Finder list() => find.descendant(
      of: _key('network-setup-table-content'),
      matching: find.byType(ListView),
    );

    testWidgets('the list ends above the strip the bar sits in, at any '
        'scroll position', (tester) async {
      await _open(
        tester,
        FakeEasyntService(devices: many()),
        window: const Size(800, 600),
      );
      await tester.pumpAndSettle();

      // Not scrolled: the bar's strip is below the list's viewport, so no
      // partly visible row is under the thumb.
      final bar = tester.getRect(_key('network-setup-scrollbar-horizontal'));
      expect(
        tester.getRect(list()).bottom,
        bar.bottom - kNetworkScrollbarTrack,
      );
      expect(
        tester.widget<ListView>(list()).padding ?? EdgeInsets.zero,
        EdgeInsets.zero,
      );

      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list(), matching: find.byType(Scrollable)),
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      expect(
        tester.getRect(_row('B8208E000013')).bottom,
        bar.bottom - kNetworkScrollbarTrack,
      );
    });

    testWidgets('the sideways thumb sits in the strip, at full opacity', (
      tester,
    ) async {
      await _open(
        tester,
        FakeEasyntService(devices: many()),
        window: const Size(800, 600),
        theme: windowsTheme(Brightness.dark),
      );
      final barKey = _key('network-setup-scrollbar-horizontal');
      final bar = tester.getRect(barKey);
      final thumb = paintedThumbRect(tester, barKey)!;
      // The 8 px thumb with its 2 px margin fills the strip's bottom.
      expect(thumb.height, 8);
      expect(thumb.bottom, bar.bottom - 2);
      expect(
        thumb.top,
        greaterThanOrEqualTo(bar.bottom - kNetworkScrollbarTrack),
      );
      expect(
        argbOf(paintedThumb(tester, barKey)!.color),
        argbOf(
          AppScrollbar.thumbColors(windowsTheme(Brightness.dark).colorScheme)
              .idle,
        ),
      );
    });

    testWidgets('nothing is reserved when the table fits the card', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(devices: many()));
      await tester.pumpAndSettle();

      final bar = tester.getRect(_key('network-setup-scrollbar-horizontal'));
      expect(tester.getRect(list()).bottom, bar.bottom);
    });
  });

  group('configure one projector', () {
    bool pencilEnabled(WidgetTester tester, String mac) =>
        tester.widget<IconButton>(_key('network-edit-$mac')).onPressed != null;

    testWidgets('the pencil is enabled for every unit that can be set', (
      tester,
    ) async {
      final fake = FakeEasyntService(
        devices: [
          ..._units(),
          // Another subnet, and two units sharing one IP.
          easyntFakeDevice(mac: 'B8208E0000F5', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'B8208E0000F6', ip: '192.168.0.250'),
          easyntFakeDevice(
            mac: 'B8208E0000F7',
            ip: '192.168.0.60',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
        ],
      );
      await _open(tester, fake);
      await tester.pumpAndSettle();

      for (final mac in [
        'B8208E0000F2', // not set up
        'B8208E0000F4', // set up
        'B8208E0000F5', // other subnet
        'B8208E0000F3', // shared IP
      ]) {
        expect(pencilEnabled(tester, mac), isTrue, reason: mac);
      }
      expect(pencilEnabled(tester, 'B8208E0000F7'), isFalse);
    });

    testWidgets('the pencil opens the dialog for that unit and sends nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await tester.tap(_key('network-edit-B8208E0000F4'));
      await tester.pumpAndSettle();

      expect(_key('easynt-configure-dialog'), findsOneWidget);
      expect(find.text('Configure projector'), findsOneWidget);
      expect(find.text('Set up'), findsWidgets);
      expect(fake.setCalls, isEmpty);
      // The main dialog is still there, and its own buttons stay as they are.
      expect(_key('network-setup-dialog'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );
    });

    testWidgets('a verified SET replaces the row and keeps it ticked', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tester.tap(_checkbox('B8208E0000F2'));
      await tester.pump();

      await tester.tap(_key('network-edit-B8208E0000F2'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-name'), 'STAGE');
      await tester.enterText(_key('configure-login'), 'operator');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();

      // What the unit reports once the SET is applied.
      fake.devices = [
        easyntFakeDevice(
          mac: 'B8208E0000F2',
          name: 'STAGE',
          serial: 'FAKESN0001',
          ip: '192.168.0.9',
          status: EasyntAccountStatus.setUp,
        ),
      ];
      await tester.tap(_key('configure-submit'));
      await tester.pumpAndSettle();

      expect(fake.setCalls, hasLength(1));
      expect(_key('easynt-configure-dialog'), findsNothing);
      expect(
        find.descendant(of: _row('B8208E0000F2'), matching: find.text('STAGE')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row('B8208E0000F2'),
          matching: find.text('Set up'),
        ),
        findsOneWidget,
      );
      expect(_checked(tester, 'B8208E0000F2'), isTrue);
      // The other rows were not touched, and no new scan started.
      expect(find.text('FAKE02'), findsOneWidget);
      expect(fake.discoverAddresses, hasLength(2));
    });

    testWidgets('closing after an applied SET that was not verified scans '
        'again', (tester) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      expect(fake.discoverAddresses, hasLength(1));

      await tester.tap(_key('network-edit-B8208E0000F2'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-login'), 'operator');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();

      // The unit never answers the checking scans.
      fake.devices = [];
      await tester.tap(_key('configure-submit'));
      await tester.pump();
      // The check runs for its 12 s window, whatever the replies.
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Applied, but the projector has not answered a scan yet. '
          'Scan again in a few seconds.',
        ),
        findsOneWidget,
      );

      fake.devices = _units();
      // Close ignores a press inside the double-click interval.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('configure-close'));
      await tester.pumpAndSettle();

      expect(_key('easynt-configure-dialog'), findsNothing);
      // One scan at the start, four checking rounds, one rescan.
      expect(fake.discoverAddresses, hasLength(6));
    });

    testWidgets('a double click on the pencil leaves the dialog open', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();

      // The second click lands on the new dialog's barrier, which must not
      // dismiss a dialog that holds typed credentials. A real mouse, as on
      // the desktop.
      Future<void> click(Offset at) async {
        final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
        await g.up();
      }

      final at = tester.getCenter(_key('network-edit-B8208E0000F2'));
      await click(at);
      await tester.pump(const Duration(milliseconds: 100));
      await click(at);
      await tester.pumpAndSettle();
      expect(_key('easynt-configure-dialog'), findsOneWidget);

      // Escape still closes, and so does a deliberate click outside.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('easynt-configure-dialog'), findsNothing);
    });

    testWidgets('cancelling changes nothing in the list', (tester) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();

      await tester.tap(_key('network-edit-B8208E0000F2'));
      await tester.pumpAndSettle();
      await tester.tap(_key('configure-cancel'));
      await tester.pumpAndSettle();

      expect(_key('easynt-configure-dialog'), findsNothing);
      expect(fake.setCalls, isEmpty);
      expect(fake.discoverAddresses, hasLength(1));
      expect(find.text('3 projectors answered'), findsOneWidget);
    });
  });

  group('configure the ticked projectors', () {
    /// Pumps until the result dialog has finished (Done is enabled).
    Future<void> finishRun(WidgetTester tester) async {
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final done = _key('bulk-done');
        if (done.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(done).onPressed != null) {
          break;
        }
      }
      await tester.pump();
    }

    Future<void> tick(WidgetTester tester, List<String> macs) async {
      for (final mac in macs) {
        await tester.tap(_checkbox(mac));
        await tester.pump();
      }
      // Past the double-click interval, in which the bar takes no press.
      await tester.pump(const Duration(milliseconds: 600));
    }

    EasyntDevice fresh(String mac, String name) => easyntFakeDevice(
      mac: mac,
      name: name,
      serial: 'FAKESN',
      ip: '192.168.0.9',
      status: EasyntAccountStatus.setUp,
    );

    testWidgets('Configure opens the form for the ticked units in table '
        'order and sends nothing', (tester) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      // Ticked in the opposite order of the table (F2 is on .9, F3 on .250).
      await tick(tester, ['B8208E0000F3', 'B8208E0000F2']);

      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();

      expect(_key('easynt-bulk-dialog'), findsOneWidget);
      expect(find.text('Configure 2 projectors'), findsOneWidget);
      expect(find.text('Selected, all not set up'), findsOneWidget);
      // The review lists them in table order.
      await tester.enterText(_key('configure-login'), 'operator');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(_key('bulk-review-row-B8208E0000F2')).dy,
        lessThan(tester.getTopLeft(_key('bulk-review-row-B8208E0000F3')).dy),
      );
      expect(_key('bulk-review-row-B8208E0000F4'), findsNothing);
      expect(fake.setCalls, isEmpty);
      // The main dialog is still behind it.
      expect(_key('network-setup-dialog'), findsOneWidget);
    });

    testWidgets('a set-up unit in the selection is configured too', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tick(tester, ['B8208E0000F2', 'B8208E0000F4']);

      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();

      expect(find.text('Selected, 1 not set up, 1 set up'), findsOneWidget);
      expect(find.text('Current login'), findsOneWidget);
    });

    testWidgets('Done puts the confirmed units back into their rows and keeps '
        'them ticked', (tester) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tick(tester, ['B8208E0000F2', 'B8208E0000F3']);
      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();

      await tester.enterText(_key('bulk-pattern'), 'PJ{n}');
      await tester.enterText(_key('configure-login'), 'operator');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();
      // The first scan is call 0; what the checking scan hears is the units
      // as renamed.
      fake.devicesForCall = (call) => call == 0
          ? _units()
          : [fresh('B8208E0000F2', 'PJ1'), fresh('B8208E0000F3', 'PJ2')];
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      // The double-click lock of the Review press runs out.
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await finishRun(tester);

      expect(
        [for (final c in fake.setCalls) c.mac],
        ['B8208E0000F2', 'B8208E0000F3'],
      );
      await tester.tap(_key('bulk-done'));
      await tester.pumpAndSettle();

      expect(_key('easynt-bulk-result-dialog'), findsNothing);
      expect(
        find.descendant(of: _row('B8208E0000F2'), matching: find.text('PJ1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _row('B8208E0000F3'), matching: find.text('PJ2')),
        findsOneWidget,
      );
      expect(_checked(tester, 'B8208E0000F2'), isTrue);
      expect(_checked(tester, 'B8208E0000F3'), isTrue);
      // The unit that was not touched stays as it was, and nothing rescanned:
      // one scan at the start and one checking round.
      expect(find.text('FAKE03'), findsOneWidget);
      expect(fake.discoverAddresses, hasLength(2));
    });

    testWidgets('Done scans again when a unit was not confirmed', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tick(tester, ['B8208E0000F2', 'B8208E0000F3']);
      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-login'), 'operator');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();

      // The units never answer the checking scans.
      fake.devicesForCall = (call) => call == 0 ? _units() : [];
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await finishRun(tester);
      expect(find.text('Not confirmed'), findsWidgets);
      await tester.tap(_key('bulk-done'));
      await tester.pumpAndSettle();

      // One scan at the start, four checking rounds, one rescan.
      expect(fake.discoverAddresses, hasLength(6));
    });

    testWidgets('cancelling the form changes nothing', (tester) async {
      final fake = FakeEasyntService(devices: _units());
      await _open(tester, fake);
      await tester.pumpAndSettle();
      await tick(tester, ['B8208E0000F2', 'B8208E0000F3']);
      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();

      await tester.tap(_key('bulk-cancel'));
      await tester.pumpAndSettle();

      expect(_key('easynt-bulk-dialog'), findsNothing);
      expect(fake.setCalls, isEmpty);
      expect(fake.discoverAddresses, hasLength(1));
      expect(_checked(tester, 'B8208E0000F2'), isTrue);
      expect(_checked(tester, 'B8208E0000F3'), isTrue);
    });
  });
}

ScrollNotification _notification(BuildContext context, int depth) =>
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 100,
        pixels: 0,
        viewportDimension: 100,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1,
      ),
      context: context,
      depth: depth,
    );
