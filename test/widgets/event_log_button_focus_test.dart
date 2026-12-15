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
import '../helpers/focus_ring_probe.dart';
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
      'the search clear button is a 24 px circle whose ring stays in the field',
      (tester) async {
        await pumpPanel(tester, events: events);
        final field = find.byKey(const ValueKey('event-log-search'));
        await tester.enterText(field, 'came');
        await tester.pumpAndSettle();
        final clear = find.descendant(
          of: find.byKey(const ValueKey('event-log-search-clear')),
          matching: find.byType(IconButton),
        );
        await expectRingedButton(
          tester,
          clear,
          radius: 12,
          face: const Size(24, 24),
        );
        // The ring (4 px out) is inside the field's border, with air.
        final ring = tester.getRect(clear).inflate(4);
        final fieldRect = tester.getRect(field);
        expect(fieldRect.contains(ring.topLeft), isTrue);
        expect(fieldRect.contains(ring.bottomRight), isTrue);
        expect(ring.top - fieldRect.top, greaterThanOrEqualTo(2));
        expect(fieldRect.bottom - ring.bottom, greaterThanOrEqualTo(2));
        expect(fieldRect.right - ring.right, greaterThanOrEqualTo(2));
        // Centred in its 32 px slot, as before a face of 32 was.
        expect(
          tester.getCenter(clear),
          tester.getCenter(
            find.byKey(const ValueKey('event-log-search-clear')),
          ),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets('a header button keeps its tooltip with the ring around it', (
      tester,
    ) async {
      await pumpPanel(tester, events: events);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: tester.getCenter(_header('event-log-clear')),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Clear'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'the header buttons are 6 px apart, a ring leaves 2 px of air',
      (tester) async {
        await pumpPanel(tester, events: events);
        final keys = [
          'event-log-follow',
          'event-log-copy',
          'event-log-clear',
          'event-log-close',
        ];
        final rects = [
          for (final k in keys) tester.getRect(find.byKey(ValueKey(k))),
        ];
        for (var i = 0; i < 3; i++) {
          expect(rects[i + 1].left - rects[i].right, 6, reason: keys[i]);
          // The ring reaches 4 px out: the neighbour's face stays clear of it.
          expect(rects[i].inflate(6).overlaps(rects[i + 1]), isFalse);
        }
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
          distance: 1,
        );
      }
      await expectRingedButton(
        tester,
        find.byKey(const ValueKey('event-log-copy-row')),
        radius: 14,
        face: const Size(28, 28),
        distance: 1,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    // A long log: the list scrolls, and its first and last visible rows sit
    // against the viewport's edges.
    final many = [
      for (var i = 0; i < 60; i++)
        _e(
          LogEventType.connectivity,
          LogSeverity.info,
          'Came online $i',
          ip: '10.0.0.1',
        ),
    ];

    for (final last in [false, true]) {
      testWidgets(
        'a ${last ? 'last' : 'first'} visible row\'s actions keep their ring '
        'clear of the list',
        (tester) async {
          await pumpPanel(tester, events: many);
          final list = find.byKey(const ValueKey('event-log-list'));
          final listRect = tester.getRect(list);
          final rows = find.byType(EventLogRow);
          // The visible rows, top to bottom; the first or last that is whole.
          final whole = [
            for (var i = 0; i < rows.evaluate().length; i++)
              if (listRect.top <= tester.getRect(rows.at(i)).top &&
                  tester.getRect(rows.at(i)).bottom <= listRect.bottom + 0.01)
                rows.at(i),
          ];
          final row = last ? whole.last : whole.first;
          final position = tester
              .state<ScrollableState>(
                find.descendant(of: list, matching: find.byType(Scrollable)),
              )
              .position;
          final offsetBefore = position.pixels;
          await hover(tester, row);
          final copy = find.byKey(const ValueKey('event-log-copy-row'));
          expect(copy, findsOneWidget);
          await expectRingedButton(
            tester,
            copy,
            radius: 14,
            face: const Size(28, 28),
            distance: 1,
          );
          // The ring is in the list, with no cut at either edge.
          final ring = tester.getRect(copy).inflate(3);
          expect(ring.top, greaterThanOrEqualTo(listRect.top));
          expect(ring.bottom, lessThanOrEqualTo(listRect.bottom));
          // It already fit: Tab scrolled nothing, so the row stayed under the
          // pointer and the focus stayed on the action.
          expect(position.pixels, offsetBefore);
          expect(hasFocusInside(tester, copy), isTrue);
          if (!last) {
            // 3 px from the list's top: room for the whole ring, no more.
            expect(tester.getRect(copy).top - listRect.top, 3);
          }
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );
    }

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
