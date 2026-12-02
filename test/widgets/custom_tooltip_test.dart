import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

void main() {
  /// A 400 x 300 window with a 40 x 20 anchor at ([x], [y]), whose tooltip
  /// is tall: [lines] lines of text in a bubble 100 px wide.
  Future<Rect> bubbleRect(
    WidgetTester tester, {
    required double y,
    required TooltipPlacement placement,
    int lines = 8,
  }) async {
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 180,
                top: y,
                child: CustomTooltip(
                  message: List.filled(lines, 'word').join('\n'),
                  placement: placement,
                  maxWidth: 100,
                  child: const SizedBox(width: 40, height: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(Offset(200, y + 10));
    await tester.pump();
    return tester.getRect(find.byType(TooltipBubble));
  }

  Rect anchor(double y) => Rect.fromLTWH(180, y, 40, 20);

  testWidgets('placed above when it fits', (tester) async {
    final r = await bubbleRect(
      tester,
      y: 250,
      placement: TooltipPlacement.top,
      lines: 3,
    );
    expect(r.bottom, lessThanOrEqualTo(anchor(250).top));
  });

  testWidgets('placed below when asked and it fits', (tester) async {
    final r = await bubbleRect(
      tester,
      y: 20,
      placement: TooltipPlacement.bottom,
      lines: 3,
    );
    expect(r.top, greaterThanOrEqualTo(anchor(20).bottom));
  });

  testWidgets('asked for below near the bottom: flips above', (tester) async {
    final r = await bubbleRect(
      tester,
      y: 240,
      placement: TooltipPlacement.bottom,
    );
    expect(r.bottom, lessThanOrEqualTo(anchor(240).top));
    expect(r.top, greaterThanOrEqualTo(0));
  });

  testWidgets('asked for above near the top: flips below', (tester) async {
    final r = await bubbleRect(tester, y: 30, placement: TooltipPlacement.top);
    expect(r.top, greaterThanOrEqualTo(anchor(30).bottom));
    expect(r.bottom, lessThanOrEqualTo(300));
  });

  testWidgets('the arrow follows the side the bubble is on', (tester) async {
    await bubbleRect(tester, y: 30, placement: TooltipPlacement.top);
    // Flipped below: exactly one arrow has a size, and it is under the anchor.
    final arrows = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.size == const Size(12, 6),
    );
    final sized = [
      for (final e in arrows.evaluate())
        if (tester.getSize(find.byWidget(e.widget)) == const Size(12, 6))
          tester.getRect(find.byWidget(e.widget)),
    ];
    expect(sized, hasLength(1));
    expect(sized.single.top, greaterThanOrEqualTo(anchor(30).bottom));
  });

  testWidgets('a bubble that fits neither side stays in the window', (
    tester,
  ) async {
    final r = await bubbleRect(
      tester,
      y: 140,
      placement: TooltipPlacement.top,
      lines: 14,
    );
    expect(r.top, greaterThanOrEqualTo(0));
    expect(r.bottom, lessThanOrEqualTo(300));
  });
}
