import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/domain/test_patterns.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/desktop_input.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _web = CommandSource.web(ip: '10.0.0.5', role: 'operator');

Finder _byKey(String key) => find.byKey(ValueKey(key));

final _calibration = find.byWidgetPredicate(
  (w) => w is DropdownSendRow && w.label == 'Calibration',
);
final _calibrationList = find.descendant(
  of: _calibration,
  matching: find.byType(AppDropdown<String>),
);

/// Every control of the Lens shift card that Lens lock turns off.
final _controls = <String, Finder>{
  'lens-home': _byKey('lens-home'),
  for (final direction in LensDirection.values)
    for (final speed in LensSpeed.values)
      'lens-${direction.name}-${speed.name}': find.byKey(
        lensButtonKey('lens', direction, speed),
      ),
  for (final prefix in ['focus', 'zoom'])
    for (final direction in [LensDirection.left, LensDirection.right])
      for (final speed in LensSpeed.values)
        '$prefix-${direction.name}-${speed.name}': find.byKey(
          lensButtonKey(prefix, direction, speed),
        ),
  'Calibration Set': find.descendant(
    of: _calibration,
    matching: find.byType(CommandButton),
  ),
};

/// One control of each kind.
final _oneOfEach = {
  for (final name in [
    'lens-home',
    'lens-up-fast',
    'focus-left-slow',
    'Calibration Set',
  ])
    name: _controls[name]!,
};

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  /// The app with projectors 1 and 2, 1 selected, and Lens setup open. The
  /// window is high enough for the whole General tab. Every command asks
  /// first with [ask], else none does.
  Future<void> open(WidgetTester tester, {bool ask = false}) async {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry())
      ..pollResults['10.0.0.2'] = (ProbeResult.online, telemetry());
    await pumpApp(tester, fake);
    tester.view.physicalSize = const Size(1920, 1600);
    container = appContainer(tester);
    var policy = const ConfirmationPolicy();
    for (final group in ConfirmGroup.values) {
      policy = policy.withDesktop(
        group,
        ask ? ConfirmWhen.always : ConfirmWhen.never,
      );
    }
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    container.read(workspaceProvider.notifier).setNodes([
      node('1'),
      node('2', x: 400),
    ]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    await tester.tap(
      _byKey('lens-setup-toggle'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  /// Lens lock of projector [id], from somewhere other than the card.
  Future<void> lock(
    WidgetTester tester, {
    bool on = true,
    String id = '1',
    CommandSource source = _web,
  }) async {
    container
        .read(workspaceProvider.notifier)
        .setLensLocked({id}, on, source: source);
    await tester.pumpAndSettle();
  }

  List<bool> locks() => [
    for (final n in container.read(workspaceProvider)) n.lensLocked,
  ];

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, {bool back = false}) async {
    if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(tester, LogicalKeyboardKey.tab);
    if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  Future<void> focus(WidgetTester tester, Finder control) async {
    expect(await tabOnto(tester, control), isTrue);
    await tester.pumpAndSettle();
  }

  testWidgets('every lens control turned off by a lens lock keeps the '
      'keyboard in place, from either side', (tester) async {
    await open(tester);
    for (final back in [false, true]) {
      final seen = <String>{};
      for (var i = 0; i < 120 && seen.length < _controls.length; i++) {
        await tab(tester, back: back);
        final at = _controls.entries
            .where((e) => hasFocusInside(tester, e.value))
            .firstOrNull;
        if (at == null || !seen.add(at.key)) continue;

        await lock(tester);
        await press(tester, LogicalKeyboardKey.enter);
        await press(tester, LogicalKeyboardKey.space);
        expect(isHeldAt(tester, at.value), isTrue, reason: at.key);
        expect(locks().first, isTrue, reason: at.key);
        await lock(tester, on: false);
      }
      expect(seen, _controls.keys.toSet(), reason: 'back: $back');
    }
    expect(fake.sentCommands, isEmpty);
  });

  for (final MapEntry(key: name, value: control) in _oneOfEach.entries) {
    testWidgets('$name keeps the keyboard, whatever lay over it at the lock', (
      tester,
    ) async {
      await open(tester, ask: true);
      await expectHeldWhenOff(
        tester,
        control: control,
        turnOff: () => lock(tester),
        turnOn: () => lock(tester, on: false),
        list: _calibrationList,
        blank: find.text('Lens shift'),
        traces: () => [...fake.sentCommands, ...locks()],
      );
    });
  }

  testWidgets('a lock behind the calibration\'s Set, reached from below, does '
      'not send the pattern Off', (tester) async {
    await open(tester);
    final off = _byKey('test-pattern-off');
    await focus(tester, off);
    await tab(tester, back: true);
    final set = _controls['Calibration Set']!;
    expect(hasFocusInside(tester, set), isTrue);

    await lock(tester);
    await press(tester, LogicalKeyboardKey.enter);

    expect(isHeldAt(tester, set), isTrue);
    expect(fake.sentCommands, isEmpty);
    // The button it would send from is one Tab away and works as ever.
    await tab(tester);
    expect(hasFocusInside(tester, off), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(fake.sentCommands, [('10.0.0.1', kTestPatternOff)]);
  });

  for (final how in ['OSC', 'another selection', 'a smaller selection']) {
    testWidgets('a lock that comes from $how is held too', (tester) async {
      await open(tester);
      final selection = container.read(selectionProvider.notifier);
      await lock(tester, id: '2');
      if (how == 'a smaller selection') selection.set({'1', '2'});
      await tester.pumpAndSettle();
      final home = _controls['lens-home']!;
      await focus(tester, home);

      switch (how) {
        case 'OSC':
          await lock(tester, source: CommandSource.osc);
        default:
          selection.set({'2'});
      }
      await tester.pumpAndSettle();

      expect(isHeldAt(tester, home), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(fake.sentCommands, isEmpty);
      expect(locks().last, isTrue);
    });
  }

  /// What the shown ring paints, on screen: its line and corner radius.
  RRect shownRing(WidgetTester tester) {
    final rings = [
      for (final ring in find.byType(FocusRing).evaluate())
        if (tester.widget<CustomPaint>(
              find
                  .descendant(
                    of: find.byWidget(ring.widget),
                    matching: find.byType(CustomPaint),
                  )
                  .first,
            )
            case CustomPaint(:final foregroundPainter?))
          (ring.renderObject! as RenderBox, foregroundPainter),
    ];
    final (box, painter) = rings.single;
    final canvas = TestRecordingCanvas();
    painter.paint(canvas, box.size);
    final line =
        canvas.invocations.single.invocation.positionalArguments.first as RRect;
    return line.shift(box.localToGlobal(Offset.zero));
  }

  for (final MapEntry(key: name, value: control) in _oneOfEach.entries) {
    testWidgets('the ring and $name stay where they are', (tester) async {
      await open(tester);
      await focus(tester, control);
      final ring = shownRing(tester);
      final box = tester.getRect(control);

      await lock(tester);
      expect(shownRing(tester), ring);
      expect(tester.getRect(control), box);

      await lock(tester, on: false);
      expect(shownRing(tester), ring);
    });
  }

  for (final (name, next, previous) in [
    ('lens-home', 'lens-setup-toggle', 'lens-lock'),
    ('focus-left-slow', 'lens-setup-toggle', 'lens-lock'),
    ('Calibration Set', 'test-pattern-off', null),
  ]) {
    testWidgets('Tab and Shift+Tab go on from $name', (tester) async {
      await open(tester);
      final control = _controls[name]!;
      await focus(tester, control);
      await lock(tester);

      await tab(tester);
      expect(hasFocusInside(tester, _byKey(next)), isTrue);

      await lock(tester, on: false);
      await focus(tester, control);
      await lock(tester);
      await tab(tester, back: true);
      expect(
        hasFocusInside(
          tester,
          previous == null ? _calibrationList : _byKey(previous),
        ),
        isTrue,
      );
    });

    testWidgets('$name on again: a key does nothing until Tab went onto it', (
      tester,
    ) async {
      await open(tester);
      final control = _controls[name]!;
      await focus(tester, control);
      await lock(tester);
      await lock(tester, on: false);

      expect(isHeldAt(tester, control), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.space);
      expect(fake.sentCommands, isEmpty);

      await tab(tester);
      expect(hasFocusInside(tester, control), isTrue);
      expect(isHeldAt(tester, control), isFalse);
      await press(tester, LogicalKeyboardKey.enter);
      expect(fake.sentCommands, hasLength(1));
    });
  }

  for (final (name, key) in [
    ('Enter', LogicalKeyboardKey.enter),
    ('Space', LogicalKeyboardKey.space),
  ]) {
    testWidgets('a lens step held with $name stops at the lock', (
      tester,
    ) async {
      await open(tester);
      final step = _controls['lens-up-fast']!;
      await focus(tester, step);
      Future<void> repeat() async {
        for (var i = 0; i < 4; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 30));
        }
      }

      await tester.sendKeyDownEvent(key);
      await tester.pumpAndSettle();
      await repeat();
      expect(fake.sentCommands, hasLength(5));

      await lock(tester);
      await repeat();
      expect(fake.sentCommands, hasLength(5));
      expect(locks().first, isTrue);

      // Unlocked with the key still down, it does not start again.
      await lock(tester, on: false);
      await repeat();
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect(fake.sentCommands, hasLength(5));
      expect(isHeldAt(tester, step), isTrue);
    });
  }

  testWidgets('a lock while the find bar is open: its Escape gives the focus '
      'to the panel menu', (tester) async {
    await open(tester);
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => const CommandPanel(
            page: 'p-1',
            pages: [
              PanelPage(
                id: 'p-1',
                name: 'Show',
                cards: [
                  PanelCard(
                    id: 'c-1',
                    title: 'Card',
                    items: [PanelItem(id: 'f', entry: 'freeze')],
                  ),
                ],
              ),
            ],
          ),
        );
    await tester.pumpAndSettle();
    await focus(tester, _controls['lens-home']!);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await press(tester, LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(hasFocusInside(tester, _byKey('panel-find-field')), isTrue);

    await lock(tester);
    await press(tester, LogicalKeyboardKey.escape);

    expect(_byKey('panel-find-field'), findsNothing);
    expect(hasFocusInside(tester, _byKey('panel-menu')), isTrue);
    expect(fake.sentCommands, isEmpty);
    expect(locks().first, isTrue);
  });

  Future<void> clickLock(WidgetTester tester) async {
    await tester.tap(_byKey('lens-lock'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  for (final (name, below) in [
    ('Calibration Set', 'test-pattern-off'),
    ('lens-home', null),
    ('focus-left-slow', null),
  ]) {
    testWidgets('a click on the lock button with the keyboard on $name'
        '${below == null ? '' : ', reached from below,'} holds it too', (
      tester,
    ) async {
      await open(tester);
      final control = _controls[name]!;
      if (below == null) {
        await focus(tester, control);
      } else {
        await focus(tester, _byKey(below));
        await tab(tester, back: true);
        expect(hasFocusInside(tester, control), isTrue);
      }

      await clickLock(tester);
      expect(locks().first, isTrue);
      expect(isHeldAt(tester, control), isTrue);
      // Like after every click, the ring waits for a key.
      expect(shownRingCount(tester), 0);
      await press(tester, LogicalKeyboardKey.enter);
      expect(shownRingCount(tester), 1);
      await press(tester, LogicalKeyboardKey.space);
      expect(fake.sentCommands, isEmpty);
      expect(locks().first, isTrue);

      // Unlocked by a click, the control is on again and the focus stays on
      // its hold: Enter does nothing until Tab went onto the control.
      await clickLock(tester);
      expect(locks().first, isFalse);
      expect(isHeldAt(tester, control), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(fake.sentCommands, isEmpty);
      expect(locks().first, isFalse);
      await tab(tester);
      expect(hasFocusInside(tester, control), isTrue);
      expect(isHeldAt(tester, control), isFalse);
      await press(tester, LogicalKeyboardKey.enter);
      expect(fake.sentCommands, hasLength(1));
    });
  }

  testWidgets('the lock button pressed with a key keeps the focus', (
    tester,
  ) async {
    await open(tester);
    final button = _byKey('lens-lock');
    await focus(tester, button);

    for (final locked in [true, false]) {
      await press(tester, LogicalKeyboardKey.enter);
      expect(locks().first, locked);
      expect(hasFocusInside(tester, button), isTrue);
    }
  });
}
