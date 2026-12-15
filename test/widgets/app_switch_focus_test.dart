import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';

import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _first = ValueKey('first');
const _second = ValueKey('second');

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.darkTheme,
  home: Scaffold(body: Center(child: child)),
);

/// Two switches in a row, [AppSwitch] or the raw [Switch] they wrap.
class _Pair extends StatefulWidget {
  const _Pair({this.raw = false, this.secondEnabled = true});

  final bool raw;
  final bool secondEnabled;

  @override
  State<_Pair> createState() => _PairState();
}

class _PairState extends State<_Pair> {
  var _a = false;
  var _b = false;

  @override
  Widget build(BuildContext context) {
    Widget one(Key key, bool value, ValueChanged<bool>? onChanged) => widget.raw
        ? Switch(key: key, value: value, onChanged: onChanged)
        : AppSwitch(switchKey: key, value: value, onChanged: onChanged);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        one(_first, _a, (v) => setState(() => _a = v)),
        one(
          _second,
          _b,
          widget.secondEnabled ? (v) => setState(() => _b = v) : null,
        ),
      ],
    );
  }
}

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

Future<void> _click(WidgetTester tester, Finder target) async {
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

Finder _appSwitch(Key key) =>
    find.ancestor(of: find.byKey(key), matching: find.byType(AppSwitch));

void main() {
  useTempConfigDir();

  // A desktop's focus highlight: a mouse click leaves the mode on traditional
  // there, so only the ring's own pointer rule hides it after a click.
  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  group('keyboard focus ring', () {
    testWidgets('Tab shows one ring, on the focused switch', (tester) async {
      await tester.pumpWidget(_app(const _Pair()));
      expect(shownFocusRing(tester, _appSwitch(_first)), isNull);
      await _tab(tester);
      expect(shownFocusRing(tester, _appSwitch(_first)), isNotNull);
      expect(shownFocusRing(tester, _appSwitch(_second)), isNull);
      await _tab(tester);
      expect(shownFocusRing(tester, _appSwitch(_first)), isNull);
      expect(shownFocusRing(tester, _appSwitch(_second)), isNotNull);
    });

    // The Material box is 60 x 40 on the desktop targets (compact density):
    // the 52 x 32 track and 4 px around it. The ring goes around the track.
    testWidgets('the ring is 2 px clear of the 52 x 32 track, not the box', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair()));
      await _tab(tester);
      final box = tester.getRect(find.byKey(_first));
      expect(box.size, const Size(60, 40));
      final ring = shownFocusRing(tester, _appSwitch(_first))!;
      expect(ring.outside, isTrue);
      expect(ring.distance, 2);
      expect(ring.radius, 16);
      final ringChild = tester.getRect(
        find.descendant(
          of: _appSwitch(_first),
          matching: find.byType(FocusRing),
        ),
      );
      final track = Rect.fromCenter(center: box.center, width: 52, height: 32);
      expect(ringChild, track);
      // The painted stroke (centre line) is the track inflated by gap + 1.
      expect(
        ringChild.inflate(ring.distance + FocusRing.width / 2),
        (box.deflate(1)),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a mouse click shows no ring; the next key brings it back', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair()));
      await _tab(tester);
      expect(shownFocusRing(tester, _appSwitch(_first)), isNotNull);

      await _click(tester, find.byKey(_first));
      expect(shownFocusRing(tester, _appSwitch(_first)), isNull);
      expect(shownFocusRing(tester, _appSwitch(_second)), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(hasFocusInside(tester, find.byKey(_first)), isTrue);
      expect(shownFocusRing(tester, _appSwitch(_first)), isNotNull);
    });

    testWidgets('a click on a switch never starts with a ring', (tester) async {
      await tester.pumpWidget(_app(const _Pair()));
      await _click(tester, find.byKey(_second));
      expect(shownFocusRing(tester, _appSwitch(_first)), isNull);
      expect(shownFocusRing(tester, _appSwitch(_second)), isNull);
    });
  });

  group('focus overlay', () {
    testWidgets('the Material focus tint is off, hover and press stay', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair()));
      final overlay = tester.widget<Switch>(find.byKey(_first)).overlayColor!;
      expect(overlay.resolve({WidgetState.focused}), Colors.transparent);
      // Null falls through to the theme's own halo.
      for (final state in [WidgetState.hovered, WidgetState.pressed]) {
        expect(overlay.resolve({state}), isNull, reason: state.name);
        expect(
          overlay.resolve({WidgetState.focused, state}),
          isNull,
          reason: 'focused + ${state.name}',
        );
      }
      expect(overlay.resolve({}), isNull);

      // Guards the premise: the raw switch tints on focus and hover.
      await tester.pumpWidget(_app(const _Pair(raw: true)));
      expect(tester.widget<Switch>(find.byKey(_first)).overlayColor, isNull);
    });
  });

  group('layout and behaviour', () {
    testWidgets('the wrapper moves and resizes nothing, nor does the ring', (
      tester,
    ) async {
      List<(Offset, Size)> rects() => [
        for (final key in [_first, _second])
          (tester.getTopLeft(find.byKey(key)), tester.getSize(find.byKey(key))),
      ];
      await tester.pumpWidget(_app(const _Pair(raw: true)));
      final before = rects();
      final rowBefore = tester.getSize(find.byType(Row).last);

      await tester.pumpWidget(_app(const _Pair()));
      expect(rects(), before);
      expect(tester.getSize(find.byType(Row).last), rowBefore);

      await _tab(tester);
      expect(shownFocusRing(tester, _appSwitch(_first)), isNotNull);
      expect(rects(), before);
    });

    testWidgets('a tight constraint reaches the switch as it always did', (
      tester,
    ) async {
      Widget tight(bool raw) => _app(
        SizedBox(
          width: 52,
          child: raw
              ? Switch(key: _first, value: true, onChanged: (_) {})
              : AppSwitch(switchKey: _first, value: true, onChanged: (_) {}),
        ),
      );
      await tester.pumpWidget(tight(true));
      final raw = tester.getRect(find.byKey(_first));
      await tester.pumpWidget(tight(false));
      expect(tester.getRect(find.byKey(_first)), raw);
    });

    testWidgets('Tab order is the order of the switches; wrapper no stop', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair()));
      final seen = <Key?>[];
      for (var i = 0; i < 3; i++) {
        await _tab(tester);
        for (final key in [_first, _second]) {
          if (hasFocusInside(tester, find.byKey(key))) seen.add(key);
        }
      }
      expect(seen, [_first, _second, _first]);
    });

    testWidgets('Space toggles the focused switch once', (tester) async {
      await tester.pumpWidget(_app(const _Pair()));
      await _tab(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(tester.widget<Switch>(find.byKey(_first)).value, isTrue);
      expect(tester.widget<Switch>(find.byKey(_second)).value, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(tester.widget<Switch>(find.byKey(_first)).value, isFalse);
    });

    testWidgets('a held Space toggles once, not with every repeat', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair()));
      await _tab(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(tester.widget<Switch>(find.byKey(_first)).value, isTrue);
    });

    testWidgets('a disabled switch takes no focus and shows no ring', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const _Pair(secondEnabled: false)));
      await _tab(tester);
      expect(hasFocusInside(tester, find.byKey(_first)), isTrue);
      await _tab(tester);
      expect(hasFocusInside(tester, find.byKey(_second)), isFalse);
      expect(shownFocusRing(tester, _appSwitch(_second)), isNull);
    });

    testWidgets('fitHeight scales the switch and the ring follows its track', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          AppSwitch(
            switchKey: _first,
            fitHeight: 24,
            value: true,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (_) {},
          ),
        ),
      );
      expect(tester.getSize(find.byType(AppSwitch)).height, 24);
      await _tab(tester);
      final ring = shownFocusRing(tester, find.byType(AppSwitch))!;
      expect(ring.distance, 2);
      final track = tester.getRect(
        find.descendant(
          of: find.byType(AppSwitch),
          matching: find.byType(FocusRing),
        ),
      );
      expect(track.center, tester.getCenter(find.byType(AppSwitch)));
      // The scaled track is 31.2 x 19.2; the ring is laid on whole pixels.
      expect(track.size, const Size(32, 20));
      expect(ring.radius, 10);
      for (final edge in [track.left, track.top, track.right, track.bottom]) {
        expect(edge, edge.roundToDouble(), reason: 'a whole-pixel edge');
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
