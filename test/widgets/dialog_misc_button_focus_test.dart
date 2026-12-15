import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_form/projector_login_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// An icon button found by its tooltip (the tooltip sits inside the button).
Finder _iconButton(String tooltip) => find.ancestor(
  of: find.byTooltip(tooltip),
  matching: find.byType(IconButton),
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Scan on the Discover tab wears the pill ring', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AddProjectorDialog(
                    existingIps: const [],
                    onAddProjectors: (_) {},
                    loadInterfaces: () async => const <NetInterface>[
                      (name: 'Ethernet', address: '192.168.0.5'),
                    ],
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    final scan = find.widgetWithText(FilledButton, 'Scan');
    expect(scan, findsOneWidget);
    await expectRingedButton(
      tester,
      scan,
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);

  testWidgets('Clear search in the shortcuts dialog is a 24 px circle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: KeyboardShortcutsDialog()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new');
    await tester.pumpAndSettle();
    final clear = _iconButton('Clear search');
    await expectRingedButton(
      tester,
      clear,
      radius: 12,
      face: const Size(24, 24),
      stationary: false,
    );
    final field = find.ancestor(
      of: clear,
      matching: find.byType(InputDecorator),
    );
    expectRingInside(tester, clear, field);
    // The count to its left is not under the ring.
    final count = find.text('1 shortcut');
    if (count.evaluate().isNotEmpty) {
      expect(
        tester.getRect(clear).inflate(4).left,
        greaterThanOrEqualTo(tester.getRect(count).right),
      );
    }
  }, variant: windows);

  group('the projector login card password buttons', () {
    Future<void> pumpCard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final login = TextEditingController();
      final password = TextEditingController(text: 'secret');
      addTearDown(login.dispose);
      addTearDown(password.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 700,
                child: CompactProjectorLogin(login: login, password: password),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    // Both are 24 px circles in 28 px slots: the two rings do not touch each
    // other's button, and the last one stays inside the field.
    testWidgets('Show password is a 24 px circle', (tester) async {
      await pumpCard(tester);
      final show = _iconButton('Show password');
      await expectRingedButton(
        tester,
        show,
        radius: 12,
        face: const Size(24, 24),
        stationary: false,
      );
      expectRingInside(
        tester,
        show,
        find.ancestor(of: show, matching: find.byType(InputDecorator)),
      );
      expect(
        tester.getRect(show).inflate(4).left,
        greaterThanOrEqualTo(
          tester.getRect(_iconButton('Clear password')).right,
        ),
        reason: 'the ring does not reach the Clear button',
      );
    }, variant: windows);

    testWidgets('Clear password is a 24 px circle', (tester) async {
      await pumpCard(tester);
      final clear = _iconButton('Clear password');
      expectRingInside(
        tester,
        clear,
        find.ancestor(of: clear, matching: find.byType(InputDecorator)),
      );
      expect(
        tester.getRect(clear).inflate(4).right,
        lessThanOrEqualTo(tester.getRect(_iconButton('Show password')).left),
        reason: 'the ring does not reach the Show password button',
      );
      await expectRingedButton(
        tester,
        clear,
        radius: 12,
        face: const Size(24, 24),
        stationary: false,
      );
    }, variant: windows);
  });

  testWidgets('Reset in the colour matching card wears the pill ring', (
    tester,
  ) async {
    final fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:CMAI0': 'CMAI0=+00001',
      'QTE': 'ER401',
      'QMR': '2048,0096,0000',
      'QMG': '0000,2048,0000',
      'QMB': '0000,0000,2048',
      for (final (i, v) in const [
        '2048,0000,0000',
        '0000,2048,0000',
        '0000,0000,2048',
        '0000,2048,2048',
        '2048,0000,2048',
        '2048,2048,0000',
        '2048,2048,2048',
      ].indexed)
        'QVX:C7CS$i': 'C7CS$i=${i == 4 ? '2048,0000,2000' : v}',
      'QHR': '138',
      'QHG': '128',
      'QHB': '117',
      'QOR': '113',
      'QOG': '128',
      'QOB': '148',
    });
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const ColorCorrectionDialog(
                      node: ProjectorNode(
                        id: '1',
                        name: 'P',
                        ipAddress: '10.0.0.1',
                        x: 0,
                        y: 0,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final reset = find.byKey(const ValueKey('color-reset'));
    expect(tester.widget<ButtonStyleButton>(reset).onPressed, isNotNull);
    await expectRingedButton(
      tester,
      reset,
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);

  testWidgets('the projector list chevron of Brightness is a 32 px circle', (
    tester,
  ) async {
    final fake = FakeProtocolService();
    ProjectorNode pn(int n) => ProjectorNode(
      id: 'n$n',
      name: 'RZ34K',
      ipAddress: '192.168.0.$n',
      x: 0,
      y: 0,
      connectionStatus: ConnectionStatus.connected,
      powerStatus: PowerStatus.on,
    );
    for (final n in [1, 2]) {
      fake.rawResponsesByIp['192.168.0.$n'] = {
        'QVX:OPEI1': 'OPEI1=+00000',
        'QVX:LOPI2': 'LOPI2=+00500',
        'QVX:LOPI3': 'LOPI3=+01000',
      };
    }
    final container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        MultiBrightnessDialog(nodes: [pn(1), pn(2)]),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var t = 0; t < 600; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await expectRingedButton(
      tester,
      _iconButton('Show the projector list'),
      radius: RingFocus.buttonRadius,
      face: const Size(32, 32),
      stationary: false,
    );
  }, variant: windows);

  testWidgets('Retry in the Brightness footer is a 32 px pill', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:OPEI1': 'OPEI1=+00000',
      'QVX:LOPI2': 'LOPI2=+00500',
      'QVX:LOPI3': 'LOPI3=+00800',
      // The send of a Light output + press fails.
      'VXX:LOPI2=+00501': null,
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: BrightnessControlDialog(
              node: ProjectorNode(
                id: '1',
                name: 'P',
                ipAddress: '10.0.0.1',
                x: 0,
                y: 0,
                connectionStatus: ConnectionStatus.connected,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.byType(StepButton).at(1),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final retry = find.widgetWithText(TextButton, 'Retry');
    expect(find.text('Not sent: no reply'), findsOneWidget);
    await expectRingedButton(
      tester,
      retry,
      radius: RingFocus.buttonRadius,
      height: 32,
    );
  }, variant: windows);
}
