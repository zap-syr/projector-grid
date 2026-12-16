import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/color_correction.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/color_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/ink_ring.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _projector = ProjectorNode(
  id: '1',
  name: 'P',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
);

Finder _tile(String name) => find.byKey(ValueKey('color-tile-$name'));

bool _selected(WidgetTester tester, String name) =>
    tester.widget<ColorTile>(_tile(name)).selected;

/// The dialog open on Color Matching with [method] (1 three colors, 2 seven).
Future<void> _open(WidgetTester tester, {required int method}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = FakeProtocolService()
    ..rawResponses.addAll({
      'QVX:CMAI0': 'CMAI0=+0000$method',
      'QTE': 'ER401',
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
  // A test that opens the dialog twice starts from a bare tree each time.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => const ColorCorrectionDialog(node: _projector),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

FocusNode _primary() => FocusManager.instance.primaryFocus!;

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

/// Tabs to the tile [name] and presses Enter on it.
Future<void> _pick(WidgetTester tester, String name) async {
  expect(await tabOnto(tester, inkOf(_tile(name))), isTrue);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// The rect of the focus stop after the focus sits on [name] and Tab is
/// pressed, with [name] picked first or not.
Future<Rect> _stopAfter(
  WidgetTester tester,
  String name, {
  required bool picked,
}) async {
  await _open(tester, method: 1);
  expect(await tabOnto(tester, inkOf(_tile(name))), isTrue);
  if (picked) {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }
  await _tab(tester);
  return _primary().rect;
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Enter on the tab-reached tile selects it and keeps the ring', (
    tester,
  ) async {
    await _open(tester, method: 1);
    expect(await tabOnto(tester, inkOf(_tile('green'))), isTrue);
    expect(await tabOnto(tester, inkOf(_tile('blue'))), isTrue);
    expect(_selected(tester, 'blue'), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(_selected(tester, 'blue'), isTrue);
    expect(hasFocusInside(tester, inkOf(_tile('blue'))), isTrue);
    expect(shownFocusRing(tester, _tile('blue')), isNotNull);
    expect(shownFocusRingOrNull(tester, _tile('green')), isNull);
    expect(shownRingCount(tester), 1);
  }, variant: windows);

  testWidgets('Enter and Space on the selected tile change nothing', (
    tester,
  ) async {
    await _open(tester, method: 1);
    await _pick(tester, 'blue');
    final blue = _primary();
    final rect = tester.getRect(_tile('blue'));

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(_selected(tester, 'blue'), isTrue);
      expect(_selected(tester, 'green'), isFalse);
      expect(_primary(), same(blue), reason: '${key.keyLabel} keeps focus');
      expect(shownFocusRing(tester, _tile('blue')), isNotNull);
      expect(tester.getRect(_tile('blue')), rect);
    }
  }, variant: windows);

  testWidgets('Tab from the picked tile goes where it goes from an unpicked '
      'one', (tester) async {
    final unpicked = await _stopAfter(tester, 'blue', picked: false);
    final picked = await _stopAfter(tester, 'blue', picked: true);
    expect(picked, unpicked);
    expect(picked, isNot(tester.getRect(_tile('blue'))));
  }, variant: windows);

  testWidgets('a click on the selected tile does nothing and shows no ink', (
    tester,
  ) async {
    await _open(tester, method: 1);
    await _pick(tester, 'blue');
    final ink = tester.widget<InkWell>(inkOf(_tile('blue')));
    // Every state that could paint a fill or a splash is off.
    for (final state in [
      WidgetState.hovered,
      WidgetState.pressed,
      WidgetState.focused,
    ]) {
      expect(
        ink.overlayColor?.resolve({state}),
        const Color(0x00000000),
        reason: '$state paints nothing',
      );
    }
    expect(ink.splashFactory, NoSplash.splashFactory);

    final rect = tester.getRect(_tile('blue'));
    final press = await tester.startGesture(
      tester.getCenter(_tile('blue')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await press.up();
    await tester.pumpAndSettle();

    expect(_selected(tester, 'blue'), isTrue);
    expect(tester.getRect(_tile('blue')), rect);
  }, variant: windows);

  testWidgets('7 colors: Enter on a tile keeps the focus and the ring', (
    tester,
  ) async {
    await _open(tester, method: 2);
    expect(await tabOnto(tester, inkOf(_tile('green'))), isTrue);
    expect(await tabOnto(tester, inkOf(_tile('blue'))), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(_selected(tester, 'blue'), isTrue);
    expect(hasFocusInside(tester, inkOf(_tile('blue'))), isTrue);
    expect(shownFocusRing(tester, _tile('blue')), isNotNull);
    expect(shownRingCount(tester), 1);
  }, variant: windows);

  testWidgets('picking a tile moves no tile', (tester) async {
    for (final method in [1, 2]) {
      await _open(tester, method: method);
      final names = [
        for (final e in find.byType(ColorTile).evaluate())
          (e.widget as ColorTile).key! as ValueKey<String>,
      ];
      Rect rectOf(ValueKey<String> k) => tester.getRect(find.byKey(k));
      final before = [for (final k in names) rectOf(k)];
      await _pick(tester, 'blue');
      expect([for (final k in names) rectOf(k)], before);
    }
  }, variant: windows);

  testWidgets('the callback does not fire for the selected tile', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: ColorTile(
                color: MatchColor.values.first,
                rgb: const [0, 0, 0],
                selected: true,
                wide: true,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(ColorTile));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 0);
  });
}
