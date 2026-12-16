import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/color_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/kelvin_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/corner_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/ink_ring.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// The room a ring takes outside its control: the 2 px gap and the 2 px stroke.
const double _ringReach = 4;

/// The least air the owner wants between a ring and the text or icon next to
/// it where the layout allows.
const double _wantedAir = 4;

Finder _key(String k) => find.byKey(ValueKey(k));

void _useWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// A page whose `open` text opens the dialog [dialog] builds.
Widget _opener(Widget Function(BuildContext) dialog) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(
    body: Builder(
      builder: (context) => GestureDetector(
        onTap: () =>
            showDialog<void>(context: context, builder: (c) => dialog(c)),
        child: const Text('open'),
      ),
    ),
  ),
);

/// The air in px between the ring of [control] (its box grown by the ring's
/// reach) and the nearest text or icon that is not part of [control]: 0 when
/// the ring paints over one.
double _airToContent(WidgetTester tester, Finder control) {
  final ring = tester.getRect(inkOf(control)).inflate(_ringReach);
  final own = <Element>{
    ...find.descendant(of: control, matching: find.byType(Text)).evaluate(),
    ...find.descendant(of: control, matching: find.byType(Icon)).evaluate(),
  };
  var least = double.infinity;
  for (final finder in [find.byType(Text), find.byType(Icon)]) {
    for (final element in finder.evaluate()) {
      if (own.contains(element)) continue;
      final box = element.renderObject;
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final dx = rect.left > ring.right
          ? rect.left - ring.right
          : ring.left > rect.right
          ? ring.left - rect.right
          : 0.0;
      final dy = rect.top > ring.bottom
          ? rect.top - ring.bottom
          : ring.top > rect.bottom
          ? ring.top - rect.bottom
          : 0.0;
      final air = dx > dy ? dx : dy;
      if (air < least) least = air;
    }
  }
  debugPrint('AIR ${tester.getRect(inkOf(control))} $least');
  return least;
}

