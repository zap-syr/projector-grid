import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/event_log_view.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_header.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  final search = find.byKey(const ValueKey('event-log-search'));
  final title = find.text('Event log');

  Map<EventLogFilter, int> same(int n) => {
    for (final f in EventLogFilter.values) f: n,
  };

  /// The header the way the panel builds it, over a window [width] wide, with
  /// [counts] on its chips.
  Future<void> pumpHeader(
    WidgetTester tester,
    Map<EventLogFilter, int> counts, {
    double width = 1280,
  }) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Column(
            children: [
              LayoutBuilder(
                builder: (context, c) => EventLogHeader(
                  narrow:
                      EventLogHeader.modeFor(context, c.maxWidth, counts) !=
                      EventLogHeaderMode.full,
                  showCounts:
                      EventLogHeader.modeFor(context, c.maxWidth, counts) !=
                      EventLogHeaderMode.bare,
                  filter: EventLogFilter.all,
                  counts: counts,
                  onFilter: (_) {},
                  search: controller,
                  searchFocus: focus,
                  onSearch: (_) {},
                  follow: true,
                  onFollow: () {},
                  copiedCount: null,
                  onCopy: null,
                  onClear: null,
                  onClose: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> resizeTo(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 600);
    await tester.pump();
  }

  /// What the search shows: its width, the hint, whether that is cut, and the
  /// room its text has beside the width the hint needs.
  ({double width, String hint, bool cut, double room, double need}) searchNow(
    WidgetTester tester,
  ) {
    final hints = find.descendant(
      of: search,
      matching: find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Search log' || w.data == 'Search'),
      ),
    );
    expect(hints, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(hints);
    return (
      width: tester.getSize(search).width,
      hint: tester.widget<Text>(hints).data!,
      cut: paragraph.didExceedMaxLines,
      room: tester
          .getSize(
            find.descendant(of: search, matching: find.byType(EditableText)),
          )
          .width,
      need: paragraph.getMaxIntrinsicWidth(double.infinity),
    );
  }

  bool isNarrow() => title.evaluate().isEmpty;

  group('the full header only when its search keeps its width', () {
    for (final n in [1, 10, 100, 1000, 5000]) {
      testWidgets('counts of $n, windows 1100 to 1220 from both sides', (
        tester,
      ) async {
        await pumpHeader(tester, same(n), width: 1100);
        final up = <double, bool>{};
        for (var w = 1100.0; w <= 1220; w += 1) {
          await resizeTo(tester, w);
          up[w] = isNarrow();
          final s = searchNow(tester);
          if (isNarrow()) {
            // The most the narrow search is, with room to spare here.
            expect(s.width, 160, reason: 'narrow at $w');
          } else {
            expect(s.width, 204, reason: 'full at $w');
          }
          expect(s.cut, isFalse, reason: '"${s.hint}" is cut at $w');
          expect(s.room, greaterThanOrEqualTo(s.need), reason: 'room at $w');
          expect(s.hint, isNarrow() ? 'Search' : 'Search log');
        }
        for (var w = 1220.0; w >= 1100; w -= 1) {
          await resizeTo(tester, w);
          // The same from either side: nothing remembers the way in.
          expect(isNarrow(), up[w], reason: 'at $w from wider');
        }
      });
    }

    testWidgets('the edge is where the search has its 204 px, and moves '
        'with the counts', (tester) async {
      final edges = <int, double>{};
      for (final n in [1, 100, 5000]) {
        await pumpHeader(tester, same(n), width: 1000);
        double? edge;
        for (var w = 1000.0; w <= 1500; w += 1) {
          await resizeTo(tester, w);
          if (!isNarrow()) {
            edge = w;
            break;
          }
        }
        edges[n] = edge!;
        // At the edge the search has exactly its width, one px less is
        // narrow.
        expect(searchNow(tester).width, 204);
        await resizeTo(tester, edge - 1);
        expect(isNarrow(), isTrue);
      }
      // Wider chips, a later edge.
      expect(edges[1]!, lessThan(edges[100]!));
      expect(edges[100]!, lessThan(edges[5000]!));
    });
  });

  group('the estimate of the chips', () {
    for (final (name, narrow, bare, width) in [
      ('full', false, false, 1920.0),
      ('narrow', true, false, 1000.0),
      ('bare', true, true, 800.0),
    ]) {
      for (final n in [0, 7, 42, 999, 1000, 5000]) {
        // At 800 px the narrow chips with 2-digit counts leave the search
        // under 160 px, so the header goes bare from 10 up.
        if (bare && n < 10) continue;
        testWidgets('$name with counts of $n', (tester) async {
          await pumpHeader(tester, same(n), width: width);
          expect(isNarrow(), narrow);
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('event-log-filter-alerts')),
              matching: find.text(eventLogChipCount(n, narrow: narrow)),
            ),
            bare ? findsNothing : findsOneWidget,
          );
          final context = tester.element(search);
          expect(
            EventLogHeader.estimatedFiltersWidth(
              context,
              same(n),
              narrow: narrow,
              showCounts: !bare,
            ),
            closeTo(
              tester
                  .getSize(find.byKey(const ValueKey('event-log-filters')))
                  .width,
              0.01,
            ),
          );
        });
      }
    }
  });

  group('counts over 999', () {
    final chips = [
      for (final f in EventLogFilter.values)
        find.byKey(ValueKey('event-log-filter-${f.name}')),
    ];

    testWidgets('read 999+ in the narrow header and keep one width', (
      tester,
    ) async {
      final widths = <int, List<double>>{};
      for (final n in [999, 1000, 5000]) {
        await pumpHeader(tester, same(n), width: 1000);
        expect(isNarrow(), isTrue);
        for (final f in EventLogFilter.values) {
          expect(
            find.descendant(
              of: find.byKey(ValueKey('event-log-filter-${f.name}')),
              matching: find.text(n == 999 ? '999' : '999+'),
            ),
            findsOneWidget,
            reason: '${f.name} with $n',
          );
        }
        widths[n] = [for (final c in chips) tester.getSize(c).width];
      }
      expect(widths[1000], widths[5000]);
      // One more event on the edge, one more character.
      expect(widths[1000]!.first, greaterThan(widths[999]!.first));
    });

    testWidgets('keep their digits in the full header', (tester) async {
      await pumpHeader(tester, same(5000), width: 1920);
      expect(isNarrow(), isFalse);
      expect(find.text('5000'), findsNWidgets(EventLogFilter.values.length));
      expect(find.text('999+'), findsNothing);
      final full5000 = [for (final c in chips) tester.getSize(c).width];
      await pumpHeader(tester, same(1000), width: 1920);
      expect([for (final c in chips) tester.getSize(c).width], full5000);
    });
  });

  for (final n in [1, 10, 100, 1000, 5000]) {
    testWidgets('at 800 px with counts of $n the search keeps 160 px and '
        'its hint', (tester) async {
      await pumpHeader(tester, same(n), width: 800);
      final s = searchNow(tester);
      expect(isNarrow(), isTrue);
      expect(s.width, 160);
      expect(s.hint, 'Search');
      expect(s.cut, isFalse);
      expect(s.room, greaterThanOrEqualTo(s.need));
    });
  }

  group('the bare header (chips without counts)', () {
    final chipKeys = [
      for (final f in EventLogFilter.values)
        ValueKey('event-log-filter-${f.name}'),
    ];
    final buttons = [
      for (final b in ['follow', 'copy', 'clear', 'close'])
        find.byKey(ValueKey('event-log-$b')),
    ];

    /// Where the parts that must not move sit, and the chips' marks inside
    /// them, at the window's width.
    ({
      List<Rect> buttons,
      Rect search,
      Rect filtersRow,
      List<Offset> markInChip,
      List<double> chipWidths,
    })
    layout(WidgetTester tester) {
      final markOffsets = <Offset>[];
      for (final k in chipKeys) {
        final chip = find.byKey(k);
        // The chip's content row starts with its mark (All: its label).
        final content = find
            .descendant(of: chip, matching: find.byType(Row))
            .first;
        markOffsets.add(tester.getTopLeft(content) - tester.getTopLeft(chip));
      }
      return (
        buttons: [for (final b in buttons) tester.getRect(b)],
        search: tester.getRect(search),
        filtersRow: tester.getRect(
          find.byKey(const ValueKey('event-log-filters')),
        ),
        markInChip: markOffsets,
        chipWidths: [
          for (final k in chipKeys) tester.getSize(find.byKey(k)).width,
        ],
      );
    }

    testWidgets('is chosen by the room, and the search keeps 160 px', (
      tester,
    ) async {
      // 800 px: 1-digit counts fit with their counts, 2-digit ones do not.
      await pumpHeader(tester, same(1), width: 800);
      expect(find.text('1'), findsNWidgets(EventLogFilter.values.length));
      await pumpHeader(tester, same(10), width: 800);
      expect(find.text('10'), findsNothing);
      expect(searchNow(tester).width, 160);
    });

    testWidgets('moves nothing but the chips and the search room', (
      tester,
    ) async {
      await pumpHeader(tester, same(1), width: 800);
      final narrow = layout(tester);
      expect(find.text('Event log'), findsNothing);
      await pumpHeader(tester, same(10), width: 800);
      final bare = layout(tester);
      expect(find.text('Event log'), findsNothing);
      for (var i = 0; i < buttons.length; i++) {
        expect(bare.buttons[i], narrow.buttons[i], reason: 'button $i');
      }
      expect(bare.search, narrow.search);
      expect(bare.search.width, 160);
      expect(bare.filtersRow.topLeft, narrow.filtersRow.topLeft);
      expect(bare.filtersRow.height, narrow.filtersRow.height);
      expect(bare.markInChip, narrow.markInChip);
      // Only the chips' own width changed, to the mark and the padding.
      for (var i = 0; i < chipKeys.length; i++) {
        expect(
          bare.chipWidths[i],
          lessThan(narrow.chipWidths[i]),
          reason: 'chip $i',
        );
      }
      expect(bare.chipWidths.last, 9 + 14 + 9);
    });

    testWidgets('keeps the chips in the same Tab order', (tester) async {
      Future<List<Key>> tabOrder() async {
        final seen = <Key>[];
        for (var i = 0; i < EventLogFilter.values.length; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          FocusManager.instance.primaryFocus?.context?.visitAncestorElements((
            e,
          ) {
            if (chipKeys.contains(e.widget.key)) {
              seen.add(e.widget.key!);
              return false;
            }
            return true;
          });
        }
        return seen;
      }

      await pumpHeader(tester, same(1), width: 800);
      final withCounts = await tabOrder();
      await pumpHeader(tester, same(10), width: 800);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      final bare = await tabOrder();
      expect(bare, withCounts);
      // All is selected, so it takes no focus.
      expect(bare, chipKeys.sublist(1));
    });

    testWidgets('draws the focus ring around the narrower chip', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await pumpHeader(tester, same(10), width: 800);
      final alerts = find.byKey(const ValueKey('event-log-filter-alerts'));
      // All is selected and takes no focus: the first Tab is Alerts.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(shownFocusRing(tester, alerts), isNotNull);
      final ring = find
          .descendant(of: alerts, matching: find.byType(FocusRing))
          .first;
      expect(tester.getRect(ring), tester.getRect(alerts));
      expect(tester.getSize(alerts), const Size(32, 32));
    });

    testWidgets('puts the exact count in the tooltip, All included', (
      tester,
    ) async {
      final counts = {
        EventLogFilter.all: 3000,
        EventLogFilter.alerts: 1234,
        EventLogFilter.commands: 1500,
        EventLogFilter.connection: 20,
        EventLogFilter.osc: 12,
        EventLogFilter.web: 5,
      };
      await pumpHeader(tester, counts, width: 800);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final f in [EventLogFilter.alerts, EventLogFilter.all]) {
        await mouse.moveTo(
          tester.getCenter(find.byKey(ValueKey('event-log-filter-${f.name}'))),
        );
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expect(find.text('${f.label}: ${counts[f]}'), findsOneWidget);
        await mouse.moveTo(const Offset(5, 300));
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }
    });
  });

  group('in the panel', () {
    testWidgets('the header is the same from wider and from narrower, '
        'while the rows keep their own width rule', (tester) async {
      tester.view.physicalSize = const Size(1300, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              type: LogEventType.command,
              severity: LogSeverity.success,
              message: 'Shutter Close',
              projectorIp: '10.0.1.33',
              timestamp: DateTime.now(),
            ),
          );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Column(children: [Spacer(), EventLogPanel(maxHeight: 400)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool rowsNarrow() =>
          tester.widget<EventLogRow>(find.byType(EventLogRow)).narrow;
      final modes = <double, bool>{};
      for (var w = 1300.0; w >= 1100; w -= 4) {
        await resizeTo(tester, w);
        modes[w] = isNarrow();
        final s = searchNow(tester);
        expect(s.width, isNarrow() ? 160 : 204, reason: 'at $w');
        expect(s.cut, isFalse, reason: 'at $w');
        // Coming from wider the rows stay full down to 1120.
        expect(rowsNarrow(), w < eventLogNarrowBelow, reason: 'rows at $w');
      }
      expect(modes[1300], isFalse);
      expect(modes[1100], isTrue);
      // The band the old rule gave the header: narrow by the room, while
      // the rows are still full.
      expect(modes[1128], isTrue);
      for (var w = 1100.0; w <= 1300; w += 4) {
        await resizeTo(tester, w);
        expect(isNarrow(), modes[w], reason: 'at $w from narrower');
        // Coming from narrower the rows stay narrow up to 1200.
        expect(rowsNarrow(), w <= eventLogFullAbove, reason: 'rows at $w');
      }
    });

    testWidgets('goes bare at 800 px with 2-digit counts', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // 12 rows of each type: every chip has 2 digits.
      for (final type in [
        LogEventType.alert,
        LogEventType.command,
        LogEventType.connectivity,
        LogEventType.osc,
        LogEventType.web,
      ]) {
        for (var i = 0; i < 12; i++) {
          container
              .read(eventLogProvider.notifier)
              .log(
                LogEvent(
                  type: type,
                  severity: LogSeverity.info,
                  message: '${type.name} event $i',
                  timestamp: DateTime.now(),
                ),
              );
        }
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Column(children: [Spacer(), EventLogPanel(maxHeight: 400)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('event-log-filter-commands')),
          matching: find.text('12'),
        ),
        findsNothing,
      );
      expect(searchNow(tester).width, 160);
    });
  });
}
