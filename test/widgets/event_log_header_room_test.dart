import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/event_log_view.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_header.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';

import '../helpers/app_fonts.dart';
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
                  narrow: EventLogHeader.narrowFor(context, c.maxWidth, counts),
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
    for (final narrow in [false, true]) {
      for (final n in [0, 7, 42, 999, 1000, 5000]) {
        testWidgets('${narrow ? 'narrow' : 'full'} with counts of $n', (
          tester,
        ) async {
          await pumpHeader(tester, same(n), width: narrow ? 800 : 1920);
          expect(isNarrow(), narrow);
          final context = tester.element(search);
          expect(
            EventLogHeader.estimatedFiltersWidth(
              context,
              same(n),
              narrow: narrow,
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
        await pumpHeader(tester, same(n), width: 800);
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

  testWidgets('at 800 px the narrow search keeps 160 px and its hint', (
    tester,
  ) async {
    await pumpHeader(tester, same(1), width: 800);
    final s = searchNow(tester);
    expect(isNarrow(), isTrue);
    expect(s.width, 160);
    expect(s.hint, 'Search');
    expect(s.cut, isFalse);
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
  });
}
