import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_config_dir.dart';

/// UI-R-160: the Free grid icon buttons and links wear the shared focus ring
/// (or hide their focus underline) only while the keyboard moves focus.
void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  final boundary = GlobalKey();
  final other = GlobalKey();

  Future<void> pump(WidgetTester tester, ThemeData theme, Widget child) async {
    tester.view.physicalSize = const Size(400, 300);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundary,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 20,
                  children: [
                    child,
                    SizedBox(key: other, width: 40, height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  // A pixel at a fractional offset is blended a little with its neighbour.
  Matcher isColor(Color c) => predicate<Color>(
    (p) =>
        (p.r - c.r).abs() < 0.1 &&
        (p.g - c.g).abs() < 0.1 &&
        (p.b - c.b).abs() < 0.1,
    'is close to $c',
  );

  Future<void> key(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  Future<void> clickElsewhere(WidgetTester tester) async {
    await tester.tapAt(
      tester.getCenter(find.byKey(other)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  bool ringShown(WidgetTester tester) =>
      tester
          .widget<CustomPaint>(
            find
                .descendant(
                  of: find.byType(FocusRing),
                  matching: find.byType(CustomPaint),
                )
                .first,
          )
          .foregroundPainter !=
      null;

  Future<Color Function(double, double)> pixels(WidgetTester tester) async {
    late ByteData bytes;
    late int width;
    await tester.runAsync(() async {
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage();
      width = image.width;
      bytes = (await image.toByteData())!;
    });
    return (x, y) {
      final o = (y.floor() * width + x.floor()) * 4;
      return Color.fromARGB(
        bytes.getUint8(o + 3),
        bytes.getUint8(o),
        bytes.getUint8(o + 1),
        bytes.getUint8(o + 2),
      );
    };
  }

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    final name = theme.brightness.name;
    final primary = theme.colorScheme.primary;

    group('FreeGridIconButton, $name', () {
      Widget button({FreeGridToggle? toggle}) => FreeGridIconButton(
        icon: Icons.refresh,
        tooltip: 'Reload',
        onPressed: () {},
        toggle: toggle,
      );

      testWidgets('the ring is primary, 2 px, inside the circle', (
        tester,
      ) async {
        await pump(tester, theme, button());
        final rect = tester.getRect(find.byType(FreeGridIconButton));
        expect(rect.size, const Size.square(32));
        expect(ringShown(tester), isFalse);
        await tab(tester);
        expect(ringShown(tester), isTrue);
        // The size did not change with the ring.
        expect(tester.getRect(find.byType(FreeGridIconButton)), rect);

        final at = await pixels(tester);
        final origin = tester.getTopLeft(find.byKey(boundary));
        final r = rect.shift(-origin);
        // Mid-stroke, 1 px in from the edge on the four sides.
        expect(at(r.center.dx, r.top + 1), isColor(primary));
        expect(at(r.center.dx, r.bottom - 1), isColor(primary));
        expect(at(r.left + 1, r.center.dy), isColor(primary));
        expect(at(r.right - 1, r.center.dy), isColor(primary));
        // No fill of the focus colour inside the ring.
        expect(at(r.center.dx, r.top + 4), isNot(isColor(primary)));
        // Nothing painted outside the circle.
        expect(at(r.center.dx, r.top - 2), isNot(isColor(primary)));
      });

      testWidgets('no ring after a click elsewhere, back on the next key', (
        tester,
      ) async {
        await pump(tester, theme, button());
        await tab(tester);
        expect(ringShown(tester), isTrue);
        await clickElsewhere(tester);
        expect(ringShown(tester), isFalse);
        // A key that does not move focus brings the ring back on the stop.
        await key(tester);
        expect(ringShown(tester), isTrue);
      });

      testWidgets('a click on the button leaves no ring', (tester) async {
        await pump(tester, theme, button());
        await tester.tap(
          find.byType(FreeGridIconButton),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(ringShown(tester), isFalse);
      });

      testWidgets('the focus fill is off and the mixed outline stays', (
        tester,
      ) async {
        await pump(tester, theme, button(toggle: FreeGridToggle.mixed));
        expect(
          tester.widget<InkResponse>(find.byType(InkResponse)).focusColor,
          Colors.transparent,
        );
        final rect = tester.getRect(find.byType(FreeGridIconButton));
        final at = await pixels(tester);
        final origin = tester.getTopLeft(find.byKey(boundary));
        final r = rect.shift(-origin);
        // The 1.5 px mixed outline: primary 0.5 px in.
        expect(at(r.center.dx, r.top + 0.5), isColor(primary));
        await tab(tester);
        expect(ringShown(tester), isTrue);
        expect(tester.getRect(find.byType(FreeGridIconButton)), rect);
      });
    });

    group('FreeGridLink, $name', () {
      Widget link() => FreeGridLink(
        label: 'Show the point',
        style: const TextStyle(fontSize: 14),
        onTap: () {},
      );

      TextDecoration? decoration(WidgetTester tester) =>
          tester.widget<Text>(find.text('Show the point')).style!.decoration;

      testWidgets('underlined for keyboard focus, not after a click', (
        tester,
      ) async {
        await pump(tester, theme, link());
        final size = tester.getSize(find.byType(FreeGridLink));
        expect(decoration(tester), TextDecoration.none);
        await tab(tester);
        expect(decoration(tester), TextDecoration.underline);
        expect(tester.getSize(find.byType(FreeGridLink)), size);

        await clickElsewhere(tester);
        expect(decoration(tester), TextDecoration.none);

        await key(tester);
        expect(decoration(tester), TextDecoration.underline);
      });
    });
  }
}
