import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _keys = [LogicalKeyboardKey.enter, LogicalKeyboardKey.space];

void main() {
  useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() {
    // Online, so a poll doesn't take projector 1 offline (commands skip
    // offline projectors).
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
  });

  /// The General tab with projector 1 selected, Lens setup open and one
  /// favourite pattern, so every button of the tab is there. Nothing asks.
  Future<void> pumpBar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    var policy = const ConfirmationPolicy();
    for (final group in ConfirmGroup.values) {
      policy = policy.withDesktop(group, ConfirmWhen.never);
    }
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    for (final key in ['lens-setup-toggle', 'favorite-slot-0']) {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
  }

  /// A command button by its label: [find.text] would also match the
  /// invisible widest label every Set button lays out (`Show`).
  Finder labelled(String label) =>
      find.byWidgetPredicate((w) => w is CommandButton && w.label == label);

  Future<void> focus(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    late Element leaf;
    void walk(Element element) {
      leaf = element;
      element.visitChildren(walk);
    }

    walk(tester.element(button));
    Focus.of(leaf).requestFocus();
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(key);
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyRepeatEvent(key);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  final buttons = <String, Finder Function()>{
    'Power On': () => labelled('On').first,
    'Standby': () => labelled('Standby'),
    'Shutter Open': () => labelled('Open'),
    'Shutter Close': () => labelled('Close'),
    'OSD On': () => labelled('On').last,
    'OSD Off': () => labelled('Off').first,
    'the input\'s Set': () => labelled('Set').at(0),
    'the calibration\'s Set': () => labelled('Set').at(1),
    'the test pattern Off': () =>
        find.byKey(const ValueKey('test-pattern-off')),
    'a favourite pattern': () => find.descendant(
      of: find.byKey(const ValueKey('favorite-slot-0')),
      matching: find.byType(OutlinedButton),
    ),
    'Show': () => labelled('Show'),
    'Home position': () => find.byKey(const ValueKey('lens-home')),
  };

  for (final MapEntry(key: name, value: button) in buttons.entries) {
    testWidgets('a held Enter or Space on $name sends once', (tester) async {
      await pumpBar(tester);
      await focus(tester, button());

      for (final key in _keys) {
        fake.sentCommands.clear();
        await hold(tester, key);
        expect(fake.sentCommands, hasLength(1), reason: key.keyLabel);

        // The next press is not held back.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(fake.sentCommands, hasLength(2), reason: key.keyLabel);
      }
    });
  }

  testWidgets('a held Enter or Space on the lens type\'s Set, on the Panel, '
      'sends once', (tester) async {
    // Set is off while the projector does not say what it has, and only one
    // that is on is asked.
    fake.rawResponses['QVX:LNEI1'] = 'LNEI1=+00001';
    await pumpBar(tester);
    container.read(workspaceProvider.notifier).setNodes([
      node('1').copyWith(powerStatus: PowerStatus.on),
    ]);
    container.read(selectionProvider.notifier).set({'1'});
    container.listen(commandPanelProvider, (_, _) {});
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => const CommandPanel(
            page: 'p-1',
            pages: [
              PanelPage(
                id: 'p-1',
                name: 'Panel',
                cards: [
                  PanelCard(
                    id: 'c-1',
                    title: 'Lens',
                    items: [
                      PanelItem(
                        id: 'i-1',
                        entry: 'lens-type',
                        pick: 'et-d75le6',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
    await tester.tap(find.text('Panel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.pump(PanelReaderNotifier.settle);
    await tester.pumpAndSettle();
    await focus(
      tester,
      find.descendant(
        of: find.byKey(const ValueKey('panel-choice-i-1')),
        matching: labelled('Set'),
      ),
    );

    for (final key in _keys) {
      fake.sentCommands.clear();
      await hold(tester, key);
      expect(fake.sentCommands, [
        ('10.0.0.1', 'VXX:LNEI1=+00001'),
      ], reason: key.keyLabel);
    }
  });

  // The button keeps the focus through a switch, so the repeats reach it.
  testWidgets('a held Enter or Space on Lens lock switches it once', (
    tester,
  ) async {
    await pumpBar(tester);
    var switches = 0;
    container.listen(
      workspaceProvider.select((nodes) => nodes.single.lensLocked),
      (_, _) => switches++,
    );

    for (final key in _keys) {
      await focus(tester, find.byKey(const ValueKey('lens-lock')));
      switches = 0;
      await hold(tester, key);
      expect(switches, 1, reason: key.keyLabel);

      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(switches, 2, reason: key.keyLabel);
    }
  });

  testWidgets('a held key on a lens step goes on stepping', (tester) async {
    await pumpBar(tester);
    await focus(
      tester,
      find.byKey(lensButtonKey('lens', LensDirection.up, LensSpeed.fast)),
    );

    for (final key in _keys) {
      fake.sentCommands.clear();
      await hold(tester, key);
      expect(fake.sentCommands, hasLength(5), reason: key.keyLabel);
    }
  });
}
