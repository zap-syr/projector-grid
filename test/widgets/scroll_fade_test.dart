import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';

void main() {
  test('UI-R-122 a fade is at most a sixth of a short viewport', () {
    // Discover at 800 x 600: a 77 px list keeps its middle rows clear.
    expect(ScrollFade.fadeFraction(24, 77) * 77, closeTo(77 / 6, 1e-9));
    expect(ScrollFade.fadeFraction(24, 77) * 2, lessThan(0.5));
  });

  test('UI-R-122 no change at normal heights', () {
    expect(ScrollFade.fadeFraction(24, 600), closeTo(0.04, 1e-9));
    expect(ScrollFade.fadeFraction(24, 144), closeTo(1 / 6, 1e-9));
    expect(ScrollFade.fadeFraction(24, 0), 1 / 6);
  });

  group('room for a ring past the list', () {
    const room = 4.0;
    const margin = 10.0;
    final boundary = GlobalKey();
    late ScrollController scroll;

    setUp(() => scroll = ScrollController());
    tearDown(() => scroll.dispose());

    /// A 100 x 100 list in a 10 px margin; its one item is solid and paints
    /// [room] px past its own box on every side, as a ringed control does.
    Widget page({double room = room}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: boundary,
          child: SizedBox(
            width: 100 + 2 * margin,
            height: 100 + 2 * margin,
            child: Padding(
              padding: const EdgeInsets.all(margin),
              child: ScrollFade(
                room: room,
                extent: 20,
                child: ListView(
                  controller: scroll,
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.zero,
                  children: [
                    SizedBox(
                      height: 400,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: -room,
                            top: -room,
                            right: -room,
                            bottom: -room,
                            child: const ColoredBox(color: Color(0xFFFF0000)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    /// The alpha of the pixel at [x], [y] px from the list's top left.
    Future<int> alphaAt(WidgetTester tester, double x, double y) async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = (await tester.runAsync(render.toImage))!;
      final data = (await tester.runAsync(image.toByteData))!;
      final px = (margin + x).round();
      final py = (margin + y).round();
      return data.getUint8((py * image.width + px) * 4 + 3);
    }

    testWidgets('the list keeps its own size and the room is paint only', (
      tester,
    ) async {
      await tester.pumpWidget(page());
      final withRoom = tester.getRect(find.byType(ListView));
      await tester.pumpWidget(page(room: 0));
      expect(tester.getRect(find.byType(ListView)), withRoom);
      expect(withRoom.size, const Size(100, 100));
    });

    testWidgets('at the top the room is painted, scrolled it is not', (
      tester,
    ) async {
      await tester.pumpWidget(page());
      // Not scrolled: nothing fades above, so the 4 px over the list show.
      expect(await alphaAt(tester, 50, -2), 255);
      expect(await alphaAt(tester, -2, 50), 255);
      expect(await alphaAt(tester, 102, 50), 255);
      // Past the room nothing is painted.
      expect(await alphaAt(tester, 50, -6), 0);
      scroll.jumpTo(100);
      await tester.pump();
      // Scrolled: the top fades, so what lies above the list's edge is gone,
      // while the sides keep their room.
      expect(await alphaAt(tester, 50, -2), 0);
      expect(await alphaAt(tester, -2, 50), 255);
      // The bottom fades too, in the room as well.
      expect(await alphaAt(tester, 50, 102), 0);
      // The middle is whole.
      expect(await alphaAt(tester, 50, 50), 255);
    });

    testWidgets('at the end the room under the list is painted', (
      tester,
    ) async {
      await tester.pumpWidget(page());
      scroll.jumpTo(300);
      await tester.pump();
      expect(await alphaAt(tester, 50, 102), 255);
      expect(await alphaAt(tester, 50, -2), 0);
    });
  });
}
