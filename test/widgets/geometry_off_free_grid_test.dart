import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/geometry_modes.dart';
import 'package:projector_grid/features/workspace/domain/geometry_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _ip = '10.0.0.1';
const _freeGridLine =
    'Shapes the image point by point on a grid. Bezier edges, memories '
    'PC-1 to PC-3.';

const _node = ProjectorNode(
  id: '1',
  name: 'PT-RQ25K',
  ipAddress: _ip,
  x: 0,
  y: 0,
);

/// The Off panel's mode cards: three on every model, a fourth Free Grid card
/// exactly when the Free Grid tile shows.
void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() {
    fake = FakeProtocolService()..rawResponses['QID'] = 'PT-RQ25K';
  });

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      container.dispose();
    });
  }

  Future<void> open(
    WidgetTester tester, {
    String? mids = 'MIDS1=0028:00:26',
    Size size = const Size(1920, 1080),
    ThemeData? theme,
  }) async {
    fake.rawResponses['QVX:MIDS1'] = mids;
    fake.rawResponses['QVX:GMMI0'] = 'GMMI0=+00000';
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    container.read(workspaceProvider.notifier).setNodes([_node]);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: const Scaffold(body: GeometryCorrectionDialog(node: _node)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  const names = ['keystone', 'curved', 'corner', 'free-grid'];
  Finder card(String n) => find.byKey(ValueKey('geometry-off-mode-card-$n'));
  List<String> shown() => [
    for (final n in names)
      if (card(n).evaluate().isNotEmpty) n,
  ];

  List<String> titlesIn(WidgetTester tester, String n) => [
    for (final t in tester.widgetList<Text>(
      find.descendant(of: card(n), matching: find.byType(Text)),
    ))
      t.data ?? '',
  ];

  Finder tileOf(String label) => find.byWidgetPredicate(
    (w) => w is ModeTile && w.label == label,
    description: 'tile $label',
  );

  group('which models get the fourth card', () {
    dialogTest('Free Grid support: four cards, Free Grid last', (tester) async {
      await open(tester);
      expect(shown(), names);
      final lefts = [for (final n in names) tester.getTopLeft(card(n)).dx];
      expect([...lefts]..sort(), lefts, reason: 'in order, left to right');
      expect(titlesIn(tester, 'free-grid'), ['Free Grid', _freeGridLine]);
    });

    dialogTest('a model without Free Grid: three cards', (tester) async {
      await open(tester, mids: 'MIDS1=0027:00:26');
      expect(shown(), ['keystone', 'curved', 'corner']);
    });

    dialogTest('no MIDS1 reply: three cards', (tester) async {
      await open(tester, mids: null);
      expect(shown(), ['keystone', 'curved', 'corner']);
    });

    dialogTest('an unusable format (diagnostics strip): three cards', (
      tester,
    ) async {
      await open(tester, mids: 'MIDS1=0024:00:30');
      expect(shown(), ['keystone', 'curved', 'corner']);
    });

    dialogTest('the card leaves with the tile when no memories are found', (
      tester,
    ) async {
      fake.warpFor(_ip);
      await open(tester, mids: 'MIDS1=0010:00:26');
      expect(shown(), names);
      await tester.tap(tileOf('Free Grid'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(shown(), ['keystone', 'curved', 'corner']);
    });
  });

  group('layout', () {
    dialogTest('wide window: four equal cards in one row', (tester) async {
      await open(tester);
      final sizes = [for (final n in names) tester.getSize(card(n))];
      for (final s in sizes) {
        expect(s.width, closeTo(sizes.first.width, 0.5));
        expect(s.height, sizes.first.height);
      }
      final tops = {for (final n in names) tester.getTopLeft(card(n)).dy};
      expect(tops.length, 1);
      expect(titlesIn(tester, 'curved').first, 'Curved Correction');
      expect(titlesIn(tester, 'corner').first, 'Corner Correction');
    });

    dialogTest('three cards share the same row width as four', (tester) async {
      await open(tester);
      final four =
          tester.getTopRight(card('free-grid')).dx -
          tester.getTopLeft(card('keystone')).dx;
      container.dispose();
      await tester.pumpWidget(const SizedBox());
      await open(tester, mids: 'MIDS1=0027:00:26');
      final three =
          tester.getTopRight(card('corner')).dx -
          tester.getTopLeft(card('keystone')).dx;
      expect(three, closeTo(four, 0.5));
    });

    dialogTest('800 x 600: one row of four, short labels, body scrolls', (
      tester,
    ) async {
      await open(
        tester,
        size: const Size(800, 600),
        // The worst case: four cards and the tier A note.
      );
      expect(shown(), names);
      expect(tester.takeException(), isNull);
      final tops = {for (final n in names) tester.getTopLeft(card(n)).dy};
      expect(tops.length, 1, reason: 'one row');
      expect(titlesIn(tester, 'curved').first, 'Curved');
      expect(titlesIn(tester, 'corner').first, 'Corner');
      expect(tester.getSize(card('keystone')).width, closeTo(150, 6));

      // No title is cut.
      for (final n in names) {
        final title = find.descendant(of: card(n), matching: find.byType(Text));
        final paragraph = tester.renderObject<RenderParagraph>(title.first);
        expect(paragraph.didExceedMaxLines, isFalse, reason: n);
      }

      // The body scrolls (note included) with a scrollbar.
      final scroll = find.descendant(
        of: find.byKey(const ValueKey('geometry-off-card')),
        matching: find.byType(Scrollable),
      );
      expect(scroll, findsWidgets);
      final pos = tester.state<ScrollableState>(scroll.first).position;
      expect(pos.maxScrollExtent, greaterThan(0));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('geometry-off-card')),
          matching: find.byType(AppScrollbar),
        ),
        findsOneWidget,
      );
    });

    dialogTest('the cards are not clickable', (tester) async {
      await open(tester);
      for (final n in names) {
        expect(
          find.descendant(of: card(n), matching: find.byType(InkWell)),
          findsNothing,
        );
        expect(
          find.descendant(of: card(n), matching: find.byType(GestureDetector)),
          findsNothing,
        );
      }
      await tester.tap(card('free-grid'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(shown(), names, reason: 'still the Off panel');
    });
  });

  group('content', () {
    dialogTest('the Quad Pixel Drive note text is unchanged', (tester) async {
      await open(tester);
      final note = quadPixelDriveNote(quadPixelTierFor('PT-RQ25K'))!;
      final noteFinder = find.byKey(const ValueKey('quad-pixel-note'));
      expect(noteFinder, findsOneWidget);
      final text = tester
          .widget<Text>(
            find.descendant(of: noteFinder, matching: find.byType(Text)),
          )
          .textSpan!
          .toPlainText();
      expect(text, 'Quad Pixel Drive $note');
    });

    dialogTest('the light theme builds with four cards', (tester) async {
      await open(tester, theme: AppTheme.lightTheme);
      expect(shown(), names);
      expect(tester.takeException(), isNull);
    });
  });
}
