import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_filter_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// The 32 px square slot a search field's clear button sits in.
Finder _slotOf(Finder clear) => find.ancestor(
  of: clear,
  matching: find.byWidgetPredicate(
    (w) => w is SizedBox && w.width == 32 && w.height == 32,
  ),
);

// Rects of the search fields and their clear buttons in a 1920 x 1080 window
// (Monitoring) and a 1600 x 900 one (event log), recorded before the
// Monitoring and event log clear buttons became the one slot button.
const _monitoringField = Rect.fromLTRB(16, 135.5, 276, 175.5);
const _monitoringClear = Rect.fromLTRB(244, 143.5, 268, 167.5);
const _monitoringSlot = Rect.fromLTRB(240, 139.5, 272, 171.5);
const _logField = Rect.fromLTRB(1209, 673.5, 1413, 713.5);
const _logClear = Rect.fromLTRB(1381, 681.5, 1405, 705.5);
const _logSlot = Rect.fromLTRB(1377, 673.5, 1409, 713.5);

/// Tab to the clear button and press [key] on it.
Future<void> _keyOnClear(WidgetTester tester, LogicalKeyboardKey key) async {
  final clear = find.byTooltip('Clear search');
  expect(await tabOnto(tester, clear), isTrue);
  await tester.sendKeyEvent(key);
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  Future<ProviderContainer> showMonitoring(WidgetTester tester) async {
    await pumpApp(tester, FakeProtocolService());
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> showEventLog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = makeContainer(FakeProtocolService());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Column(children: [Spacer(), EventLogPanel(maxHeight: 750)]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Monitoring search', () {
    testWidgets('the clear button keeps its rects', (tester) async {
      final c = await showMonitoring(tester);
      final field = find.byKey(const ValueKey('monitoring-search'));
      final clear = find.descendant(
        of: field,
        matching: find.byType(IconButton),
      );
      expect(clear, findsNothing, reason: 'nothing to clear while empty');
      expect(tester.getRect(field), _monitoringField);
      await tester.enterText(field, 'rz');
      await tester.pumpAndSettle();
      expect(clear, findsOneWidget);
      // The numbers a run before the two slot buttons became one gave.
      expect(tester.getRect(field), _monitoringField);
      expect(tester.getRect(clear), _monitoringClear);
      expect(tester.getRect(_slotOf(clear).first), _monitoringSlot);
      expect(c.read(monitoringFilterProvider).query, 'rz');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    for (final (name, press) in <(String, Future<void> Function(WidgetTester))>[
      ('a click', (tester) async => tester.tap(find.byTooltip('Clear search'))),
      ('Enter', (tester) => _keyOnClear(tester, LogicalKeyboardKey.enter)),
      ('Space', (tester) => _keyOnClear(tester, LogicalKeyboardKey.space)),
    ]) {
      testWidgets('$name clears the search once', (tester) async {
        final c = await showMonitoring(tester);
        await tester.enterText(
          find.byKey(const ValueKey('monitoring-search')),
          'rz',
        );
        await tester.pumpAndSettle();
        expect(c.read(monitoringFilterProvider).query, 'rz');
        await press(tester);
        await tester.pumpAndSettle();
        expect(c.read(monitoringFilterProvider).query, '');
        expect(find.byTooltip('Clear search'), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }
  });

  group('Event log search', () {
    testWidgets('the clear button keeps its rects', (tester) async {
      await showEventLog(tester);
      final field = find.byKey(const ValueKey('event-log-search'));
      await tester.enterText(field, 'abc');
      await tester.pumpAndSettle();
      final clear = find.descendant(
        of: find.byKey(const ValueKey('event-log-search-clear')),
        matching: find.byType(IconButton),
      );
      // The numbers a run before the two slot buttons became one gave.
      expect(tester.getRect(field), _logField);
      expect(tester.getRect(clear), _logClear);
      expect(tester.getRect(_slotOf(clear).first), _logSlot);
      expect(find.byType(FieldSlotButton), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a click on the clear button empties the field once', (
      tester,
    ) async {
      await showEventLog(tester);
      final field = find.byKey(const ValueKey('event-log-search'));
      await tester.enterText(field, 'abc');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller?.text, '');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
