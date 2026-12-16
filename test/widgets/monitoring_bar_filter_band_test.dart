import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_filter.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_search_hint.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_filter_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_bar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

enum _Step { compact, icons, full }

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  final search = find.byKey(const ValueKey('monitoring-search'));
  final count = find.byKey(const ValueKey('monitoring-shown-count'));

  /// The bar over [total] projectors, [online] of them connected, at 800 px.
  Future<ProviderContainer> pumpBar(
    WidgetTester tester, {
    required int total,
    required int online,
    required bool quick,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = makeContainer(FakeProtocolService());
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= total; i++)
        node(
          '$i',
          status: i <= online
              ? ConnectionStatus.connected
              : ConnectionStatus.offline,
        ),
    ]);
    if (quick) {
      c
          .read(monitoringFilterProvider.notifier)
          .setQuick(MonitoringQuickFilter.online);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: MonitoringBar()),
        ),
      ),
    );
    return c;
  }

  Future<void> resizeTo(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 600);
    await tester.pump();
  }

  _Step stepNow() {
    if (find.text('Online').evaluate().isNotEmpty) return _Step.full;
    if (find.textContaining('Group by').evaluate().isNotEmpty) {
      return _Step.icons;
    }
    return _Step.compact;
  }

  /// The widths from 800 to 1920 where the step changes, with the step
  /// from there on.
  Future<Map<double, _Step>> switches(WidgetTester tester) async {
    final out = <double, _Step>{};
    _Step? last;
    for (var w = 800.0; w <= 1920; w += 1) {
      await resizeTo(tester, w);
      final step = stepNow();
      if (step != last) out[w] = step;
      last = step;
    }
    return out;
  }

  /// The placeholder as drawn: its paragraph, whether it is cut, and what
  /// the field's text gets beside its width.
  ({String hint, bool cut, double room, double need}) hintNow(
    WidgetTester tester,
  ) {
    final hints = find.descendant(
      of: search,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.data == monitoringSearchHintLong ||
                w.data == monitoringSearchHintShort),
      ),
    );
    final room = tester
        .getSize(
          find.descendant(of: search, matching: find.byType(EditableText)),
        )
        .width;
    // No hint at all is never cut.
    if (hints.evaluate().isEmpty) {
      return (hint: '', cut: false, room: room, need: 0);
    }
    expect(hints, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(hints);
    return (
      hint: tester.widget<Text>(hints).data!,
      cut: paragraph.didExceedMaxLines,
      room: room,
      need: paragraph.getMaxIntrinsicWidth(double.infinity),
    );
  }

  group('with a quick filter on', () {
    // `4 of 4` and `12 of 120`: the count the search shows at its end.
    for (final (total, online, countText) in [
      (4, 4, '4 of 4'),
      (120, 12, '12 of 120'),
      (120, 120, '120 of 120'),
    ]) {
      testWidgets('"$countText": the hint is whole from 1036 to 1060 and at '
          '1280${total == 4 ? ', and at 800' : ''}', (tester) async {
        await pumpBar(tester, total: total, online: online, quick: true);
        // The compact bar is the last step: with 3-digit counts it leaves
        // the search at 800 px less than `Search` and `12 of 120` need, and
        // no step can give more; the hint is left out there (see below).
        for (final w in [
          if (total == 4) 800.0,
          for (var w = 1036.0; w <= 1060; w += 1) w,
          1280.0,
        ]) {
          await resizeTo(tester, w);
          expect(
            tester.widget<Text>(count).data,
            countText,
            reason: 'the count at $w',
          );
          final h = hintNow(tester);
          expect(h.cut, isFalse, reason: '"${h.hint}" is cut at $w');
          expect(
            h.room,
            greaterThanOrEqualTo(h.need),
            reason: 'the text room beside "$countText" at $w',
          );
          // No width is left for the long hint beside a count.
          expect(h.hint, monitoringSearchHintShort, reason: 'at $w');
        }
      });
    }

    testWidgets('the placeholder is never cut from 800 to 1920', (
      tester,
    ) async {
      await pumpBar(tester, total: 4, online: 4, quick: true);
      for (var w = 800.0; w <= 1920; w += 1) {
        await resizeTo(tester, w);
        final h = hintNow(tester);
        expect(h.cut, isFalse, reason: '"${h.hint}" is cut at $w');
      }
    });

    testWidgets('a step above compact is only chosen where the hint is whole', (
      tester,
    ) async {
      await pumpBar(tester, total: 120, online: 12, quick: true);
      for (var w = 800.0; w <= 1920; w += 1) {
        await resizeTo(tester, w);
        final h = hintNow(tester);
        expect(h.cut, isFalse, reason: '"${h.hint}" is cut at $w');
        // The hint is only left out where the compact bar has no room for it.
        if (h.hint.isEmpty) {
          expect(stepNow(), _Step.compact, reason: 'at $w');
        }
      }
    });

    for (final (total, online, countText) in [
      (120, 12, '12 of 120'),
      (120, 120, '120 of 120'),
    ]) {
      testWidgets('"$countText" at 800: no hint, and nothing moves for it', (
        tester,
      ) async {
        // The reference: the same field with its hint (4 projectors).
        Future<
          ({
            Rect field,
            double iconLeft,
            double textLeft,
            double countRight,
            double height,
          })
        >
        measure(int total, int online, bool quick) async {
          await pumpBar(tester, total: total, online: online, quick: quick);
          final field = tester.getRect(search);
          return (
            field: field,
            iconLeft:
                tester
                    .getCenter(
                      find.descendant(
                        of: search,
                        matching: find.byIcon(Icons.search),
                      ),
                    )
                    .dx -
                field.left,
            textLeft:
                tester
                    .getTopLeft(
                      find.descendant(
                        of: search,
                        matching: find.byType(EditableText),
                      ),
                    )
                    .dx -
                field.left,
            countRight: quick
                ? field.right - tester.getRect(count).right
                : double.nan,
            height: field.height,
          );
        }

        final withHint = await measure(4, 4, true);
        expect(hintNow(tester).hint, monitoringSearchHintShort);
        final noCount = await measure(total, online, false);
        final bare = await measure(total, online, true);
        expect(tester.widget<Text>(count).data, countText);
        final h = hintNow(tester);
        expect(h.hint, isEmpty, reason: 'no hint where `Search` would be cut');
        expect(h.cut, isFalse);
        // The field is where it is without the filter (the hint changes
        // nothing about it), and its parts sit as they do with the hint.
        expect(bare.field, noCount.field);
        expect(bare.iconLeft, withHint.iconLeft);
        expect(bare.textLeft, withHint.textLeft);
        expect(bare.countRight, withHint.countRight);
        expect(bare.height, withHint.height);
        // And it is the room that is missing: the short hint is 47.3 px.
        expect(h.room, lessThan(47.3));
      });
    }

    testWidgets('the icon filters step waits for the search\'s room', (
      tester,
    ) async {
      await pumpBar(tester, total: 4, online: 4, quick: true);
      final s = await switches(tester);
      // The step starts where `Search` and `4 of 4` fit, not where the 160
      // px it promised did (1041 before); the full step is unchanged.
      expect(s, {
        800.0: _Step.compact,
        1064.0: _Step.icons,
        1316.0: _Step.full,
      });
    });

    testWidgets('a longer count moves the step on', (tester) async {
      await pumpBar(tester, total: 120, online: 12, quick: true);
      final s = await switches(tester);
      // 1071 and 1346 before.
      expect(s, {
        800.0: _Step.compact,
        1112.0: _Step.icons,
        1346.0: _Step.full,
      });
    });
  });

  group('without a filter', () {
    // The steps on the base, recorded before the change.
    testWidgets('the steps switch where they did (4 projectors)', (
      tester,
    ) async {
      await pumpBar(tester, total: 4, online: 4, quick: false);
      final s = await switches(tester);
      expect(s, {
        800.0: _Step.compact,
        1041.0: _Step.icons,
        1316.0: _Step.full,
      });
    });

    testWidgets('the steps switch where they did (120 projectors)', (
      tester,
    ) async {
      await pumpBar(tester, total: 120, online: 12, quick: false);
      final s = await switches(tester);
      expect(s, {
        800.0: _Step.compact,
        1071.0: _Step.icons,
        1346.0: _Step.full,
      });
    });

    testWidgets('a typed search alone keeps the steps too', (tester) async {
      final c = await pumpBar(tester, total: 4, online: 4, quick: false);
      c.read(monitoringFilterProvider.notifier).setQuery('10.0.0');
      await tester.pump();
      final s = await switches(tester);
      expect(s, {
        800.0: _Step.compact,
        1041.0: _Step.icons,
        1316.0: _Step.full,
      });
    });
  });
}
