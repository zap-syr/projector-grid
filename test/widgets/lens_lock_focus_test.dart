import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _keys = {
  'Enter': LogicalKeyboardKey.enter,
  'Space': LogicalKeyboardKey.space,
};

const _web = CommandSource.web(ip: '10.0.0.5', role: 'operator');

/// Name, selection and lens-locked projectors of each state of the button.
const _states = [
  ('none locked', {'1'}, <String>{}),
  ('all locked', {'1'}, {'1'}),
  ('some locked', {'1', '2'}, {'1'}),
];

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  late FakeProtocolService fake;
  late ProviderContainer container;

  final lock = find.byKey(const ValueKey('lens-lock'));

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry())
      ..pollResults['10.0.0.2'] = (ProbeResult.online, telemetry());
  });

  /// The Lens shift card alone, at its width in the control bar.
  Future<void> pumpCard(
    WidgetTester tester, {
    required Set<String> selected,
    Set<String> locked = const {},
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 320, child: LensCard()),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(LensCard)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([
      for (final id in ['1', '2'])
        node(id).copyWith(lensLocked: locked.contains(id)),
    ]);
    container.read(selectionProvider.notifier).set(selected);
    await tester.pumpAndSettle();
  }

  /// The ids of the projectors that are lens-locked now.
  Set<String> lockedNow() => {
    for (final n in container.read(workspaceProvider))
      if (n.lensLocked) n.id,
  };

  /// A lock change that does not come from the button.
  Future<void> setLocked(
    WidgetTester tester, {
    required Set<String> locked,
    required CommandSource source,
  }) async {
    final workspace = container.read(workspaceProvider.notifier);
    workspace.setLensLocked(locked, true, source: source);
    workspace.setLensLocked(
      {'1', '2'}.difference(locked),
      false,
      source: source,
    );
    await tester.pumpAndSettle();
  }

  void expectFocused(WidgetTester tester, {required String reason}) {
    expect(hasFocusInside(tester, lock), isTrue, reason: reason);
    expect(shownFocusRing(tester, lock), isNotNull, reason: reason);
    expect(shownRingCount(tester), 1, reason: reason);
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

  for (final (name, selected, locked) in _states) {
    for (final MapEntry(key: keyName, value: key) in _keys.entries) {
      testWidgets('$keyName keeps the focus on the button, $name', (
        tester,
      ) async {
        await pumpCard(tester, selected: selected, locked: locked);
        expect(await tabOnto(tester, lock), isTrue);

        // Some locked and none locked both lock all, all locked unlocks.
        var all = lockedNow().containsAll(selected);
        for (var press = 1; press <= 3; press++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          all = !all;
          expect(lockedNow(), all ? selected : isEmpty, reason: 'press $press');
          expectFocused(tester, reason: 'press $press');
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('a held $keyName switches once and keeps the focus, $name', (
        tester,
      ) async {
        await pumpCard(tester, selected: selected, locked: locked);
        expect(await tabOnto(tester, lock), isTrue);
        var switches = 0;
        container.listen(
          workspaceProvider.select(
            (nodes) => nodes.map((n) => n.lensLocked).join(),
          ),
          (_, _) => switches++,
        );

        await hold(tester, key);
        expect(switches, 1);
        expectFocused(tester, reason: 'after the held key');

        await hold(tester, key);
        expect(switches, 2);
        expectFocused(tester, reason: 'after the second held key');
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }
  }

  testWidgets('a lock change from the web page or OSC keeps the focus', (
    tester,
  ) async {
    await pumpCard(tester, selected: {'1', '2'});
    expect(await tabOnto(tester, lock), isTrue);

    // Every move between the three states, both ways.
    for (final locked in [
      {'1', '2'},
      {'1'},
      {'1', '2'},
      <String>{},
      {'1'},
      <String>{},
    ]) {
      for (final source in [_web, CommandSource.osc]) {
        await setLocked(tester, locked: locked, source: source);
        expectFocused(tester, reason: '$locked ${source.label}');
      }
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(lockedNow(), {'1', '2'}, reason: 'the next Enter toggles');
    expectFocused(tester, reason: 'after that Enter');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  // Values read off the card before the focus fix: it must not change them.
  group('the look of each state', () {
    const rect = Rect.fromLTRB(239, 13, 269, 43);

    /// Fill, border colour (null: no border), border width and icon colour.
    const dark = {
      'none': (0x00000000, 0x998E9099, 1.0, 0xFFC4C6D0),
      'all': (0xFF2A4678, null, 0.0, 0xFFD8E2FF),
      'some': (0x00000000, 0xFFADC7FF, 1.5, 0xFFADC7FF),
    };
    const light = {
      'none': (0x00000000, 0x99787778, 1.0, 0xFF474648),
      'all': (0xFFDEE2F2, null, 0.0, 0xFF424753),
      'some': (0x00000000, 0xFF435E91, 1.5, 0xFF435E91),
    };

    /// Locked projectors, glyph, tooltip and the partial dot of each state.
    const states = {
      'none': (
        <String>{},
        Icons.lock_open_outlined,
        'Lock lens (2 projectors)',
      ),
      'all': ({'1', '2'}, Icons.lock, 'Unlock lens (2 projectors)'),
      'some': (
        {'1'},
        Icons.lock_outline,
        'Lens locked on 1 of 2 projectors. Click to lock all',
      ),
    };

    void expectLook(
      WidgetTester tester,
      String state,
      (int, int?, double, int) colors, {
      required String reason,
    }) {
      final (fill, border, width, iconColor) = colors;
      final (_, glyph, tooltip) = states[state]!;
      final material = tester.widget<Material>(
        find.descendant(of: lock, matching: find.byType(Material)),
      );
      // The border as painted: Material tweens its shape on the way to the
      // one it was given, and only its private painter holds that.
      final dynamic painted = tester.widget(
        find.descendant(
          of: lock,
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_ShapeBorderPaint',
          ),
        ),
      );
      // ignore: avoid_dynamic_calls
      final side = (painted.shape as CircleBorder).side;
      final icon = find.descendant(of: lock, matching: find.byType(Icon));
      expect(
        tester.getRect(lock).shift(-tester.getTopLeft(find.byType(LensCard))),
        rect,
        reason: reason,
      );
      expect(material.color!.toARGB32(), fill, reason: reason);
      expect(
        side.style == BorderStyle.none ? 0 : side.width,
        width,
        reason: reason,
      );
      if (border != null) {
        expect(side.color.toARGB32(), border, reason: reason);
      }
      expect(tester.widget<Icon>(icon).icon, glyph, reason: reason);
      expect(tester.getSize(icon), const Size.square(16), reason: reason);
      expect(
        IconTheme.of(tester.element(icon)).color!.toARGB32(),
        iconColor,
        reason: reason,
      );
      expect(
        tester
            .widget<CustomTooltip>(
              find.ancestor(of: lock, matching: find.byType(CustomTooltip)),
            )
            .message,
        tooltip,
        reason: reason,
      );
      expect(
        find.byKey(const ValueKey('lens-lock-partial')),
        state == 'some' ? findsOneWidget : findsNothing,
        reason: reason,
      );
    }

    for (final (themeName, theme, colors) in [
      ('dark', AppTheme.darkTheme, dark),
      ('light', AppTheme.lightTheme, light),
    ]) {
      for (final focused in [false, true]) {
        testWidgets('$themeName theme, '
            '${focused ? 'with the keyboard focus' : 'at rest'}', (
          tester,
        ) async {
          await pumpCard(tester, selected: {'1', '2'}, theme: theme);
          if (focused) expect(await tabOnto(tester, lock), isTrue);
          expectLook(tester, 'none', colors['none']!, reason: 'none');

          var from = 'none';
          for (final to in ['all', 'some', 'all', 'none', 'some', 'none']) {
            final reason = '$from to $to';
            final workspace = container.read(workspaceProvider.notifier);
            final locked = states[to]!.$1;
            workspace.setLensLocked(locked, true, source: _web);
            workspace.setLensLocked(
              {'1', '2'}.difference(locked),
              false,
              source: _web,
            );
            // The very first frame of the change: no flash, nothing fades.
            await tester.pump();
            expectLook(tester, to, colors[to]!, reason: '$reason, 1st frame');
            await tester.pumpAndSettle();
            expectLook(tester, to, colors[to]!, reason: reason);
            from = to;
          }
        }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
      }
    }
  });
}
