import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _first = ValueKey('first');
const _second = ValueKey('second');

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.darkTheme,
  home: Scaffold(body: Center(child: child)),
);

/// Two filled buttons side by side, each in a [RingFocus] when [ringed].
Widget _buttons({bool ringed = true, ButtonStyle? style}) {
  Widget one(Key key, String label) {
    final button = FilledButton(
      key: key,
      style: ringed ? RingFocus.style(style) : style,
      onPressed: () {},
      child: Text(label),
    );
    return ringed
        ? RingFocus(radius: RingFocus.buttonRadius, child: button)
        : button;
  }

  return Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: [one(_first, 'One'), one(_second, 'Two')],
  );
}

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

Future<void> _click(WidgetTester tester, Finder target) async {
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

void main() {
  useTempConfigDir();

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    group('a ringed button, ${theme.brightness.name}', () {
      testWidgets('Tab shows one ring, on the focused button', (tester) async {
        await tester.pumpWidget(_app(_buttons(), theme: theme));
        expect(shownFocusRing(tester, find.byKey(_first)), isNull);
        await _tab(tester);
        expect(shownFocusRing(tester, find.byKey(_first)), isNotNull);
        expect(shownFocusRing(tester, find.byKey(_second)), isNull);
        await _tab(tester);
        expect(shownFocusRing(tester, find.byKey(_first)), isNull);
        expect(shownFocusRing(tester, find.byKey(_second)), isNotNull);
      });

      // The desktop targets set the 32 px face the radius is made for. The
      // theme is read inside the test: it takes the target platform of the
      // moment it is built.
      testWidgets('the ring is outside, 2 px away, around the face', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            _buttons(),
            theme: theme.brightness == Brightness.dark
                ? AppTheme.darkTheme
                : AppTheme.lightTheme,
          ),
        );
        await _tab(tester);
        final ring = shownFocusRing(tester, find.byKey(_first))!;
        expect(ring.outside, isTrue);
        expect(ring.distance, 2);
        expect(ring.radius, RingFocus.buttonRadius);
        // The face is the radius twice, so the radius is half of it.
        expect(tester.getSize(find.byKey(_first)).height, 32);
        expect(tester.getSize(find.byKey(_first)).height, 2 * ring.radius);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('a mouse click shows no ring; the next key brings it back', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_buttons(), theme: theme));
        await _tab(tester);
        expect(shownFocusRing(tester, find.byKey(_first)), isNotNull);

        await _click(tester, find.byKey(_first));
        expect(shownFocusRing(tester, find.byKey(_first)), isNull);
        expect(shownFocusRing(tester, find.byKey(_second)), isNull);

        // A key that moves nothing: the ring returns on what has the focus.
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(shownFocusRing(tester, find.byKey(_first)), isNotNull);
        expect(shownFocusRing(tester, find.byKey(_second)), isNull);
      });

      testWidgets('a click on another button leaves no ring on either', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_buttons(), theme: theme));
        await _tab(tester);
        await _click(tester, find.byKey(_second));
        expect(shownFocusRing(tester, find.byKey(_first)), isNull);
        expect(shownFocusRing(tester, find.byKey(_second)), isNull);
      });
    });
  }

  group('focus overlay', () {
    InkWell ink(WidgetTester tester) => tester.widget<InkWell>(
      find.descendant(of: find.byKey(_first), matching: find.byType(InkWell)),
    );

    testWidgets('the Material focus tint is off, hover and press stay', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_buttons(ringed: false)));
      final plain = ink(tester);
      // Guards the premise: without the helper the button tints on focus.
      expect(
        plain.overlayColor!.resolve({WidgetState.focused})!.a,
        greaterThan(0),
      );

      await tester.pumpWidget(_app(_buttons()));
      final ringed = ink(tester);
      expect(ringed.overlayColor!.resolve({WidgetState.focused})!.a, 0);
      for (final state in [WidgetState.hovered, WidgetState.pressed]) {
        expect(
          ringed.overlayColor!.resolve({state}),
          plain.overlayColor!.resolve({state}),
          reason: state.name,
        );
      }
    });

    testWidgets('a focused button keeps its hover and press look', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_buttons(ringed: false)));
      final plain = ink(tester);
      await tester.pumpWidget(_app(_buttons()));
      final ringed = ink(tester);
      for (final state in [WidgetState.hovered, WidgetState.pressed]) {
        final states = {WidgetState.focused, state};
        expect(
          ringed.overlayColor!.resolve(states),
          plain.overlayColor!.resolve(states),
          reason: 'focused + ${state.name}',
        );
        expect(ringed.overlayColor!.resolve(states)!.a, greaterThan(0));
      }
    });

    testWidgets('a caller style keeps its colours and its own overlays', (
      tester,
    ) async {
      final red = FilledButton.styleFrom(
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
        overlayColor: Colors.blue,
      );
      final style = RingFocus.style(red);
      expect(style.backgroundColor, red.backgroundColor);
      expect(style.foregroundColor, red.foregroundColor);
      expect(
        style.overlayColor!.resolve({WidgetState.focused}),
        Colors.transparent,
      );
      expect(
        style.overlayColor!.resolve({WidgetState.hovered}),
        red.overlayColor!.resolve({WidgetState.hovered}),
      );
      expect(
        style.overlayColor!.resolve({WidgetState.pressed}),
        red.overlayColor!.resolve({WidgetState.pressed}),
      );
    });

    test('the shared overlay rule: transparent for focused only', () {
      final inner = WidgetStatePropertyAll<Color?>(Colors.red);
      final bare = RingFocus.focusOverlayOff();
      final wrapped = RingFocus.focusOverlayOff(inner);
      for (final p in [bare, wrapped]) {
        expect(p.resolve({WidgetState.focused}), Colors.transparent);
      }
      for (final other in [WidgetState.hovered, WidgetState.pressed]) {
        expect(wrapped.resolve({WidgetState.focused, other}), Colors.red);
        expect(bare.resolve({WidgetState.focused, other}), isNull);
      }
      expect(wrapped.resolve({}), Colors.red);
      expect(bare.resolve({}), isNull);
    });

    testWidgets('without a style of its own the other states fall through', (
      tester,
    ) async {
      final style = RingFocus.style();
      expect(
        style.overlayColor!.resolve({WidgetState.focused}),
        Colors.transparent,
      );
      expect(style.overlayColor!.resolve({WidgetState.hovered}), isNull);
      expect(style.overlayColor!.resolve({WidgetState.pressed}), isNull);
      expect(style.overlayColor!.resolve({}), isNull);
    });
  });

  group('layout', () {
    testWidgets('the wrapper moves and resizes nothing', (tester) async {
      await tester.pumpWidget(_app(_buttons(ringed: false)));
      final before = [
        for (final key in [_first, _second])
          (tester.getTopLeft(find.byKey(key)), tester.getSize(find.byKey(key))),
      ];
      await tester.pumpWidget(_app(_buttons()));
      expect([
        for (final key in [_first, _second])
          (tester.getTopLeft(find.byKey(key)), tester.getSize(find.byKey(key))),
      ], before);

      // Nor does the ring when it shows.
      await _tab(tester);
      expect(shownFocusRing(tester, find.byKey(_first)), isNotNull);
      expect([
        for (final key in [_first, _second])
          (tester.getTopLeft(find.byKey(key)), tester.getSize(find.byKey(key))),
      ], before);
    });

    testWidgets(
      'Tab order is the order of the buttons, the wrapper is no stop',
      (tester) async {
        await tester.pumpWidget(_app(_buttons()));
        final seen = <Key?>[];
        for (var i = 0; i < 3; i++) {
          await _tab(tester);
          for (final key in [_first, _second]) {
            if (hasFocusInside(tester, find.byKey(key))) seen.add(key);
          }
        }
        expect(seen, [_first, _second, _first]);
      },
    );

    testWidgets('a disabled button takes no focus and shows no ring', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          RingFocus(
            radius: RingFocus.buttonRadius,
            child: FilledButton(
              key: _first,
              style: RingFocus.style(),
              onPressed: null,
              child: const Text('Off'),
            ),
          ),
        ),
      );
      await _tab(tester);
      expect(shownFocusRing(tester, find.byKey(_first)), isNull);
    });
  });
}
