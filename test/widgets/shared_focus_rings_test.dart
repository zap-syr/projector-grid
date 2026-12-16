import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/list_selection.dart';
import 'package:projector_grid/features/workspace/domain/multi_brightness.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/brightness_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/selection_checkbox.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/selection_header_control.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

/// The Mixed slider, the selection checkbox and the selection header control
/// draw the shared FocusRing: the look they had (a 2 px inside border, radius
/// 8), and, like tiles and tabs, no ring after a mouse press until a key.
void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  const sliderKey = ValueKey('mixed-slider-focus-ring');
  const checkKey = ValueKey('plain-checkbox');
  const headerCheckKey = ValueKey('header-checkbox');
  const elsewhere = ValueKey('elsewhere');

  Future<void> pumpHarness(WidgetTester tester, ThemeData theme) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  PercentSlider(
                    icon: Icons.wb_sunny_outlined,
                    title: 'Light output',
                    subtitle: 'Brightness',
                    value: 50,
                    onCommit: (_) {},
                    mixed: const LevelSpread(40, 60, [40, 60]),
                    onShift: (_) {},
                  ),
                  SelectionCheckbox(
                    key: checkKey,
                    value: false,
                    onTap: (range, {byKey = false}) {},
                  ),
                  SelectionHeaderControl<int>(
                    checkboxKey: headerCheckKey,
                    level: SelectionLevel.none,
                    all: const SelectionMenuEntry(
                      value: 0,
                      label: 'Select all',
                      count: 3,
                    ),
                    filters: const [],
                    onToggle: () {},
                    onPick: (_) {},
                    onClear: () {},
                  ),
                  const SizedBox(
                    key: elsewhere,
                    width: 80,
                    height: 24,
                    child: ColoredBox(color: Colors.transparent),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  Future<void> clickElsewhere(WidgetTester tester) async {
    await tester.tap(find.byKey(elsewhere), kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  bool within(Finder inner) {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null || inner.evaluate().isEmpty) return false;
    final element = inner.evaluate().first;
    var found = focus == element;
    focus.visitAncestorElements((a) {
      if (a == element) found = true;
      return !found;
    });
    return found;
  }

  Future<void> tabTo(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 12 && !within(target); i++) {
      await tab(tester);
    }
    expect(within(target), isTrue);
  }

  /// The three controls with the focus finder each one's ring is checked by.
  final controls = <String, (Finder ring, Finder focus)>{
    'the Mixed slider': (find.byKey(sliderKey), find.byType(Slider)),
    'the selection checkbox': (find.byKey(checkKey), find.byKey(checkKey)),
    'the selection header checkbox': (
      find.byKey(const ValueKey('selection-part-check')),
      find.byKey(headerCheckKey),
    ),
    'the selection header arrow': (
      find.byKey(const ValueKey('selection-part-arrow')),
      find.byKey(const ValueKey('selection-menu-arrow')),
    ),
  };

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    final name = theme.brightness.name;
    for (final entry in controls.entries) {
      final label = entry.key;
      final (ring, focus) = entry.value;

      testWidgets('$label shows its ring on keyboard focus ($name)', (
        tester,
      ) async {
        await pumpHarness(tester, theme);
        expect(shownFocusRing(tester, ring), isNull);
        await tabTo(tester, focus);
        final shown = shownFocusRing(tester, ring);
        expect(shown, isNotNull);
        // The look it had: 2 px primary inside the box, radius 8; the
        // header's arrow rings its 22 x 28 part with a round end, radius 11.
        final radius = label == 'the selection header arrow' ? 11.0 : 8.0;
        expect(shown!.radius, radius);
        expect(shown.outside, isFalse);
        expect(shown.distance, 0);
        expect(FocusRing.width, 2);
        final paint = find
            .descendant(
              of: find.byWidget(shown),
              matching: find.byType(CustomPaint),
            )
            .first;
        final box = tester.getSize(find.byWidget(shown));
        // Painted on its own canvas: the control's own drawing (a slider's
        // track) would come first on the widget's canvas.
        final canvas = TestRecordingCanvas();
        tester.widget<CustomPaint>(paint).foregroundPainter!.paint(canvas, box);
        final draws = canvas.invocations.where(
          (i) => i.invocation.memberName == #drawRRect,
        );
        expect(draws, hasLength(1));
        final args = draws.single.invocation.positionalArguments;
        // Centre line of the 2 px inside border: outer radius r, inner r - 2.
        // Only the Mixed slider's stands 4 px out on each side (its end dots
        // reach the track's ends, UI-R-159), never taller.
        final out = label == 'the Mixed slider' ? 4.0 : 0.0;
        expect(shown.horizontalOutset, out);
        final inside = (Offset.zero & box).deflate(1);
        expect(
          args[0],
          RRect.fromRectAndRadius(
            Rect.fromLTRB(
              inside.left - out,
              inside.top,
              inside.right + out,
              inside.bottom,
            ),
            Radius.circular(radius - 1),
          ),
        );
        final p = args[1] as Paint;
        expect(p.color.toARGB32(), theme.colorScheme.primary.toARGB32());
        expect(p.strokeWidth, 2);
        expect(p.style, PaintingStyle.stroke);
      });

      testWidgets('$label hides its ring after a mouse click elsewhere '
          '($name)', (tester) async {
        await pumpHarness(tester, theme);
        await tabTo(tester, focus);
        expect(shownFocusRing(tester, ring), isNotNull);
        await clickElsewhere(tester);
        expect(shownFocusRing(tester, ring), isNull);
      });

      testWidgets('$label shows the ring again on the next key ($name)', (
        tester,
      ) async {
        await pumpHarness(tester, theme);
        await tabTo(tester, focus);
        await clickElsewhere(tester);
        expect(shownFocusRing(tester, ring), isNull);
        // A key none of them handles: the focus stays, the ring returns.
        expect(within(focus), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.pump();
        expect(within(focus), isTrue);
        expect(shownFocusRing(tester, ring), isNotNull);
      });

      testWidgets('$label keeps its size and position with the ring on and '
          'off ($name)', (tester) async {
        await pumpHarness(tester, theme);
        final sizes = {
          for (final f in [ring, find.byType(PercentSlider)])
            f: tester.getRect(f.first),
        };
        final scroll = tester.getRect(find.byType(Column).first);
        await tabTo(tester, focus);
        expect(shownFocusRing(tester, ring), isNotNull);
        for (final e in sizes.entries) {
          expect(tester.getRect(e.key.first), e.value);
        }
        expect(tester.getRect(find.byType(Column).first), scroll);
        await clickElsewhere(tester);
        expect(shownFocusRing(tester, ring), isNull);
        for (final e in sizes.entries) {
          expect(tester.getRect(e.key.first), e.value);
        }
        expect(tester.getRect(find.byType(Column).first), scroll);
      });
    }
  }
}
