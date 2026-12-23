import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_scroll_area.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fixed_clock.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/list_row_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart'
    show pinTraditionalHighlight, shownRingCount;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  final list = find.descendant(
    of: find.byType(AlertScrollArea),
    matching: find.byType(ListView),
  );

  ScrollPosition position(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      )
      .position;

  /// [alert]'s row is wholly in the list's box, its button with the ring clear
  /// of the fades, and the ring is painted.
  void expectInView(WidgetTester tester, ActiveAlert alert, String reason) {
    expect(alertRow(alert), findsOneWidget, reason: reason);
    expect(
      hasFocusInside(tester, acknowledgeOf(alert)),
      isTrue,
      reason: reason,
    );
    expect(shownRingCount(tester), 1, reason: reason);
    final box = tester.getRect(list);
    final row = tester.getRect(alertRow(alert));
    expect(row.top, greaterThanOrEqualTo(box.top), reason: reason);
    expect(row.bottom, lessThanOrEqualTo(box.bottom), reason: reason);
    final ring = tester.getRect(acknowledgeOf(alert)).inflate(4);
    final p = position(tester);
    if (p.pixels > 2) {
      expect(ring.top, greaterThanOrEqualTo(box.top + 28), reason: reason);
    }
    if (p.pixels < p.maxScrollExtent - 2) {
      expect(ring.bottom, lessThanOrEqualTo(box.bottom - 36), reason: reason);
    }
  }

  // Each alert started at a time of its own, so the order is never open: the
  // list has the newest first.
  for (final (name, panel, make) in [
    (
      'Active alerts',
      const ActiveAlertsPanel(),
      (int i, DateTime since, {DateTime? restoredAt}) => stagedAlert(
        i,
        AlertRule.offline,
        since: since,
        restoredAt: restoredAt,
      ),
    ),
    (
      'one projector\'s panel',
      const ProjectorAlertPanel(
        node: ProjectorNode(
          id: '1',
          name: 'PT-RZ1',
          ipAddress: '10.0.0.11',
          x: 0,
          y: 0,
        ),
      ),
      (int i, DateTime since, {DateTime? restoredAt}) => stagedAlert(
        1,
        AlertRule.error,
        item: 'F$i',
        since: since,
        restoredAt: restoredAt,
      ),
    ),
  ]) {
    group('$name: the row with the focus stays in view when', () {
      ActiveAlert at(int i, int minutes) => make(
        i,
        minutesBeforeNoon(minutes).subtract(Duration(seconds: i % 100)),
      );
      final twenty = [for (var i = 1; i <= 20; i++) at(i, 5)];
      List<ActiveAlert> newer(int n) => [
        for (var i = 0; i < n; i++) at(100 + i, 2),
      ];
      List<ActiveAlert> older(int n) => [
        for (var i = 0; i < n; i++) at(200 + i, 30),
      ];

      Future<ProviderContainer> start(
        WidgetTester tester,
        List<ActiveAlert> alerts,
        ActiveAlert focus,
      ) async {
        final c = await pumpAlertPanel(
          tester,
          alerts,
          panel: panel,
          grouping: AlertGrouping.alert,
          projectors: 1,
          size: const Size(900, 600),
        );
        await tabUntil(tester, acknowledgeOf(focus));
        expect(position(tester).maxScrollExtent, greaterThan(200));
        return c;
      }

      /// Right in the frame of the change, and once all has settled; Enter
      /// then takes that alert and no other.
      Future<void> expectStays(
        WidgetTester tester,
        ProviderContainer c,
        ActiveAlert alert,
        String reason,
      ) async {
        await tester.pump();
        expectInView(tester, alert, '$reason, in one frame');
        await tester.pumpAndSettle();
        expectInView(tester, alert, reason);
        await pressKey(tester, LogicalKeyboardKey.enter, held: true);
        expect(acknowledgedAlerts(c), {alert.key}, reason: reason);
      }

      for (final (where, others) in [('above', newer), ('below', older)]) {
        testWidgets('alerts are raised $where it', (tester) async {
          for (final i in [0, 4, 19]) {
            for (final n in [1, 8, 9, 50]) {
              final c = await start(tester, twenty, twenty[i]);
              others(n).forEach(stagedAlerts(c).raise);
              await expectStays(tester, c, twenty[i], 'row $i, $n $where');
            }
          }
        }, variant: windows);
      }

      testWidgets('most of the alerts above or below it clear', (tester) async {
        final all = [...newer(50), ...twenty, ...older(50)];
        for (final i in [50, 60, 69]) {
          for (final (what, gone) in [
            ('above', all.sublist(2, i)),
            ('below', all.sublist(i + 1, all.length - 2)),
            (
              'on both sides',
              [...all.sublist(0, i - 8), ...all.sublist(i + 9)],
            ),
          ]) {
            final c = await start(tester, all, all[i]);
            stagedAlerts(c).clear(gone);
            await expectStays(tester, c, all[i], 'row $i, $what');
          }
        }
      }, variant: windows);

      testWidgets('it is sorted to the end or to the start', (tester) async {
        final alerts = [
          for (final a in twenty) a.copyWith(severity: AlertSeverity.warning),
        ];
        for (final i in [0, 4, 19]) {
          for (final end in [true, false]) {
            final a = alerts[i];
            final c = await start(tester, alerts, a);
            stagedAlerts(c).raise(
              end
                  // Over, and waiting to be acknowledged: after all others.
                  ? make(
                      i + 1,
                      a.since,
                      restoredAt: minutesBeforeNoon(1),
                    ).copyWith(severity: AlertSeverity.warning)
                  : a.copyWith(severity: AlertSeverity.critical),
            );
            await expectStays(tester, c, a, 'row $i, to the end $end');
          }
        }
      }, variant: windows);

      testWidgets('Enter is pressed before the change is drawn', (
        tester,
      ) async {
        final c = await start(tester, twenty, twenty[4]);
        newer(9).forEach(stagedAlerts(c).raise);
        expectInView(tester, twenty[4], 'still drawn as it was');
        await pressKey(tester, LogicalKeyboardKey.enter, held: true);
        expect(acknowledgedAlerts(c), {twenty[4].key});
      }, variant: windows);

      testWidgets('the list is at its limit', (tester) async {
        for (final up in [true, false]) {
          final a = up ? twenty.last : twenty.first;
          final c = await start(tester, twenty, a);
          final p = position(tester);
          p.jumpTo(up ? p.maxScrollExtent : 0);
          await tester.pumpAndSettle();
          // As many come as go: the height stays the same.
          stagedAlerts(c).clear(twenty.sublist(8, 14));
          (up ? newer(6) : older(6)).forEach(stagedAlerts(c).raise);
          await expectStays(tester, c, a, 'at the end $up');
        }
      }, variant: windows);

      testWidgets('the list is being scrolled', (tester) async {
        final c = await start(tester, twenty, twenty[4]);
        position(tester).animateTo(
          position(tester).maxScrollExtent,
          duration: const Duration(seconds: 1),
          curve: Curves.linear,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        newer(9).forEach(stagedAlerts(c).raise);
        await tester.pump(const Duration(milliseconds: 16));
        await expectStays(tester, c, twenty[4], 'scrolled');
      }, variant: windows);
    });

    group('$name: a row out of sight', () {
      final many = [
        for (var i = 1; i <= 30; i++)
          make(i, minutesBeforeNoon(5).subtract(Duration(seconds: i))),
      ];

      testWidgets('takes no key, the first one brings it back', (tester) async {
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ]) {
          for (final wheel in [true, false]) {
            final c = await pumpAlertPanel(
              tester,
              wheel ? many : many.sublist(12),
              panel: panel,
              grouping: AlertGrouping.alert,
              projectors: 1,
              size: const Size(900, 600),
            );
            final own = many[15];
            await tabUntil(tester, acknowledgeOf(own));
            if (wheel) {
              final p = TestPointer(9, PointerDeviceKind.mouse)
                ..hover(tester.getCenter(list));
              await tester.sendEventToBinding(p.scroll(const Offset(0, -2000)));
            } else {
              // After a click the list does not move by itself.
              await tester.tapAt(
                const Offset(880, 580),
                kind: PointerDeviceKind.mouse,
              );
              await tester.pump();
              many.sublist(0, 12).forEach(stagedAlerts(c).raise);
            }
            await tester.pumpAndSettle();
            expect(position(tester).pixels, wheel ? 0 : isNonNegative);
            expect(
              alertRow(own).evaluate().isNotEmpty &&
                  tester
                      .getRect(list)
                      .contains(tester.getCenter(acknowledgeOf(own))),
              isFalse,
            );

            await pressKey(tester, key, held: true);
            expect(acknowledgedAlerts(c), isEmpty);
            expectInView(tester, own, 'wheel $wheel');
            await pressKey(tester, key, held: true);
            expect(acknowledgedAlerts(c), {own.key});
          }
        }
      }, variant: windows);

      Future<ProviderContainer> start(WidgetTester tester) => pumpAlertPanel(
        tester,
        many,
        panel: panel,
        grouping: AlertGrouping.alert,
        projectors: 1,
        size: const Size(900, 400),
      );

      testWidgets('is not reached by Tab while the list still keeps it', (
        tester,
      ) async {
        const frame = Duration(milliseconds: 16);
        for (final last in [true, false]) {
          for (final back in [true, false]) {
            final c = await start(tester);
            final left = last ? many.last : many.first;
            await tabUntil(tester, acknowledgeOf(left));
            await tabStep(tester, back: !last, settle: false);
            await tester.pump(frame);
            // To the other end, while the highlight it had still fades.
            stagedAlerts(c).raise(
              make(last ? many.length : 1, minutesBeforeNoon(last ? 1 : 50)),
            );
            await tester.pump(frame);
            for (var i = 0; i < 3; i++) {
              await tabStep(tester, back: back, settle: false);
              final box =
                  FocusManager.instance.primaryFocus!.context!
                          .findRenderObject()!
                      as RenderBox;
              expect(
                box.localToGlobal(Offset.zero).isFinite,
                isTrue,
                reason: 'last $last, back $back, step $i',
              );
              await tester.pump(frame);
            }
            await tester.pumpAndSettle();
          }
        }
      }, variant: windows);

      testWidgets('just past the edge is reached by Tab, there and back', (
        tester,
      ) async {
        await start(tester);
        await tabUntil(tester, acknowledgeOf(many.first));
        for (final a in many.skip(1)) {
          await tabStep(tester);
          expectInView(tester, a, 'on to ${a.key}');
        }
        for (final a in many.reversed.skip(1)) {
          await tabStep(tester, back: true);
          expectInView(tester, a, 'back to ${a.key}');
        }
      }, variant: windows);

      testWidgets('goes, and Tab goes on from its place', (tester) async {
        final c = await start(tester);
        await tabUntil(tester, acknowledgeOf(many[15]));
        final there = position(tester).pixels;
        position(tester).pointerScroll(-2000);
        await tester.pumpAndSettle();
        stagedAlerts(c).clear([many[15]]);
        await tester.pumpAndSettle();
        expect(focusWaits(), isTrue);
        position(tester).jumpTo(there);
        await tester.pumpAndSettle();
        await tabStep(tester);
        expect(hasFocusInside(tester, acknowledgeOf(many[16])), isTrue);
      }, variant: windows);
    });
  }
}
