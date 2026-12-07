import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/brightness_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dashed_border.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  Future<void> pumpTiles(
    WidgetTester tester, {
    int? partialCount,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.darkTheme
            : AppTheme.lightTheme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: ModeTileRow<int>(
                height: 60,
                selected: 1,
                onSelected: (_) {},
                tiles: [
                  ModeTileData(
                    value: 0,
                    icon: Icons.wb_sunny_outlined,
                    label: 'Normal',
                    partialCount: partialCount,
                  ),
                  const ModeTileData(
                    value: 1,
                    icon: Icons.eco_outlined,
                    label: 'Eco',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder ringPaint(Finder tile) => find
      .descendant(
        of: find.descendant(of: tile, matching: find.byType(FocusRing)),
        matching: find.byType(CustomPaint),
      )
      .first;

  bool ringShown(WidgetTester tester, Finder tile) =>
      tester.widget<CustomPaint>(ringPaint(tile)).foregroundPainter != null;

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  group('mode tile focus ring', () {
    testWidgets('mode tile shows a primary focus ring on keyboard focus', (
      tester,
    ) async {
      await pumpTiles(tester);
      final first = find.byType(ModeTile).first;
      final before = tester.getRect(first);
      expect(ringShown(tester, first), isFalse);

      await tab(tester);

      expect(ringShown(tester, first), isTrue);
      expect(tester.getRect(first), before);
      final size = before.size;
      final primary = Theme.of(tester.element(first)).colorScheme.primary;
      // 2 px stroke after a 2 px gap, outside the tile (2 to 4 px out): the
      // centre line is 3 px out, the tile's 10 px corner plus that.
      expect(
        tester.renderObject(ringPaint(first)),
        paints..rrect(
          rrect: RRect.fromRectAndRadius(
            (Offset.zero & size).inflate(3),
            const Radius.circular(13),
          ),
          color: primary,
          strokeWidth: 2,
          style: PaintingStyle.stroke,
        ),
      );
      // The InkWell's own focus fill is gone.
      expect(
        tester.widget<InkWell>(find.byType(InkWell).first).focusColor,
        (Colors.transparent),
      );
    });

    testWidgets('mode tile shows the ring in the light theme too', (
      tester,
    ) async {
      await pumpTiles(tester, brightness: Brightness.light);
      await tab(tester);
      expect(ringShown(tester, find.byType(ModeTile).first), isTrue);
    });

    testWidgets('mode tile shows no ring after a mouse click', (tester) async {
      await pumpTiles(tester);
      final first = find.byType(ModeTile).first;
      await tester.tap(first, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(ringShown(tester, first), isFalse);
      expect(ringShown(tester, find.byType(ModeTile).last), isFalse);

      // The next key press still brings it in.
      await tab(tester);
      expect(ringShown(tester, first), isTrue);
    });

    testWidgets('mode tile drops the ring in touch highlight mode', (
      tester,
    ) async {
      await pumpTiles(tester);
      final first = find.byType(ModeTile).first;
      await tab(tester);
      expect(ringShown(tester, first), isTrue);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pump();
      expect(ringShown(tester, first), isFalse);
    });

    testWidgets('dashed mode tile shows the ring too', (tester) async {
      await pumpTiles(tester, partialCount: 3);
      final first = find.byType(ModeTile).first;
      expect(
        find.descendant(of: first, matching: find.byType(DashedBorder)),
        findsOneWidget,
      );
      final before = tester.getRect(first);
      await tab(tester);
      expect(ringShown(tester, first), isTrue);
      expect(tester.getRect(first), before);
    });

    testWidgets('a disabled mode tile takes no focus and shows no ring', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 200,
                height: 60,
                child: ModeTile(
                  icon: Icons.eco_outlined,
                  label: 'Eco',
                  selected: false,
                  onTap: null,
                ),
              ),
            ),
          ),
        ),
      );
      await tab(tester);
      expect(ringShown(tester, find.byType(ModeTile)), isFalse);
    });
  });

  group('step button tooltip', () {
    Future<void> pumpSlider(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: Dialog(
                child: SizedBox(
                  width: 480,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: PercentSlider(
                      icon: Icons.light_mode_outlined,
                      title: 'Light output',
                      subtitle: 'Lamp power',
                      value: 50,
                      onCommit: (_) {},
                      onStep: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Future<TestGesture> hover(WidgetTester tester, Finder target) async {
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      await g.moveTo(tester.getCenter(target));
      await tester.pump();
      return g;
    }

    testWidgets('step button tooltip is the app tooltip', (tester) async {
      await pumpSlider(tester);
      final plus = find.byType(StepButton).last;
      await hover(tester, plus);

      expect(find.byType(TooltipBubble), findsOneWidget);
      expect(find.text('Increase by 0.1%'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(StepButton),
          matching: find.byType(Tooltip),
        ),
        findsNothing,
      );
      expect(
        tester.widget<IconButton>(find.byType(IconButton).last).tooltip,
        isNull,
      );
      // Below the button.
      expect(
        tester.getTopLeft(find.byType(TooltipBubble)).dy,
        greaterThan(tester.getBottomLeft(plus).dy),
      );
    });

    testWidgets('step button tooltip hides while pressed until the pointer '
        'leaves', (tester) async {
      await pumpSlider(tester);
      final plus = find.byType(StepButton).last;
      final g = await hover(tester, plus);
      expect(find.byType(TooltipBubble), findsOneWidget);

      await g.down(tester.getCenter(plus));
      await tester.pump();
      expect(find.byType(TooltipBubble), findsNothing);

      // Held past the repeat delay, then released inside the button.
      await tester.pump(StepButton.holdDelay);
      await tester.pump(StepButton.repeatInterval * 5);
      expect(find.byType(TooltipBubble), findsNothing);
      await g.up();
      await tester.pump();
      expect(find.byType(TooltipBubble), findsNothing);
      await g.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(find.byType(TooltipBubble), findsNothing);

      // Leaving and coming back shows it again.
      await g.moveTo(Offset.zero);
      await tester.pump();
      await g.moveTo(tester.getCenter(plus));
      await tester.pump();
      expect(find.byType(TooltipBubble), findsOneWidget);
    });

    testWidgets('step button tooltip stays inside the dialog', (tester) async {
      await pumpSlider(tester);
      final surface = tester.getRect(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(PhysicalShape),
            )
            .first,
      );

      final plusGesture = await hover(tester, find.byType(StepButton).last);
      final plusBubble = tester.getRect(find.byType(TooltipBubble));
      expect(plusBubble.right, lessThanOrEqualTo(surface.right));
      await plusGesture.moveTo(Offset.zero);
      await tester.pump();
      expect(find.byType(TooltipBubble), findsNothing);

      await plusGesture.moveTo(tester.getCenter(find.byType(StepButton).first));
      await tester.pump();
      final minusBubble = tester.getRect(find.byType(TooltipBubble));
      expect(minusBubble.left, greaterThanOrEqualTo(surface.left));
      expect(find.text('Decrease by 0.1%'), findsOneWidget);
    });

    testWidgets(
      'step button still steps once per click and repeats when held',
      (tester) async {
        final steps = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Center(child: StepButton.plus(onStep: steps.add)),
            ),
          ),
        );
        final button = find.byType(StepButton);

        await tester.tap(button, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(steps, [1]);

        steps.clear();
        final g = await tester.startGesture(
          tester.getCenter(button),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(StepButton.holdDelay);
        await tester.pump(StepButton.repeatInterval * 5);
        await g.up();
        await tester.pump();
        expect(steps.first, 1);
        expect(steps.length, greaterThan(3));
        final count = steps.length;
        await tester.pump(const Duration(seconds: 1));
        expect(steps.length, count, reason: 'stops on release');

        steps.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(steps, [1]);
      },
    );
  });

  testWidgets('material tooltip text uses the app font', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      Theme.of(context).tooltipTheme.textStyle?.fontFamily,
      AppTheme.fontFamily,
    );
  });
}
