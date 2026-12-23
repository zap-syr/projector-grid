import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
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

  final offline = [
    for (var i = 1; i <= 4; i++) stagedAlert(i, AlertRule.offline),
  ];
  final eventLog = find.byKey(const ValueKey('alerts-event-log'));
  final acknowledgeAll = find.byKey(const ValueKey('alerts-acknowledge-all'));

  /// All that a wrong press could change: the alerts, what is folded, the
  /// filter and the grouping, the event log.
  List<Object?> traces(WidgetTester tester, ProviderContainer c) {
    final panel = tester.widget<AlertPanelSurface>(
      find.byType(AlertPanelSurface),
    );
    return [
      c.read(alertsProvider),
      [for (final e in panel.entries) e.key],
      panel.view,
      c.read(eventLogRequestProvider),
    ];
  }

  /// The focus waits, wears no ring, and Enter and Space do nothing, pressed
  /// or held.
  Future<void> expectWaits(
    WidgetTester tester,
    ProviderContainer c, {
    String? reason,
  }) async {
    expect(focusWaits(), isTrue, reason: reason);
    expect(shownRingCount(tester), 0, reason: reason);
    final before = traces(tester, c);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await pressKey(tester, key);
      await pressKey(tester, key, held: true);
    }
    expect(traces(tester, c), before, reason: reason);
    expect(focusWaits(), isTrue, reason: reason);
  }

  /// The focus is on [alert]'s Acknowledge with the ring, and a held Enter
  /// takes that alert and no other.
  Future<void> expectTakesOnly(
    WidgetTester tester,
    ProviderContainer c,
    ActiveAlert alert, {
    String? reason,
  }) async {
    expect(alertRow(alert), findsOneWidget, reason: reason);
    expect(
      hasFocusInside(tester, acknowledgeOf(alert)),
      isTrue,
      reason: reason,
    );
    expect(shownRingCount(tester), 1, reason: reason);
    final before = acknowledgedAlerts(c);
    await pressKey(tester, LogicalKeyboardKey.enter, held: true);
    expect(acknowledgedAlerts(c), {...before, alert.key}, reason: reason);
  }

  /// How the alert with the focus goes.
  final going = {
    'by its own Enter': (WidgetTester t, ProviderContainer c, ActiveAlert a) =>
        pressKey(t, LogicalKeyboardKey.enter),
    'by its own held Space': (
      WidgetTester t,
      ProviderContainer c,
      ActiveAlert a,
    ) => pressKey(t, LogicalKeyboardKey.space, held: true),
    'as it clears': (WidgetTester t, ProviderContainer c, ActiveAlert a) async {
      stagedAlerts(c).clear([a]);
      await t.pumpAndSettle();
    },
    'as it is acknowledged elsewhere':
        (WidgetTester t, ProviderContainer c, ActiveAlert a) async {
          stagedAlerts(c).acknowledge(a.key);
          await t.pumpAndSettle();
        },
  };

  final errors = [
    for (final code in ['F301', 'F302', 'F303', 'F304'])
      stagedAlert(1, AlertRule.error, item: code),
  ];
  const onePanel = ProjectorAlertPanel(
    node: ProjectorNode(
      id: '1',
      name: 'PT-RZ1',
      ipAddress: '10.0.0.11',
      x: 0,
      y: 0,
    ),
  );

  // With what comes before the first row once that row is gone.
  for (final (name, alerts, panel, grouping, sections, beforeRows) in [
    (
      'by projector',
      offline,
      const ActiveAlertsPanel(),
      AlertGrouping.projector,
      false,
      find.byKey(const ValueKey('alerts-filter-critical')),
    ),
    (
      'by projector, in sections',
      offline,
      const ActiveAlertsPanel(),
      AlertGrouping.projector,
      true,
      acknowledgeNamed('Acknowledge Stage'),
    ),
    (
      'by alert',
      offline,
      const ActiveAlertsPanel(),
      AlertGrouping.alert,
      false,
      acknowledgeNamed('Acknowledge alert group'),
    ),
    (
      'by alert, in sections',
      offline,
      const ActiveAlertsPanel(),
      AlertGrouping.alert,
      true,
      acknowledgeNamed('Acknowledge Stage'),
    ),
    (
      'in one projector\'s panel',
      errors,
      onePanel,
      AlertGrouping.projector,
      false,
      eventLog,
    ),
  ]) {
    group('Alerts $name: the focus waits when its own alert goes,', () {
      for (final (which, start, at, next, above) in [
        ('the first', alerts, 0, 1, null),
        ('one in the middle', alerts, 1, 2, 0),
        ('the last', alerts, 3, 2, 2),
        ('the only one', alerts.sublist(0, 1), 0, null, null),
      ]) {
        testWidgets(which, (tester) async {
          for (final MapEntry(key: how, value: go) in going.entries) {
            for (final reachedBack in [false, true]) {
              for (final back in [false, true]) {
                final reason =
                    '$how, reached ${reachedBack ? 'back' : 'forward'}, '
                    'then ${back ? 'Shift+Tab' : 'Tab'}';
                final c = await pumpAlertPanel(
                  tester,
                  start,
                  panel: panel,
                  grouping: grouping,
                  sections: sections,
                );
                if (reachedBack) await tabStep(tester, back: true);
                await tabUntil(
                  tester,
                  acknowledgeOf(start[at]),
                  back: reachedBack,
                );
                await go(tester, c, start[at]);
                expect(alertRow(start[at]), findsNothing, reason: reason);
                await expectWaits(tester, c, reason: reason);

                await tabStep(tester, back: back);
                if ((back ? above : next) case final i?) {
                  await expectTakesOnly(tester, c, alerts[i], reason: reason);
                } else if (start.length == 1 && back) {
                  // What is left above differs with how it went.
                  expect(focusWaits(), isFalse, reason: reason);
                } else {
                  expect(
                    hasFocusInside(tester, back ? beforeRows : eventLog),
                    isTrue,
                    reason: reason,
                  );
                }
              }
            }
          }
        }, variant: windows);
      }
    });
  }

  group('the focus waits when', () {
    testWidgets('its alert and the one next to it go at once', (tester) async {
      for (final (other, next, above) in [(0, 2, null), (2, 3, 0)]) {
        for (final back in [false, true]) {
          final c = await pumpAlertPanel(
            tester,
            offline,
            grouping: AlertGrouping.alert,
          );
          await tabUntil(tester, acknowledgeOf(offline[1]));
          stagedAlerts(c).clear([offline[1], offline[other]]);
          await tester.pumpAndSettle();
          await expectWaits(tester, c);
          await tabStep(tester, back: back);
          if ((back ? above : next) case final i?) {
            await expectTakesOnly(tester, c, offline[i]);
          } else {
            expect(
              hasFocusInside(
                tester,
                acknowledgeNamed('Acknowledge alert group'),
              ),
              isTrue,
            );
          }
        }
      }
    }, variant: windows);

    testWidgets('its whole group goes', (tester) async {
      final hot = [
        for (var i = 1; i <= 2; i++) stagedAlert(i, AlertRule.exhaustTemp),
      ];
      final c = await pumpAlertPanel(tester, [
        ...offline,
        ...hot,
      ], grouping: AlertGrouping.alert);
      await tabUntil(tester, acknowledgeOf(hot[0]));
      stagedAlerts(c).clear(hot);
      await tester.pumpAndSettle();
      await expectWaits(tester, c);
      await tabStep(tester);
      // It was the last group.
      await expectTakesOnly(tester, c, offline.last);
    }, variant: windows);

    testWidgets('its group is folded with the mouse', (tester) async {
      final c = await pumpAlertPanel(tester, offline);
      await tabUntil(tester, acknowledgeOf(offline[1]));
      await tester.tap(find.text('10.0.0.12'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(alertRow(offline[1]), findsNothing);
      await expectWaits(tester, c);
      await tabStep(tester);
      await expectTakesOnly(tester, c, offline[2]);
    }, variant: windows);

    testWidgets('the only group is folded with the mouse', (tester) async {
      final c = await pumpAlertPanel(
        tester,
        offline,
        grouping: AlertGrouping.alert,
      );
      await tabUntil(tester, acknowledgeOf(offline[1]));
      await tester.tap(
        find.text('4 projectors'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertRow), findsNothing);
      await expectWaits(tester, c);
      await tabStep(tester, back: true);
      expect(
        hasFocusInside(tester, acknowledgeNamed('Acknowledge alert group')),
        isTrue,
      );
    }, variant: windows);

    testWidgets('its own Acknowledge is clicked', (tester) async {
      final c = await pumpAlertPanel(tester, offline);
      await tabUntil(tester, acknowledgeOf(offline[1]));
      await tester.tap(
        acknowledgeOf(offline[1]),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(acknowledgedAlerts(c), {offline[1].key});
      await expectWaits(tester, c);
    }, variant: windows);

    testWidgets('its alert goes and comes back', (tester) async {
      final c = await pumpAlertPanel(
        tester,
        offline,
        grouping: AlertGrouping.alert,
      );
      await tabUntil(tester, acknowledgeOf(offline[1]));
      stagedAlerts(c).clear([offline[1]]);
      await tester.pumpAndSettle();
      stagedAlerts(c).raise(offline[1]);
      await tester.pumpAndSettle();
      await expectWaits(tester, c);
      await tabStep(tester);
      await expectTakesOnly(tester, c, offline[1]);
    }, variant: windows);

    testWidgets('a new alert takes the place of its own', (tester) async {
      // By projector the list follows the addresses.
      final [first, raised, own, last] = offline;
      final c = await pumpAlertPanel(tester, [first, own, last]);
      await tabUntil(tester, acknowledgeOf(own));
      stagedAlerts(c).clear([own]);
      await tester.pumpAndSettle();
      stagedAlerts(c).raise(raised);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(alertRow(raised)).dy,
        lessThan(tester.getTopLeft(alertRow(last)).dy),
      );
      await expectWaits(tester, c);
      await tabStep(tester);
      await expectTakesOnly(tester, c, raised);
    }, variant: windows);

    testWidgets('the rows around it go on changing', (tester) async {
      final c = await pumpAlertPanel(
        tester,
        offline,
        grouping: AlertGrouping.alert,
      );
      await tabUntil(tester, acknowledgeOf(offline[2]));
      for (final gone in [offline[2], offline[1], offline[0]]) {
        stagedAlerts(c).clear([gone]);
        await tester.pumpAndSettle();
        await expectWaits(tester, c);
      }
      await tabStep(tester);
      await expectTakesOnly(tester, c, offline[3]);
    }, variant: windows);

    for (final over in ['a question is open', 'the app is inactive']) {
      testWidgets('its alert goes while $over and the panel changes again', (
        tester,
      ) async {
        for (final (what, then, next)
            in <(String, void Function(ProviderContainer), ActiveAlert)>[
              (
                'another alert clears',
                (c) => stagedAlerts(c).clear([offline[3]]),
                offline[2],
              ),
              (
                'a projector is polled',
                (c) => c.read(workspaceProvider.notifier).setNodes([
                  for (final n in c.read(workspaceProvider))
                    n.id == '4' ? n.copyWith(intakeTemp: '31') : n,
                ]),
                offline[2],
              ),
              (
                'it comes back',
                (c) => stagedAlerts(c).raise(offline[1]),
                offline[1],
              ),
            ]) {
          final c = await pumpAlertPanel(
            tester,
            offline,
            grouping: AlertGrouping.alert,
          );
          await tabUntil(tester, acknowledgeOf(offline[1]));
          final question = over == 'a question is open';
          if (question) {
            showDialog<void>(
              context: tester.element(find.byType(ActiveAlertsPanel)),
              builder: (_) => AlertDialog(
                actions: [
                  TextButton(
                    autofocus: true,
                    onPressed: () {},
                    child: const Text('Yes'),
                  ),
                ],
              ),
            );
          } else {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.inactive,
            );
          }
          await tester.pumpAndSettle();
          stagedAlerts(c).clear([offline[1]]);
          await tester.pumpAndSettle();
          then(c);
          await tester.pumpAndSettle();
          if (question) {
            await pressKey(tester, LogicalKeyboardKey.escape);
          } else {
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            await tester.pumpAndSettle();
          }
          await expectWaits(tester, c, reason: what);
          await tabStep(tester);
          await expectTakesOnly(tester, c, next, reason: what);
        }
      }, variant: windows);
    }

    testWidgets('a group is acknowledged by its header', (tester) async {
      final c = await pumpAlertPanel(tester, offline);
      final header = acknowledgeNamed('Acknowledge projector').at(1);
      await tabUntil(tester, header);
      await pressKey(tester, LogicalKeyboardKey.enter, held: true);
      expect(acknowledgedAlerts(c), {offline[1].key});
      await expectWaits(tester, c);
      await tabStep(tester);
      expect(
        hasFocusInside(
          tester,
          find.ancestor(
            of: find.text('10.0.0.13'),
            matching: find.byType(InkWell),
          ),
        ),
        isTrue,
        reason: 'the next header',
      );
      await tabStep(tester, back: true);
      expect(hasFocusInside(tester, acknowledgeOf(offline[0])), isTrue);
    }, variant: windows);

    testWidgets('Acknowledge all goes', (tester) async {
      final c = await pumpAlertPanel(tester, offline);
      await tabUntil(tester, acknowledgeAll);
      await pressKey(tester, LogicalKeyboardKey.enter, held: true);
      expect(acknowledgeAll, findsNothing);
      expect(acknowledgedAlerts(c), {for (final a in offline) a.key});
      await expectWaits(tester, c);
      await tabStep(tester, back: true);
      expect(hasFocusInside(tester, eventLog), isTrue);
    }, variant: windows);

    testWidgets('most of a long list goes at once', (tester) async {
      final many = [
        for (var i = 1; i <= 30; i++) stagedAlert(i, AlertRule.offline),
      ];
      final c = await pumpAlertPanel(
        tester,
        many,
        grouping: AlertGrouping.alert,
        projectors: many.length,
        size: const Size(900, 600),
      );
      await tabUntil(tester, acknowledgeOf(many[18]));
      stagedAlerts(c).clear(many.sublist(4, 22));
      await tester.pumpAndSettle();
      await expectWaits(tester, c);
      await tabStep(tester);
      await expectTakesOnly(tester, c, many[22]);
    }, variant: windows);
  });

  testWidgets('no row, header or button moves while the focus waits', (
    tester,
  ) async {
    List<Rect> rects() => [
      for (final type in [
        AlertPanelSurface,
        AlertPanelHeader,
        AlertRow,
        AcknowledgeButton,
        AlertPanelFooter,
      ])
        for (final e in find.byType(type).evaluate())
          tester.getRect(find.byWidget(e.widget)),
    ];
    var c = await pumpAlertPanel(tester, offline);
    stagedAlerts(c).clear([offline[1]]);
    await tester.pumpAndSettle();
    final without = rects();

    c = await pumpAlertPanel(tester, offline);
    await tabUntil(tester, acknowledgeOf(offline[1]));
    stagedAlerts(c).clear([offline[1]]);
    await tester.pumpAndSettle();
    expect(focusWaits(), isTrue);
    expect(rects(), without);
    await tabStep(tester);
    expect(shownRingCount(tester), 1);
    expect(rects(), without);
  }, variant: windows);

  group('the focus is let go', () {
    Future<ProviderContainer> waiting(WidgetTester tester) async {
      final c = await pumpAlertPanel(
        tester,
        offline,
        beside: const SizedBox(width: 300, child: TextField()),
      );
      await tabUntil(tester, acknowledgeOf(offline[1]));
      stagedAlerts(c).clear([offline[1]]);
      await tester.pumpAndSettle();
      expect(focusWaits(), isTrue);
      return c;
    }

    testWidgets('when the list is grouped or filtered anew', (tester) async {
      for (final click in [
        find.bySemanticsLabel('By alert'),
        find.byIcon(Icons.layers_outlined),
        find.byKey(const ValueKey('alerts-filter-critical')),
      ]) {
        final c = await waiting(tester);
        await tester.tap(click, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        final before = traces(tester, c);
        await pressKey(tester, LogicalKeyboardKey.enter);
        expect(traces(tester, c), before);
        // From the start of the panel, not from the place in the old list.
        await tabStep(tester);
        expect(
          hasFocusInside(tester, find.byType(AlertPanelHeader)),
          isTrue,
          reason: '$click',
        );
      }
    }, variant: windows);

    testWidgets('when a click puts it elsewhere', (tester) async {
      final c = await waiting(tester);
      await tester.tap(find.byType(TextField), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(hasFocusInside(tester, find.byType(TextField)), isTrue);
      stagedAlerts(c).clear([offline[0]]);
      await tester.pumpAndSettle();
      expect(hasFocusInside(tester, find.byType(TextField)), isTrue);
    }, variant: windows);
  });

  testWidgets('a list without the focus never takes it', (tester) async {
    final c = await pumpAlertPanel(
      tester,
      offline,
      beside: const SizedBox(width: 300, child: TextField()),
    );
    // Neither from nothing nor from a control outside.
    final nothing = FocusManager.instance.primaryFocus;
    stagedAlerts(c).clear([offline[0]]);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, nothing);

    await tester.tap(acknowledgeOf(offline[1]), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(acknowledgedAlerts(c), {offline[1].key});
    expect(FocusManager.instance.primaryFocus, nothing);

    // The focus was in the list, and went on.
    await tabUntil(tester, acknowledgeOf(offline[2]));
    await tabUntil(tester, find.byType(TextField), back: true);
    stagedAlerts(c).clear([offline[2]]);
    await tester.pumpAndSettle();
    expect(hasFocusInside(tester, find.byType(TextField)), isTrue);
  }, variant: windows);

  testWidgets('in the panel of the status bar the focus waits, and closing '
      'gives the keys back to the window', (tester) async {
    final item = find.byKey(const ValueKey('status-alerts'));
    for (final escape in [true, false]) {
      await tester.pumpWidget(const SizedBox());
      await pumpApp(
        tester,
        FakeProtocolService(),
        overrides: [alertsProvider.overrideWith(() => StagedAlerts(offline))],
      );
      final c = appContainer(tester);
      stageProjectors(c, 4);
      await tester.pumpAndSettle();
      final before = FocusManager.instance.primaryFocus;

      await tester.tap(item.hitTestable(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(ActiveAlertsPanel), findsOneWidget);
      await tabUntil(tester, acknowledgeOf(offline[1]));
      stagedAlerts(c).clear([offline[1]]);
      await tester.pumpAndSettle();
      await expectWaits(tester, c);

      if (escape) {
        await pressKey(tester, LogicalKeyboardKey.escape);
      } else {
        await tester.tapAt(const Offset(900, 400));
        await tester.pumpAndSettle();
      }
      expect(find.byType(ActiveAlertsPanel), findsNothing);
      expect(focusWaits(), isFalse);
      expect(FocusManager.instance.primaryFocus, before, reason: '$escape');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(acknowledgedAlerts(c), isEmpty);
      expect(find.byType(ActiveAlertsPanel), findsNothing);
    }
  }, variant: windows);
}
