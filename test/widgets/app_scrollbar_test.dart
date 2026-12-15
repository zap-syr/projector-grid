import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';

import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

/// A 300 x 200 list of 20 rows, wrapped in the bar under test. [material]
/// builds the stock bar to compare against.
Widget _list({
  required bool material,
  required ScrollController controller,
  Brightness brightness = Brightness.dark,
  bool visible = true,
  double? thickness,
}) {
  final list = ListView.builder(
    controller: controller,
    itemExtent: 40,
    itemCount: 20,
    itemBuilder: (_, i) => Text('row $i'),
  );
  return MaterialApp(
    theme: windowsTheme(brightness),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: ScrollConfiguration(
          behavior: const ScrollBehavior().copyWith(scrollbars: false),
          child: SizedBox(
            width: 300,
            height: 200,
            child: material
                ? Scrollbar(
                    controller: controller,
                    thumbVisibility: visible,
                    thickness: thickness,
                    child: list,
                  )
                : AppScrollbar(
                    controller: controller,
                    thumbVisibility: visible,
                    thickness: thickness,
                    child: list,
                  ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  useTempConfigDir();

  group('a thumb that is always visible', () {
    testWidgets('is at full opacity on the first frame, unlike Material', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final full = argbOf(
        AppScrollbar.thumbColors(windowsTheme(Brightness.dark).colorScheme)
            .idle,
      );

      await tester.pumpWidget(_list(material: false, controller: controller));
      await tester.pump();
      expect(
        argbOf(paintedThumb(tester, find.byType(AppScrollbar))!.color),
        full,
      );

      // The stock bar is still fading in a moment later.
      await tester.pumpWidget(_list(material: true, controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 144));
      expect(
        argbOf(paintedThumb(tester, find.byType(Scrollbar))!.color),
        isNot(full),
      );
    });

    testWidgets('appears and disappears at once with its flag', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _list(material: false, controller: controller, visible: false),
      );
      await tester.pump();
      expect(paintedThumb(tester, find.byType(AppScrollbar)), isNull);

      await tester.pumpWidget(
        _list(material: false, controller: controller, visible: true),
      );
      await tester.pump();
      final shown = paintedThumb(tester, find.byType(AppScrollbar));
      expect(shown, isNotNull);
      expect(
        argbOf(shown!.color),
        argbOf(
          AppScrollbar.thumbColors(windowsTheme(Brightness.dark).colorScheme)
              .idle,
        ),
      );

      await tester.pumpWidget(
        _list(material: false, controller: controller, visible: false),
      );
      await tester.pump();
      expect(paintedThumb(tester, find.byType(AppScrollbar)), isNull);
    });

    testWidgets('a nested pair paints both thumbs, each on its own axis', (
      tester,
    ) async {
      final vertical = ScrollController();
      final horizontal = ScrollController();
      addTearDown(vertical.dispose);
      addTearDown(horizontal.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: windowsTheme(Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ScrollConfiguration(
                behavior: const ScrollBehavior().copyWith(scrollbars: false),
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: AppScrollbar(
                    controller: vertical,
                    thumbVisibility: true,
                    notificationPredicate: (n) => n.depth == 1,
                    child: AppScrollbar(
                      controller: horizontal,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: horizontal,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: 900,
                          child: ListView.builder(
                            controller: vertical,
                            itemExtent: 40,
                            itemCount: 20,
                            itemBuilder: (_, i) => Text('row $i'),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final outer = paintedThumb(tester, find.byType(AppScrollbar).first);
      final inner = paintedThumb(tester, find.byType(AppScrollbar).last);
      expect(outer, isNotNull);
      expect(inner, isNotNull);
      expect(outer!.rrect.height, greaterThan(outer.rrect.width));
      expect(inner!.rrect.width, greaterThan(inner.rrect.height));
    });
  });

  group('look parity with the Material bar', () {
    for (final brightness in Brightness.values) {
      Future<(PaintedThumb, PaintedThumb)> pair(
        WidgetTester tester,
        Future<void> Function(Finder bar) act, {
        double? thickness,
      }) async {
        final results = <PaintedThumb>[];
        for (final material in [true, false]) {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _list(
              material: material,
              controller: controller,
              brightness: brightness,
              thickness: thickness,
            ),
          );
          // Lets the Material bar finish its own fade-in.
          await tester.pumpAndSettle();
          final bar = find.byType(material ? Scrollbar : AppScrollbar);
          await act(bar);
          results.add(paintedThumb(tester, bar)!);
        }
        return (results[0], results[1]);
      }

      void expectSame((PaintedThumb, PaintedThumb) p) {
        expect(p.$2.rrect, p.$1.rrect);
        expect(argbOf(p.$2.color), argbOf(p.$1.color));
      }

      testWidgets('at rest, $brightness', (tester) async {
        final p = await pair(tester, (_) async {});
        expectSame(p);
        // The values themselves, not only their agreement.
        expect(p.$2.rrect.width, 8);
        expect(p.$2.rrect.tlRadiusX, 8);
        expect(p.$2.rrect.right, 300 - 2);
        final scheme = windowsTheme(brightness).colorScheme;
        expect(
          argbOf(p.$2.color),
          argbOf(AppScrollbar.thumbColors(scheme).idle),
        );
      });

      testWidgets('with a custom thickness, $brightness', (tester) async {
        final p = await pair(tester, (_) async {}, thickness: 10);
        expectSame(p);
        expect(p.$2.rrect.width, 10);
      });

      testWidgets('on hover, $brightness', (tester) async {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        var added = false;
        final p = await pair(tester, (bar) async {
          // The same pointer serves both trees, starting off the thumb.
          if (added) {
            await mouse.moveTo(const Offset(150, 150));
          } else {
            await mouse.addPointer(location: const Offset(150, 150));
            added = true;
          }
          await tester.pump();
          await mouse.moveTo(paintedThumb(tester, bar)!.rrect.center);
          // The first frame delivers the hover, the next ones run the colour
          // animation.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        });
        expectSame(p);
        final scheme = windowsTheme(brightness).colorScheme;
        expect(
          argbOf(p.$2.color),
          argbOf(AppScrollbar.thumbColors(scheme).hover),
        );
      });

      testWidgets('while dragged, $brightness', (tester) async {
        final p = await pair(tester, (bar) async {
          final mouse = await tester.startGesture(
            paintedThumb(tester, bar)!.rrect.center,
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.up);
          await tester.pump(const Duration(milliseconds: 300));
        });
        expectSame(p);
        final scheme = windowsTheme(brightness).colorScheme;
        expect(
          argbOf(p.$2.color),
          argbOf(AppScrollbar.thumbColors(scheme).drag),
        );
      });
    }

    testWidgets('the thumb drags the list', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_list(material: false, controller: controller));
      await tester.pump();
      final gesture = await tester.startGesture(
        paintedThumb(tester, find.byType(AppScrollbar))!.rrect.center,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, 40));
      await gesture.up();
      await tester.pump();
      expect(controller.offset, greaterThan(0));
    });
  });
}
