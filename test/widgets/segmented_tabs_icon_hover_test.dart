import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_view_settings.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_bar.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _viewSwitch = ValueKey('monitoring-view-switch');

Future<ProviderContainer> _pumpBar(
  WidgetTester tester, {
  double width = 800,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: const Scaffold(body: Column(children: [MonitoringBar()])),
      ),
    ),
  );
  final c = ProviderScope.containerOf(
    tester.element(find.byType(MonitoringBar)),
  );
  // Cards shows the density strip in the slot, so both strips are built
  // and measurable.
  c.read(monitoringViewProvider.notifier).setMode(MonitoringViewMode.cards);
  await tester.pumpAndSettle();
  return c;
}

Finder _densityStrip() => find.byType(SegmentedTabs<MonitoringCardDensity>);
Finder _viewStrip() => find.byKey(_viewSwitch);

List<Finder> _tabs(Finder strip) {
  final inks = find.descendant(of: strip, matching: find.byType(InkWell));
  return [for (var i = 0; i < inks.evaluate().length; i++) inks.at(i)];
}

// One mouse per test: a second addPointer for the same device trips the
// framework's mouse tracker.
final _mice = Expando<TestGesture>();

Future<void> _hover(WidgetTester tester, Offset at) async {
  var g = _mice[tester];
  if (g == null) {
    g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    addTearDown(() {
      _mice[tester] = null;
      return g!.removePointer();
    });
    _mice[tester] = g;
  }
  await g.moveTo(at);
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();

  group('compact Monitoring tabs', () {
    testWidgets('centre the icon in the tab and carry no text', (tester) async {
      await _pumpBar(tester);
      // Really the compact step: the names are gone from the bar.
      expect(find.text('Table'), findsNothing);
      for (final strip in [_densityStrip(), _viewStrip()]) {
        final tabs = _tabs(strip);
        expect(tabs.length, 2);
        for (final tab in tabs) {
          final icon = find.descendant(of: tab, matching: find.byType(Icon));
          expect(icon, findsOneWidget);
          expect(
            find.descendant(of: tab, matching: find.byType(Text)),
            findsNothing,
          );
          final c = tester.getCenter(icon);
          final t = tester.getCenter(tab);
          expect((c.dx - t.dx).abs(), lessThan(0.01));
          expect((c.dy - t.dy).abs(), lessThan(0.01));
        }
      }
    });

    testWidgets('show the name in a tooltip', (tester) async {
      await _pumpBar(tester);
      expect(find.text('Table'), findsNothing);
      final table = _tabs(_viewStrip()).first;
      await _hover(tester, tester.getCenter(table));
      expect(find.byType(CustomTooltip), findsWidgets);
      expect(find.text('Table'), findsOneWidget);

      final extended = _tabs(_densityStrip()).last;
      await _hover(tester, tester.getCenter(extended));
      expect(find.text('Extended'), findsOneWidget);
    });

    testWidgets('carry a semantics label and the selected state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpBar(tester);
      expect(find.bySemanticsLabel('Cards'), findsOneWidget);
      expect(find.bySemanticsLabel('Table'), findsOneWidget);
      expect(find.bySemanticsLabel('Compact'), findsOneWidget);
      expect(find.bySemanticsLabel('Extended'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Cards')),
        matchesSemantics(
          label: 'Cards',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: false,
          hasFocusAction: false,
          isFocusable: false,
          hasEnabledState: false,
        ),
      );
      handle.dispose();
    });

    testWidgets('keep the 40 px strip height', (tester) async {
      await _pumpBar(tester);
      expect(tester.getSize(_densityStrip()).height, 40);
      expect(tester.getSize(_viewStrip()).height, 40);
    });

    testWidgets('width estimate matches the rendered strips', (tester) async {
      await _pumpBar(tester);
      final context = tester.element(find.byType(MonitoringBar));
      expect(
        MonitoringBar.estimatedDensityWidth(context, true),
        tester.getSize(_densityStrip()).width,
      );
      expect(
        MonitoringBar.estimatedViewWidth(context, true),
        tester.getSize(_viewStrip()).width,
      );
    });

    testWidgets('width estimate matches the strips with names too', (
      tester,
    ) async {
      await _pumpBar(tester, width: 2400);
      expect(find.text('Table'), findsOneWidget);
      final context = tester.element(find.byType(MonitoringBar));
      expect(
        MonitoringBar.estimatedDensityWidth(context, false),
        closeTo(tester.getSize(_densityStrip()).width, 0.01),
      );
      expect(
        MonitoringBar.estimatedViewWidth(context, false),
        closeTo(tester.getSize(_viewStrip()).width, 0.01),
      );
    });
  });

  testWidgets('the 32 px icon-only strip is unchanged', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SegmentedTabs<int>(
              iconOnly: true,
              expand: false,
              selected: 0,
              onChanged: (_) {},
              tabs: const [
                SegmentedTab(value: 0, label: 'One', icon: Icons.videocam),
                SegmentedTab(value: 1, label: 'Two', icon: Icons.grid_view),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byType(SegmentedTabs<int>);
    // 2 x (3 inset + 1 border) + 3 gap + 2 x (16 icon + 2 x 8 + 2 border).
    expect(tester.getSize(strip), const Size(8 + 3 + 68, 32));
    final tabs = _tabs(strip);
    expect(tester.getSize(tabs[0]), const Size(34, 24));
    expect(tester.getSize(tabs[1]), const Size(34, 24));
  });

  group('tab hover', () {
    Future<InkWell> inkOf(WidgetTester tester, ThemeData theme) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SegmentedTabs<int>(
              selected: 0,
              onChanged: (_) {},
              tabs: const [
                SegmentedTab(value: 0, label: 'One'),
                SegmentedTab(value: 1, label: 'Two'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<InkWell>(find.byType(InkWell).last);
    }

    testWidgets('dark hover is half the theme hover alpha', (tester) async {
      final ink = await inkOf(tester, AppTheme.darkTheme);
      final base = AppTheme.darkTheme.hoverColor;
      expect(base.a, greaterThan(0));
      expect(ink.hoverColor, isNotNull);
      expect(ink.hoverColor!.a, closeTo(base.a / 2, 0.001));
      expect(ink.hoverColor!.withValues(alpha: 1), base.withValues(alpha: 1));
    });

    testWidgets('light hover is the theme hover, unchanged', (tester) async {
      final ink = await inkOf(tester, AppTheme.lightTheme);
      // No override: the InkWell takes ThemeData.hoverColor as before.
      expect(ink.hoverColor, isNull);
    });

    testWidgets('a hovered dark tab paints the halved fill', (tester) async {
      await inkOf(tester, AppTheme.darkTheme);
      final tab = find.byType(InkWell).last;
      await _hover(tester, tester.getCenter(tab));
      final material = Material.of(tester.element(tab));
      final base = AppTheme.darkTheme.hoverColor;
      // The ink paints with an 8-bit alpha.
      expect(
        material,
        paints..rrect(color: base.withAlpha((base.a * 255 / 2).round())),
      );
    });
  });
}
