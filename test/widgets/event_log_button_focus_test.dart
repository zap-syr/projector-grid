import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

final _today = DateTime.now();

LogEvent _e(
  LogEventType type,
  LogSeverity severity,
  String message, {
  String? ip,
}) => LogEvent(
  type: type,
  severity: severity,
  message: message,
  projectorIp: ip,
  timestamp: DateTime(_today.year, _today.month, _today.day, 9, 30),
);

Finder _header(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(IconButton),
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  Future<ProviderContainer> pumpPanel(
    WidgetTester tester, {
    required List<LogEvent> events,
    Size size = const Size(1600, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = makeContainer(FakeProtocolService());
    container.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    for (final e in events.reversed) {
      container.read(eventLogProvider.notifier).log(e);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                const Spacer(),
                EventLogPanel(maxHeight: size.height - 150),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> hover(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(target));
    await tester.pump();
  }

  final events = [
    _e(
      LogEventType.alert,
      LogSeverity.error,
      'Error F305: exhaust fan stopped',
      ip: '10.0.0.2',
    ),
    _e(
      LogEventType.connectivity,
      LogSeverity.info,
      'Came online',
      ip: '10.0.0.1',
    ),
  ];

  group('the header', () {
    testWidgets('its icon buttons wear a circle ring around their 36 px face', (
      tester,
    ) async {
      await pumpPanel(tester, events: events);
      for (final key in [
        'event-log-copy',
        'event-log-clear',
        'event-log-close',
      ]) {
        await expectRingedButton(
          tester,
          _header(key),
          radius: 18,
          face: const Size(36, 36),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Follow, while on, wears a ring that follows its square', (
      tester,
    ) async {
      await pumpPanel(tester, events: events);
      final follow = _header('event-log-follow');
      // On by default: the selected face is a rounded square, the others
      // are circles.
      await expectRingedButton(
        tester,
        follow,
        radius: 10,
        face: const Size(36, 36),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'the search clear button wears a ring around its 32 x 40 pill',
      (tester) async {
        await pumpPanel(tester, events: events);
        await tester.enterText(
          find.byKey(const ValueKey('event-log-search')),
          'came',
        );
        await tester.pumpAndSettle();
        // The field makes its suffix as high as itself, so the face is taller
        // than the 32 px box asked for.
        await expectRingedButton(
          tester,
          find.byKey(const ValueKey('event-log-search-clear')),
          radius: RingFocus.buttonRadius,
          face: const Size(32, 40),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets('the header and its buttons keep their rects', (tester) async {
      await pumpPanel(tester, events: events);
      final rects = {
        for (final key in [
          'event-log-follow',
          'event-log-copy',
          'event-log-clear',
          'event-log-close',
          'event-log-search',
        ])
          key: tester.getRect(find.byKey(ValueKey(key))),
      };
      for (final key in [
        'event-log-follow',
        'event-log-copy',
        'event-log-clear',
        'event-log-close',
      ]) {
        await tabOnto(tester, _header(key));
      }
      for (final e in rects.entries) {
        expect(
          tester.getRect(find.byKey(ValueKey(e.key))),
          e.value,
          reason: e.key,
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('the hover actions of a row', () {
    Finder rowWith(String text) =>
        find.ancestor(of: find.text(text), matching: find.byType(EventLogRow));

    testWidgets('Locate, Open alerts and Copy row wear the ring', (
      tester,
    ) async {
      await pumpPanel(tester, events: events);
      await hover(tester, rowWith('Error F305: exhaust fan stopped'));
      for (final key in ['event-log-locate', 'event-log-open-alerts']) {
        final button = find.byKey(ValueKey(key));
        await expectRingedButton(
          tester,
          button,
          radius: 8,
          face: Size(tester.getSize(button).width, 28),
        );
      }
      await expectRingedButton(
        tester,
        find.byKey(const ValueKey('event-log-copy-row')),
        radius: 14,
        face: const Size(28, 28),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the row and its actions keep their rects with the ring on', (
      tester,
    ) async {
      await pumpPanel(tester, events: events);
      final row = rowWith('Error F305: exhaust fan stopped');
      await hover(tester, row);
      final rowRect = tester.getRect(row);
      final locate = find.byKey(const ValueKey('event-log-locate'));
      final locateRect = tester.getRect(locate);
      await tabOnto(tester, locate);
      expect(tester.getRect(row), rowRect);
      expect(tester.getRect(locate), locateRect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Enter and Space press Copy row once each', (tester) async {
      var copies = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') copies++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpPanel(tester, events: events);
      await hover(tester, rowWith('Came online'));
      final copy = find.byKey(const ValueKey('event-log-copy-row'));
      await tabOnto(tester, copy);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(copies, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(copies, 2);
      // The check shows for a second; let its timer run out.
      await tester.pump(const Duration(seconds: 2));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('Show all of an empty filter wears the pill ring', (
    tester,
  ) async {
    final container = await pumpPanel(
      tester,
      events: [
        ...events,
        _e(LogEventType.osc, LogSeverity.info, '/pgrid/all/shutter/close'),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('event-log-filter-osc')));
    await tester.pumpAndSettle();
    // The selected chip's last event goes: the view says nothing matches.
    container.read(eventLogProvider.notifier).clear();
    for (final e in events) {
      container.read(eventLogProvider.notifier).log(e);
    }
    await tester.pumpAndSettle();
    final showAll = find.widgetWithText(TextButton, 'Show all');
    expect(showAll, findsOneWidget);
    await expectRingedButton(
      tester,
      showAll,
      radius: RingFocus.buttonRadius,
      face: Size(tester.getSize(showAll).width, 32),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