/// Enter and Space on the focused [control], twice in a row each: the focus
/// stays on it, exactly one ring shows, and the control was not rebuilt
/// under the key (its [InkWell] is the same element).
Future<void> _expectKeepsFocusOnKeys(
  WidgetTester tester,
  Finder control, {
  bool viaTab = true,
}) async {
  final ink = inkOf(control);
  if (viaTab) {
    expect(await tabOnto(tester, ink), isTrue, reason: 'Tab reaches it');
  } else {
    expect(focusInside(tester, ink), isTrue);
    await tester.pump();
  }
  final element = ink.evaluate().first;
  for (final key in [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.space,
  ]) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    expect(
      hasFocusInside(tester, ink),
      isTrue,
      reason: '${key.keyLabel} keeps the focus on the control',
    );
    expect(shownRingCount(tester), 1, reason: 'one ring after the key');
    expect(
      ink.evaluate().first,
      same(element),
      reason: 'the control is not rebuilt under the key',
    );
  }
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('Color Correction', () {
    const projector = ProjectorNode(
      id: '1',
      name: 'P',
      ipAddress: '10.0.0.1',
      x: 0,
      y: 0,
    );

    /// The dialog open on Color Matching with [method] (1 three colors, 2
    /// seven colors), or on the Color Temperature tab with a custom Kelvin
    /// value ([kelvin]).
    Future<void> openColor(
      WidgetTester tester, {
      int method = 1,
      bool kelvin = false,
    }) async {
      _useWindow(tester, const Size(1280, 900));
      final fake = FakeProtocolService()
        ..rawResponses.addAll({
          'QVX:CMAI0': 'CMAI0=+0000${kelvin ? 0 : method}',
          'QTE': kelvin ? '6500' : 'ER401',
          'QMR': '2048,0000,0000',
          'QMG': '0000,2048,0000',
          'QMB': '0000,0000,2048',
          for (var i = 0; i < 7; i++) 'QVX:C7CS$i': 'C7CS$i=2048,0000,2000',
          'QHR': '138',
          'QHG': '128',
          'QHB': '117',
          'QOR': '113',
          'QOG': '128',
          'QOB': '148',
        });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: _opener((_) => const ColorCorrectionDialog(node: projector)),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      if (kelvin) {
        await tester.tap(find.text('Color Temperature').first);
        await tester.pumpAndSettle();
      }
    }

    Finder tile(String name) => _key('color-tile-$name');

    for (final (name, method) in [('3 colors', 1), ('7 colors', 2)]) {
      testWidgets('a color tile wears a 10 px ring 2 px out, $name', (
        tester,
      ) async {
        await openColor(tester, method: method);
        await expectRingedInk(
          tester,
          tile('green'),
          radius: ColorTile.radius,
          reach: _ringReach,
        );
        expect(
          _airToContent(tester, tile('green')),
          greaterThanOrEqualTo(_wantedAir),
        );
      }, variant: windows);
    }

    testWidgets('a color tile takes the color on Enter and Space', (
      tester,
    ) async {
      await openColor(tester);
      bool selected() => tester.widget<ColorTile>(tile('green')).selected;
      expect(selected(), isFalse);
      // The selected tile takes no focus, so the key that selected it is the
      // only one that acts: Space has nothing left to press.
      await expectActivatedByKeys(
        tester,
        tile('green'),
        state: selected,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a color tile shows no ring after a mouse click', (
      tester,
    ) async {
      await openColor(tester);
      await expectNoRingAfterClick(tester, tile('blue'));
    }, variant: windows);

    /// The preset chip of [k] K, found by its text in the card (the tab's
    /// pill shows the current value too).
    Finder chip(int k) => find.descendant(
      of: find.byType(KelvinCard),
      matching: find.widgetWithText(InkWell, '$k K'),
    );

    testWidgets('a Kelvin preset chip wears a stadium ring 2 px out', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      // The unselected chips (6500 K is the current value).
      for (final k in [3200, 5400, 9300]) {
        await expectRingedInk(tester, chip(k), reach: _ringReach);
        expect(tester.getSize(chip(k)).height, 28);
        // The chips are 6 px apart: the ring reaches 4 px of that.
        expect(
          _airToContent(tester, chip(k)),
          greaterThanOrEqualTo(_wantedAir),
        );
      }
    }, variant: windows);

    testWidgets('a Kelvin preset chip keeps the focus and one ring on keys', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      await _expectKeepsFocusOnKeys(tester, chip(5400));
    }, variant: windows);

    testWidgets('a Kelvin preset chip acts on Enter and Space', (tester) async {
      await openColor(tester, kelvin: true);
      // The slider follows the chip. The chip is the same value again on
      // Space, so only Enter is checked for a change.
      await expectActivatedByKeys(
        tester,
        chip(5400),
        state: () => tester.widget<Slider>(find.byType(Slider)).value,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a Kelvin preset chip shows no ring after a mouse click', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      await expectNoRingAfterClick(tester, chip(9300));
    }, variant: windows);

    testWidgets('the selected color tile takes no focus', (tester) async {
      await openColor(tester);
      final selected = find.byWidgetPredicate(
        (w) => w is ColorTile && w.selected,
      );
      expect(selected, findsOneWidget);
      expect(tester.widget<InkWell>(inkOf(selected)).onTap, isNull);
      expect(tester.widget<InkWell>(inkOf(selected)).canRequestFocus, isTrue);
      expect(await tabOnto(tester, inkOf(selected), limit: 40), isFalse);
    }, variant: windows);
  });

  group('Geometry corner rows', () {
    const projector = ProjectorNode(
      id: '1',
      name: 'P',
      ipAddress: '10.0.0.1',
      x: 0,
      y: 0,
    );

    /// Corner Correction open at [size]: wide enough for one line per row,
    /// or narrow for two.
    Future<void> openCorner(WidgetTester tester, Size size) async {
      _useWindow(tester, size);
      final fake = FakeProtocolService()
        ..rawResponses.addAll({'QVX:GMMI0': 'GMMI0=+00010', 'QID': 'PT-RQ25K'});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: _opener(
            (_) => const GeometryCorrectionDialog(node: projector),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Finder row(String corner) => _key('corner-row-$corner');

    for (final (name, size) in [
      ('one line', const Size(1920, 1080)),
      ('two lines', const Size(800, 600)),
    ]) {
      testWidgets('a corner row wears a 10 px ring 2 px out, $name', (
        tester,
      ) async {
        await openCorner(tester, size);
        for (final corner in ['ur', 'll']) {
          await expectRingedInk(
            tester,
            row(corner),
            radius: CornerRow.radius,
            reach: _ringReach,
          );
          // The rows are 6 px apart: the ring reaches 4 px of that, and the
          // neighbour's text sits well inside its own face.
          expect(
            _airToContent(tester, row(corner)),
            greaterThanOrEqualTo(_wantedAir),
          );
        }
      }, variant: windows);
    }

    testWidgets('a corner row selects its corner on Enter and Space', (
      tester,
    ) async {
      await openCorner(tester, const Size(1920, 1080));
      bool selected() => tester
          .widget<CornerRow>(
            find.ancestor(of: row('ll'), matching: find.byType(CornerRow)),
          )
          .selected;
      // The key hands the focus to the canvas (the arrow keys then move the
      // corner), as a click does, so only the first key acts on the row.
      await expectActivatedByKeys(
        tester,
        row('ll'),
        state: selected,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a corner row shows no ring after a mouse click', (
      tester,
    ) async {
      await openCorner(tester, const Size(1920, 1080));
      // At the row's left end: the name, not a field.
      final rect = tester.getRect(row('ul'));
      await tester.tapAt(
        rect.centerLeft + const Offset(30, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(shownRingCount(tester), 0);
    }, variant: windows);
  });
}
