import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  /// The rings that paint something right now, in the tree order.
  List<Finder> shownRings(WidgetTester tester, Finder within) {
    final rings = find.descendant(of: within, matching: find.byType(FocusRing));
    final out = <Finder>[];
    for (var i = 0; i < rings.evaluate().length; i++) {
      final ring = rings.at(i);
      final paint = find
          .descendant(of: ring, matching: find.byType(CustomPaint))
          .first;
      if (tester.widget<CustomPaint>(paint).foregroundPainter != null) {
        out.add(ring);
      }
    }
    return out;
  }

  group('mode tile ring is painted outside, not clipped', () {
    testWidgets('a tile in a padded scroll body shows the whole ring', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: RepaintBoundary(
              key: boundary,
              child: SingleChildScrollView(
                // The 20 px under a dialog body's top edge.
                padding: const EdgeInsets.all(20),
                child: ModeTileRow<int>(
                  height: 60,
                  selected: 0,
                  onSelected: (_) {},
                  tiles: const [
                    ModeTileData(
                      value: 0,
                      icon: Icons.eco_outlined,
                      label: 'A',
                    ),
                    ModeTileData(
                      value: 1,
                      icon: Icons.eco_outlined,
                      label: 'B',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tab(tester); // onto the first tile
      final rings = shownRings(tester, find.byType(ModeTile));
      expect(rings, hasLength(1));

      final origin = tester.getTopLeft(find.byKey(boundary));
      final primary = AppTheme.darkTheme.colorScheme.primary;

      late ByteData bytes;
      late int width;
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        width = image.width;
        bytes = (await image.toByteData())!;
      });
      Color at(double x, double y) {
        final o = (y.floor() * width + x.floor()) * 4;
        return Color.fromARGB(
          bytes.getUint8(o + 3),
          bytes.getUint8(o),
          bytes.getUint8(o + 1),
          bytes.getUint8(o + 2),
        );
      }

      final focusedTile = find.ancestor(
        of: rings.single,
        matching: find.byType(ModeTile),
      );
      final r = tester.getRect(focusedTile).shift(-origin);
      // At 20 px in, the whole 4 px of ring is inside the body.
      expect(r.top, 20);
      // Ring pixels: 2 to 4 px outside the edge (3 px out is mid-stroke);
      // the 2 px gap and the tile edge are not the ring colour.
      expect(at(r.center.dx, r.top - 3), primary);
      expect(at(r.center.dx, r.bottom + 2.5), primary);
      expect(at(r.left - 3, r.center.dy), primary);
      expect(at(r.center.dx, r.top - 1), isNot(primary));
    });
  });

  group('ring hides after a pointer press until a key', () {
    testWidgets('Tab onto a tile, click another: no ring; Tab: next tile', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: ModeTileRow<int>(
                  height: 60,
                  selected: null,
                  onSelected: (_) {},
                  tiles: [
                    for (var i = 0; i < 3; i++)
                      ModeTileData(
                        value: i,
                        icon: Icons.eco_outlined,
                        label: 'T$i',
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final tiles = find.byType(ModeTile);
      await tab(tester);
      expect(shownRings(tester, tiles), hasLength(1));
      expect(
        find.descendant(of: tiles.at(0), matching: find.byType(FocusRing)),
        findsOneWidget,
      );
      expect(shownRings(tester, tiles.at(0)), hasLength(1));

      await tester.tap(tiles.at(2), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(shownRings(tester, tiles), isEmpty);

      await tab(tester);
      final shown = shownRings(tester, tiles);
      expect(shown, hasLength(1));
      expect(shownRings(tester, tiles.at(1)), hasLength(1));
    });

    testWidgets('a segmented tab follows the same rule', (tester) async {
      await pumpStrip(tester);
      final strip = find.byType(SegmentedTabs<int>);
      await tab(tester);
      expect(shownRings(tester, strip), hasLength(1));
      await tester.tap(
        find.byType(InkWell).last,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(shownRings(tester, strip), isEmpty);
      await tab(tester);
      expect(shownRings(tester, strip), hasLength(1));
    });

    testWidgets('a pointer route and a key handler live only while rings do', (
      tester,
    ) async {
      await pumpStrip(tester);
      await tab(tester);
      await tester.pumpWidget(const SizedBox());
      // No ring left: a press and a key are not routed to a disposed state.
      await tester.tapAt(Offset.zero, kind: PointerDeviceKind.mouse);
      await tab(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('segmented tab ring', () {
    final strips = <String, Widget Function()>{
      'text': () => SegmentedTabs<int>(
        tabs: [
          for (var i = 0; i < 3; i++)
            SegmentedTab(value: i, label: 'Tab $i', icon: Icons.tune),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
      'icon only 40': () => SegmentedTabs<int>(
        iconOnly: true,
        short: false,
        expand: false,
        tabs: [
          for (var i = 0; i < 3; i++)
            SegmentedTab(value: i, label: 'Tab $i', icon: Icons.tune),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
      'icon only 32': () => SegmentedTabs<int>(
        iconOnly: true,
        expand: false,
        tabs: [
          for (var i = 0; i < 3; i++)
            SegmentedTab(value: i, label: 'Tab $i', icon: Icons.tune),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
      'dense': () => SegmentedTabs<int>(
        dense: true,
        tabs: [
          for (var i = 0; i < 3; i++) SegmentedTab(value: i, label: 'PC-$i'),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
      'content': () => SegmentedTabs<int>(
        tabs: [
          for (var i = 0; i < 3; i++)
            SegmentedTab(
              value: i,
              label: 'Unit $i',
              content: (context, selected) => Text('U$i'),
            ),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
    };

    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      for (final entry in strips.entries) {
        testWidgets(
          'a focused ${entry.key} tab shows the ring, ${theme.brightness.name}',
          (tester) async {
            await pumpStrip(tester, strip: entry.value(), theme: theme);
            final strip = find.byType(SegmentedTabs<int>);
            final stripBefore = tester.getRect(strip);
            final tabsBefore = [
              for (final i in [0, 1, 2])
                tester.getRect(find.byType(InkWell).at(i)),
            ];
            await tab(tester);
            final shown = shownRings(tester, strip);
            expect(shown, hasLength(1));
            // The second tab (the first is selected and takes no focus).
            expect(
              tester.getRect(
                find.descendant(
                  of: shown.single,
                  matching: find.byType(InkWell),
                ),
              ),
              tabsBefore[1],
            );
            expect(tester.getRect(strip), stripBefore);
            expect([
              for (final i in [0, 1, 2])
                tester.getRect(find.byType(InkWell).at(i)),
            ], tabsBefore);
            // No focus fill besides the ring.
            expect(
              tester.widget<InkWell>(find.byType(InkWell).at(1)).focusColor,
              Colors.transparent,
            );
          },
        );
      }
    }
  });
}

Future<void> pumpStrip(
  WidgetTester tester, {
  Widget? strip,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            child:
                strip ??
                SegmentedTabs<int>(
                  tabs: [
                    for (var i = 0; i < 3; i++)
                      SegmentedTab(value: i, label: 'Tab $i'),
                  ],
                  selected: 0,
                  onChanged: (_) {},
                ),
          ),
        ),
      ),
    ),
  );
}
