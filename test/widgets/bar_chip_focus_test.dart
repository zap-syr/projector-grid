import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/bar_chip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _selected = ValueKey('selected');
const _one = ValueKey('one');
const _two = ValueKey('two');
const _off = ValueKey('off');

Widget _chips({ThemeData? theme, double height = BarChip.defaultHeight}) =>
    MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      home: Scaffold(
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              BarChip(
                key: _selected,
                height: height,
                selected: true,
                onPressed: () {},
                children: const [Text('Selected')],
              ),
              BarChip(
                key: _one,
                height: height,
                selected: false,
                onPressed: () {},
                children: const [Text('One'), Text('3')],
              ),
              BarChip(
                key: _off,
                height: height,
                selected: false,
                onPressed: null,
                children: const [Text('Off')],
              ),
              BarChip(
                key: _two,
                height: height,
                selected: false,
                onPressed: () {},
                children: const [Text('Two')],
              ),
            ],
          ),
        ),
      ),
    );

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    group('chip focus, ${theme.brightness.name}', () {
      testWidgets('Tab rings the chips that can be pressed, one at a time', (
        tester,
      ) async {
        await tester.pumpWidget(_chips(theme: theme));
        for (final key in [_selected, _one, _off, _two]) {
          expect(shownFocusRing(tester, find.byKey(key)), isNull);
        }
        await _tab(tester);
        // The selected chip and the dimmed one take no focus.
        expect(shownFocusRing(tester, find.byKey(_one)), isNotNull);
        expect(shownFocusRing(tester, find.byKey(_two)), isNull);
        await _tab(tester);
        expect(shownFocusRing(tester, find.byKey(_one)), isNull);
        expect(shownFocusRing(tester, find.byKey(_two)), isNotNull);
        expect(shownFocusRing(tester, find.byKey(_selected)), isNull);
        expect(shownFocusRing(tester, find.byKey(_off)), isNull);
      });

      testWidgets('a mouse click leaves no ring', (tester) async {
        await tester.pumpWidget(_chips(theme: theme));
        await _tab(tester);
        expect(shownFocusRing(tester, find.byKey(_one)), isNotNull);
        await tester.tap(find.byKey(_two), kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(shownFocusRing(tester, find.byKey(_one)), isNull);
        expect(shownFocusRing(tester, find.byKey(_two)), isNull);
      });
    });
  }

  testWidgets('the ring is a pill outside the chip, whatever its height', (
    tester,
  ) async {
    for (final height in [32.0, 30.0]) {
      // A fresh tree: the focus of the last round is gone.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_chips(height: height));
      await _tab(tester);
      final ring = shownFocusRing(tester, find.byKey(_one))!;
      expect(ring.outside, isTrue);
      expect(ring.distance, 2);
      expect(tester.getSize(find.byKey(_one)).height, height);
      expect(ring.radius, height / 2);
    }
  });

  testWidgets('the InkWell has no focus fill and the chips keep their rects', (
    tester,
  ) async {
    await tester.pumpWidget(_chips());
    final before = [
      for (final key in [_selected, _one, _off, _two])
        tester.getRect(find.byKey(key)),
    ];
    for (final key in [_one, _two]) {
      expect(
        tester
            .widget<InkWell>(
              find.descendant(
                of: find.byKey(key),
                matching: find.byType(InkWell),
              ),
            )
            .focusColor,
        Colors.transparent,
      );
    }
    await _tab(tester);
    expect(shownFocusRing(tester, find.byKey(_one)), isNotNull);
    expect([
      for (final key in [_selected, _one, _off, _two])
        tester.getRect(find.byKey(key)),
    ], before);
  });
}
