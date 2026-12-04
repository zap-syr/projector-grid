// Focus and scroll behaviour of Configure projector: when an empty-field
// message may show (QA-056). The network is always the fake.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.5';

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _open(
  WidgetTester tester,
  EasyntDevice device, {
  Size window = const Size(1600, 1000),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [easyntServiceProvider.overrideWithValue(FakeEasyntService())],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => EasyntConfigureDialog.show(
                context,
                device: device,
                interfaceAddress: _iface,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _mouseClick(WidgetTester tester, Offset at) async {
  final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  await g.up();
}

Color _borderColor(WidgetTester tester, String key) => tester
    .widget<TextField>(_key(key))
    .decoration!
    .enabledBorder!
    .borderSide
    .color;

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('QA-056 closing with a mouse', () {
    // Which control closes, and where it is.
    final closers = <String, Offset Function(WidgetTester)>{
      'Cancel': (t) => t.getCenter(_key('configure-cancel')),
      'the cross': (t) => t.getCenter(find.byTooltip('Close')),
      'the barrier': (_) => const Offset(4, 4),
    };

    for (final setUp in [false, true]) {
      final message = setUp ? 'Enter the current login' : 'Enter a login';
      final field = setUp ? 'configure-current-login' : 'configure-login';
      for (final entry in closers.entries) {
        testWidgets(
          '${setUp ? 'a set-up' : 'a not set-up'} unit: no empty-field '
          'message while ${entry.key} closes it',
          (tester) async {
            await _open(
              tester,
              setUp
                  ? easyntFakeDevice(status: EasyntAccountStatus.setUp)
                  : easyntFakeDevice(),
            );
            // Past the double-click guard that ignores an early barrier click.
            await tester.pump(const Duration(seconds: 1));
            expect(find.text(message), findsNothing);

            await _mouseClick(tester, entry.value(tester));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 30));

            expect(find.text(message), findsNothing);
            if (find.byKey(ValueKey(field)).evaluate().isNotEmpty) {
              expect(
                _borderColor(tester, field),
                isNot(Theme.of(tester.element(_key(field))).colorScheme.error),
              );
            }
            await tester.pumpAndSettle();
            expect(find.text('Configure projector'), findsNothing);
          },
        );
      }
    }

    testWidgets('Tab from the empty login to the password still shows the '
        'login message', (tester) async {
      await _open(tester, easyntFakeDevice());
      expect(find.text('Enter a login'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump();

      expect(find.text('Enter a login'), findsOneWidget);
    });

    testWidgets('a click from the empty login into another field still shows '
        'the login message', (tester) async {
      await _open(tester, easyntFakeDevice());
      await _mouseClick(tester, tester.getCenter(_key('configure-password')));
      await tester.pump();
      await tester.pump();

      expect(find.text('Enter a login'), findsOneWidget);
    });
  });
}
