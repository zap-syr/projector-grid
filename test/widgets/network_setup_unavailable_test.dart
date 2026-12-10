import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

const _notice =
    'Setting up new projectors is not available in this build, so units that '
    'are not set up cannot be selected.';
const _tip = 'Not available in this build';

const _n1 = 'B8208E0000F2';
const _n2 = 'B8208E0000F3';
const _s1 = 'B8208E0000F4';

/// Two units with no login and one that is set up, all on this network.
List<EasyntDevice> _units() => [
  easyntFakeDevice(mac: _n1, name: 'FAKE01', ip: '192.168.0.9'),
  easyntFakeDevice(mac: _n2, name: 'FAKE02', ip: '192.168.0.10'),
  easyntFakeDevice(
    mac: _s1,
    name: 'FAKE03',
    ip: '192.168.0.11',
    status: EasyntAccountStatus.setUp,
  ),
];

Future<void> _open(
  WidgetTester tester, {
  required bool setupAccount,
  List<EasyntDevice>? devices,
}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // A test that opens the dialog twice starts from a clean tree.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(
          FakeEasyntService(devices: devices ?? _units()),
        ),
        deviceSetupAccountProvider.overrideWithValue(
          setupAccount ? fakeDeviceSetupAccount : null,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ProjectorNetworkSetupDialog(
                  loadInterfaces: () async => [_ethernet],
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
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder _row(String mac) => _key('network-row-$mac');
Finder _checkbox(String mac) =>
    find.descendant(of: _row(mac), matching: find.byType(Checkbox));
Finder get _chip => _key('network-not-set-up-chip');

bool _enabled(WidgetTester tester, String mac) =>
    tester.widget<Checkbox>(_checkbox(mac)).onChanged != null;

bool _checked(WidgetTester tester, String mac) =>
    tester.widget<Checkbox>(_checkbox(mac)).value ?? false;

Future<void> _click(WidgetTester tester, Finder target) async {
  // A touch tap: a test that also hovers makes its own mouse, and a second
  // mouse device would be added twice.
  await tester.tap(target);
  await tester.pump();
}

Future<void> _hover(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('a build without the device setup account', () {
    testWidgets('without the setup account a not-set-up row cannot be ticked '
        'and its pencil is disabled', (tester) async {
      await _open(tester, setupAccount: false);

      expect(_enabled(tester, _n1), isFalse);
      expect(_enabled(tester, _n2), isFalse);
      // A click anywhere on the row does nothing.
      await _click(tester, find.text('FAKE01'));
      await _click(tester, _row(_n2));
      expect(_checked(tester, _n1), isFalse);
      expect(_checked(tester, _n2), isFalse);

      expect(
        tester.widget<IconButton>(_key('network-edit-$_n1')).onPressed,
        isNull,
      );
      expect(
        tester.widget<IconButton>(_key('network-edit-$_n2')).onPressed,
        isNull,
      );

      // Model and name read as disabled, like an unsupported row.
      final t = AppText.of(tester.element(_row(_n1)));
      Color? colorOf(String text) => tester
          .widget<Text>(
            find.descendant(of: _row(_n1), matching: find.text(text)),
          )
          .style!
          .color;
      expect(colorOf('PT-FAKE1'), t.disabled);
      expect(colorOf('FAKE01'), t.disabled);

      // The account pill is unchanged.
      expect(find.text('Not set up'), findsNWidgets(2));

      await _hover(tester, _key('network-edit-$_n1'));
      expect(find.text(_tip), findsOneWidget);

      // A set-up row is untouched.
      expect(_enabled(tester, _s1), isTrue);
      expect(
        tester.widget<IconButton>(_key('network-edit-$_s1')).onPressed,
        isNotNull,
      );
    });

    testWidgets('without the setup account the not-set-up chip is disabled '
        'and does nothing', (tester) async {
      await _open(tester, setupAccount: false);

      // The count stays in place.
      expect(find.text('2 not set up'), findsOneWidget);
      final context = tester.element(_chip);
      final t = AppText.of(context);
      final material = tester.widget<Material>(_chip);
      expect(material.color, DialogSurfaces.of(context).soft);
      // Built disabled: nothing to click, hover or focus.
      expect(
        find.descendant(of: _chip, matching: find.byType(InkWell)),
        findsNothing,
      );
      final label = tester.widget<Text>(
        find.descendant(of: _chip, matching: find.text('2 not set up')),
      );
      expect(label.style!.color, t.disabled);
      final dot = tester.widget<Container>(
        find.descendant(
          of: _chip,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).shape == BoxShape.circle,
          ),
        ),
      );
      expect((dot.decoration! as BoxDecoration).color, t.disabled);

      await _click(tester, _chip);
      expect(_checked(tester, _n1), isFalse);
      expect(_checked(tester, _n2), isFalse);
      expect(_checked(tester, _s1), isFalse);

      await _hover(tester, _chip);
      expect(find.text(_tip), findsOneWidget);
    });

    testWidgets('without the setup account the unavailable notice shows once '
        'and names the reason', (tester) async {
      await _open(tester, setupAccount: false);
      expect(find.text(_notice), findsOneWidget);
      expect(_key('network-setup-unavailable-strip'), findsOneWidget);
      // The other subnet strip is a separate one and stays away here.
      expect(_key('network-setup-strip'), findsNothing);
      final strip = tester.widget<Container>(
        _key('network-setup-unavailable-strip'),
      );
      final surfaces = DialogSurfaces.of(
        tester.element(_key('network-setup-unavailable-strip')),
      );
      expect((strip.decoration! as BoxDecoration).color, surfaces.soft);
      expect(
        find.descendant(
          of: _key('network-setup-unavailable-strip'),
          matching: find.byIcon(Icons.info_outline),
        ),
        findsOneWidget,
      );

      // Nothing to say while every unit that answered is set up.
      await _open(
        tester,
        setupAccount: false,
        devices: [
          easyntFakeDevice(mac: _s1, status: EasyntAccountStatus.setUp),
        ],
      );
      expect(_key('network-setup-unavailable-strip'), findsNothing);
      expect(find.text(_notice), findsNothing);
    });

    testWidgets('both strips show when every unit is on another subnet, the '
        'other subnet one first', (tester) async {
      await _open(
        tester,
        setupAccount: false,
        devices: [easyntFakeDevice(mac: _n1, ip: '10.0.4.15')],
      );
      expect(_key('network-setup-strip'), findsOneWidget);
      expect(_key('network-setup-unavailable-strip'), findsOneWidget);
      expect(
        tester.getTopLeft(_key('network-setup-strip')).dy,
        lessThan(tester.getTopLeft(_key('network-setup-unavailable-strip')).dy),
      );
    });

    testWidgets('without the setup account the other subnet strip does not '
        'point at Configure', (tester) async {
      await _open(
        tester,
        setupAccount: false,
        devices: [easyntFakeDevice(mac: _n1, ip: '10.0.4.15')],
      );
      final text = tester
          .widget<Text>(
            find.descendant(
              of: _key('network-setup-strip'),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(text, contains('on another subnet'));
      expect(text, isNot(contains('Use Configure')));
    });

    testWidgets('without the setup account set-up rows still configure', (
      tester,
    ) async {
      await _open(tester, setupAccount: false);

      // The bar's Configure: the set-up row ticks and, for one unit, the
      // single form opens.
      await _click(tester, _checkbox(_s1));
      expect(_checked(tester, _s1), isTrue);
      expect(find.text('1 selected'), findsOneWidget);
      // Past the double-click interval, in which the bar takes no press.
      await tester.pump(const Duration(milliseconds: 600));
      await _click(tester, _key('network-configure'));
      await tester.pumpAndSettle();
      expect(find.byType(EasyntConfigureDialog), findsOneWidget);
      expect(find.byType(EasyntBulkConfigureDialog), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(EasyntConfigureDialog), findsNothing);

      // The pencil opens Configure projector.
      await _click(tester, _key('network-edit-$_s1'));
      await tester.pumpAndSettle();
      expect(find.byType(EasyntConfigureDialog), findsOneWidget);
    });

    testWidgets('select all and the menu filters leave not-set-up rows alone', (
      tester,
    ) async {
      await _open(tester, setupAccount: false);
      await _click(tester, _key('network-select-all'));
      expect(_checked(tester, _s1), isTrue);
      expect(_checked(tester, _n1), isFalse);
      expect(_checked(tester, _n2), isFalse);
    });
  });

  group('a build with the device setup account', () {
    testWidgets('with the setup account no notice shows and the chip ticks '
        'the not-set-up rows', (tester) async {
      await _open(tester, setupAccount: true);
      expect(_key('network-setup-unavailable-strip'), findsNothing);
      expect(find.text(_notice), findsNothing);
      expect(_enabled(tester, _n1), isTrue);
      expect(
        tester.widget<IconButton>(_key('network-edit-$_n1')).onPressed,
        isNotNull,
      );

      final context = tester.element(_chip);
      final material = tester.widget<Material>(_chip);
      expect(material.color, isNot(DialogSurfaces.of(context).soft));
      expect(
        find.descendant(of: _chip, matching: find.byType(InkWell)),
        findsOneWidget,
      );

      await _click(tester, _chip);
      expect(_checked(tester, _n1), isTrue);
      expect(_checked(tester, _n2), isTrue);
      expect(_checked(tester, _s1), isFalse);
    });
  });

  testWidgets('the notice does not move the header, the chip or the bar', (
    tester,
  ) async {
    Future<Map<String, Rect>> measure(bool setupAccount) async {
      await _open(tester, setupAccount: setupAccount);
      final measured = {
        'header': tester.getRect(_key('network-setup-card-header')),
        'chip': tester.getRect(_chip),
        'card': tester.getRect(_key('network-setup-card')),
      };
      // A set-up row can be ticked in both builds.
      await _click(tester, _checkbox(_s1));
      return {
        ...measured,
        'bar header': tester.getRect(_key('network-setup-card-header')),
        'configure': tester.getRect(_key('network-configure')),
        'clear': tester.getRect(_key('network-clear-selection')),
      };
    }

    final withAccount = await measure(true);
    final without = await measure(false);
    expect(_key('network-setup-unavailable-strip'), findsOneWidget);
    for (final name in withAccount.keys) {
      expect(without[name], withAccount[name], reason: name);
    }
  });
}
