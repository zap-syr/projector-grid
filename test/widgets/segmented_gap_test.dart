import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/toolbar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

// The shared values, written out here on purpose: a change of the strip's
// metrics must be a deliberate change of this test too.
const _gap = 3.0;
const _inset = 4.0; // 3 px padding + 1 px track border

class _FakeAlignment extends AlignmentNotifier {}

/// The tab rects (the hit areas) of one strip, left to right.
List<Rect> _tabRects(WidgetTester tester, Finder strip) {
  final inks = find.descendant(of: strip, matching: find.byType(InkWell));
  return [
    for (var i = 0; i < inks.evaluate().length; i++) tester.getRect(inks.at(i)),
  ]..sort((a, b) => a.left.compareTo(b.left));
}

/// Neighbours are at least the shared gap apart and the tabs sit the same
/// inset from the track on all four sides.
void _expectGapAndInset(WidgetTester tester, Finder strip) {
  final track = tester.getRect(strip);
  final tabs = _tabRects(tester, strip);
  expect(tabs.length, greaterThan(1));
  for (var i = 0; i < tabs.length - 1; i++) {
    expect(
      tabs[i + 1].left - tabs[i].right,
      greaterThanOrEqualTo(_gap),
      reason: 'tabs $i and ${i + 1} touch',
    );
  }
  expect(tabs.first.left - track.left, _inset);
  expect(track.right - tabs.last.right, _inset);
  for (final t in tabs) {
    expect(t.top - track.top, _inset);
    expect(track.bottom - t.bottom, _inset);
  }
}

void _expectAllStrips(WidgetTester tester, {int? count}) {
  final strips = find.byWidgetPredicate((w) => w is SegmentedTabs);
  final n = strips.evaluate().length;
  if (count != null) expect(n, count);
  expect(n, greaterThan(0));
  for (var i = 0; i < n; i++) {
    _expectGapAndInset(tester, strips.at(i));
  }
}

Future<TestGesture> _hover(WidgetTester tester, Finder at) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: Offset.zero);
  addTearDown(g.removePointer);
  await g.moveTo(tester.getCenter(at));
  await tester.pumpAndSettle();
  return g;
}

Widget _strips(int selected) {
  List<SegmentedTab<int>> three({IconData? icon}) => [
    for (var i = 0; i < 3; i++)
      SegmentedTab(value: i, label: 'Tab $i', icon: icon),
  ];
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedTabs<int>(
            key: const ValueKey('wide'),
            tabs: three(),
            selected: selected,
            onChanged: (_) {},
          ),
          SegmentedTabs<int>(
            key: const ValueKey('own'),
            expand: false,
            tabs: three(icon: Icons.grid_view),
            selected: selected,
            onChanged: (_) {},
          ),
          SegmentedTabs<int>(
            key: const ValueKey('icons'),
            expand: false,
            iconOnly: true,
            tabs: three(icon: Icons.grid_view),
            selected: selected,
            onChanged: (_) {},
          ),
          SegmentedTabs<int>(
            key: const ValueKey('dense'),
            dense: true,
            tabs: three(),
            selected: selected,
            onChanged: (_) {},
          ),
        ],
      ),
    ),
  );
}

void main() {
  useTempConfigDir();

  testWidgets('every SegmentedTabs variant keeps a gap and one inset', (
    tester,
  ) async {
    for (final selected in [0, 1, 2]) {
      await tester.pumpWidget(_strips(selected));
      await tester.pumpAndSettle();
      _expectAllStrips(tester, count: 4);
    }
  });

  testWidgets('hover and selection do not change any strip width', (
    tester,
  ) async {
    await tester.pumpWidget(_strips(0));
    await tester.pumpAndSettle();
    final strips = find.byType(SegmentedTabs<int>);
    List<Size> sizes() => [
      for (var i = 0; i < 4; i++) tester.getSize(strips.at(i)),
    ];
    final base = sizes();
    for (final selected in [1, 2]) {
      await tester.pumpWidget(_strips(selected));
      await tester.pumpAndSettle();
      expect(sizes(), base);
    }
    final g = await _hover(tester, find.text('Tab 2').first);
    expect(sizes(), base);
    // The hovered tab's hit area still clears its neighbour.
    _expectAllStrips(tester, count: 4);
    await g.down(tester.getCenter(find.text('Tab 2').first));
    await tester.pump();
    expect(sizes(), base);
    await g.up();
  });

  testWidgets('toolbar view switch at 800 x 600', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alignmentProvider.overrideWith(_FakeAlignment.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Column(
              children: [
                MainToolbar(),
                Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('toolbar-view-switch'));
    final before = tester.getSize(strip);
    _expectGapAndInset(tester, strip);
    await _hover(tester, find.byIcon(Icons.table_chart_outlined));
    expect(tester.getSize(strip), before);
    _expectGapAndInset(tester, strip);
    expect(tester.takeException(), isNull);
  });

  testWidgets('control bar tabs at 800 x 600', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byType(SegmentedTabs<ControlBarTab>);
    final before = tester.getSize(strip);
    _expectGapAndInset(tester, strip);
    await _hover(tester, find.text('System'));
    expect(tester.getSize(strip), before);
    _expectGapAndInset(tester, strip);
    await tester.tap(find.text('Custom'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(tester.getSize(strip), before);
    _expectGapAndInset(tester, strip);
    expect(tester.takeException(), isNull);
  });

  group('Preferences', () {
    // The three tab Theme strip only fits its slot in the app's own fonts.
    setUpAll(loadAppFonts);

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: PreferencesDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('theme switch is a segmented strip with a gap', (tester) async {
      await pump(tester);
      await tester.tap(find.text('General').first);
      await tester.pumpAndSettle();
      _expectAllStrips(tester, count: 1);
      final strip = find.byType(SegmentedTabs<ThemeMode>);
      final before = tester.getSize(strip);
      await tester.tap(find.text('Dark'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.getSize(strip), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('alert scope switches have a gap', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Alerts').first);
      await tester.pumpAndSettle();
      _expectAllStrips(tester, count: 2);
      expect(tester.takeException(), isNull);
    });
  });
}
