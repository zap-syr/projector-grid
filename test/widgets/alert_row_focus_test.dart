import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_scroll_area.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/fixed_clock.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// Alerts that come and go only when the test says so.
class _Alerts extends AlertsNotifier {
  _Alerts(this.initial);

  final List<ActiveAlert> initial;

  @override
  Map<AlertKey, ActiveAlert> build() => {for (final a in initial) a.key: a};

  void clear(Iterable<ActiveAlert> alerts) {
    final keys = {for (final a in alerts) a.key};
    state = {
      for (final e in state.entries)
        if (!keys.contains(e.key)) e.key: e.value,
    };
  }

  void raise(ActiveAlert alert) => state = {...state, alert.key: alert};
}

ActiveAlert _alert(
  int node,
  AlertRule rule, {
  String item = '',
  bool acknowledged = false,
}) => ActiveAlert(
  nodeId: '$node',
  rule: rule,
  item: item,
  severity: AlertSeverity.critical,
  value: item.isEmpty ? 'No answer' : 'Error $item',
  since: minutesBeforeNoon(5),
  acknowledged: acknowledged,
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// [panel] over [alerts], with [projectors] in the project, the first three
  /// in the group Stage.
  Future<ProviderContainer> pump(
    WidgetTester tester,
    List<ActiveAlert> alerts, {
    AlertGrouping grouping = AlertGrouping.projector,
    bool sections = false,
    int projectors = 4,
    Size size = const Size(900, 900),
    Widget panel = const ActiveAlertsPanel(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alertsProvider.overrideWith(() => _Alerts(alerts)),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(alignment: Alignment.topLeft, child: panel),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.byWidget(panel)));
    final settings = c.read(appSettingsProvider.notifier);
    settings.setAlertSettings(
      c
          .read(appSettingsProvider)
          .alerts
          .copyWith(grouping: grouping, byProjectGroups: sections),
    );
    c.read(workspaceProvider.notifier)
      ..setGroups(const [
        ProjectorGroup(id: 'stage', name: 'Stage', color: 0xFFE53935),
      ])
      ..setNodes([
        for (var i = 1; i <= projectors; i++)
          ProjectorNode(
            id: '$i',
            name: 'PT-RZ$i',
            ipAddress: '10.0.0.${i + 10}',
            x: 0,
            y: 0,
            groupId: i <= 3 ? 'stage' : null,
          ),
      ]);
    await tester.pumpAndSettle();
    return c;
  }

  _Alerts notifier(ProviderContainer c) =>
      c.read(alertsProvider.notifier) as _Alerts;

  Set<AlertKey> acknowledged(ProviderContainer c) => {
    for (final a in c.read(alertsProvider).values)
      if (a.acknowledged) a.key,
  };

  Finder rowOf(ActiveAlert alert) => find.byWidgetPredicate(
    (w) => w is AlertRow && w.alert.key == alert.key,
    description: 'the row of ${alert.key}',
  );

  Finder acknowledgeOf(ActiveAlert alert) => find.descendant(
    of: rowOf(alert),
    matching: find.byType(AcknowledgeButton),
  );

  /// Tab until the focus is on [alert]'s Acknowledge, which the list may build
  /// only on the way there.
  Future<void> tabToRow(WidgetTester tester, ActiveAlert alert) async {
    for (var i = 0; i < 60; i++) {
      if (rowOf(alert).evaluate().isNotEmpty &&
          hasFocusInside(tester, acknowledgeOf(alert))) {
        return;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    fail('Tab never reached the row of ${alert.key}');
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  /// The focus is on [alert]'s own Acknowledge, and Enter takes that alert.
  Future<void> expectEnterAcknowledges(
    WidgetTester tester,
    ProviderContainer c,
    ActiveAlert alert,
  ) async {
    expect(hasFocusInside(tester, acknowledgeOf(alert)), isTrue);
    final before = acknowledged(c);
    await press(tester, LogicalKeyboardKey.enter);
    expect(acknowledged(c), {...before, alert.key});
  }

  final offline = [for (var i = 1; i <= 4; i++) _alert(i, AlertRule.offline)];

  for (final (name, grouping, sections) in [
    ('by projector', AlertGrouping.projector, false),
    ('by projector, in sections', AlertGrouping.projector, true),
    ('by alert', AlertGrouping.alert, false),
    ('by alert, in sections', AlertGrouping.alert, true),
  ]) {
    group('Active alerts $name: the focus stays with its alert when', () {
      Future<ProviderContainer> focusSecond(WidgetTester tester) async {
        final c = await pump(
          tester,
          offline,
          grouping: grouping,
          sections: sections,
        );
        expect(await tabOnto(tester, acknowledgeOf(offline[1])), isTrue);
        return c;
      }

      testWidgets('the alert above it clears', (tester) async {
        final c = await focusSecond(tester);
        notifier(c).clear([offline[0]]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('the alert above it is acknowledged elsewhere', (
        tester,
      ) async {
        final c = await focusSecond(tester);
        notifier(c).acknowledge(offline[0].key);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('the alerts above and below it go at once', (tester) async {
        final c = await focusSecond(tester);
        notifier(c).clear([offline[0], offline[2]]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('an alert is raised above it', (tester) async {
        final c = await focusSecond(tester);
        notifier(c).clear([offline[0]]);
        await tester.pumpAndSettle();
        notifier(c).raise(offline[0]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);
    });
  }

  testWidgets('the focus stays with its alert when a group above is folded', (
    tester,
  ) async {
    final c = await pump(tester, offline);
    expect(await tabOnto(tester, acknowledgeOf(offline[1])), isTrue);
    await tester.tap(find.text('10.0.0.11'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(rowOf(offline[0]), findsNothing);
    await expectEnterAcknowledges(tester, c, offline[1]);
  }, variant: windows);

  testWidgets('a group header keeps the focus when the group above goes', (
    tester,
  ) async {
    final c = await pump(tester, offline);
    Finder header(String ip) =>
        find.ancestor(of: find.text(ip), matching: find.byType(InkWell));
    expect(await tabOnto(tester, header('10.0.0.12')), isTrue);
    notifier(c).clear([offline[0]]);
    await tester.pumpAndSettle();
    expect(hasFocusInside(tester, header('10.0.0.12')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(rowOf(offline[1]), findsNothing, reason: 'its own group folds');
    expect(rowOf(offline[2]), findsOneWidget);
  }, variant: windows);

  testWidgets('the focus stays with its alert in one projector\'s panel', (
    tester,
  ) async {
    final errors = [
      for (final code in ['F301', 'F302', 'F303'])
        _alert(1, AlertRule.error, item: code),
    ];
    final c = await pump(
      tester,
      errors,
      panel: const ProjectorAlertPanel(
        node: ProjectorNode(
          id: '1',
          name: 'PT-RZ1',
          ipAddress: '10.0.0.11',
          x: 0,
          y: 0,
        ),
      ),
    );
    expect(await tabOnto(tester, acknowledgeOf(errors[1])), isTrue);
    notifier(c).clear([errors[0]]);
    await tester.pumpAndSettle();
    await expectEnterAcknowledges(tester, c, errors[1]);
  }, variant: windows);

  group('a list longer than its panel', () {
    final many = [for (var i = 1; i <= 24; i++) _alert(i, AlertRule.offline)];

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(AlertScrollArea),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    Future<ProviderContainer> pumpMany(WidgetTester tester) => pump(
      tester,
      many,
      grouping: AlertGrouping.alert,
      projectors: many.length,
      size: const Size(900, 600),
    );

    testWidgets('keeps the focus with its alert when rows above the built ones '
        'go', (tester) async {
      final c = await pumpMany(tester);
      await tabToRow(tester, many[15]);
      expect(rowOf(many[0]), findsNothing, reason: 'the first is not built');
      notifier(c).clear([many[0], many[1]]);
      await tester.pumpAndSettle();
      await expectEnterAcknowledges(tester, c, many[15]);
    }, variant: windows);

    testWidgets('builds a row that was scrolled away as its own alert', (
      tester,
    ) async {
      final c = await pumpMany(tester);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      expect(rowOf(many[1]), findsNothing);
      notifier(c).clear([many[0]]);
      await tester.pumpAndSettle();
      position(tester).jumpTo(0);
      await tester.pumpAndSettle();
      await tabToRow(tester, many[1]);
      await expectEnterAcknowledges(tester, c, many[1]);
    }, variant: windows);
  });

  testWidgets('every row of a list has a key of its own', (tester) async {
    // The same rule on several projectors, several errors on one projector,
    // and acknowledged ones beside them.
    final c = await pump(tester, [
      ...offline,
      _alert(1, AlertRule.error, item: 'F301'),
      _alert(1, AlertRule.error, item: 'F302'),
      _alert(2, AlertRule.error, item: 'F301'),
      _alert(3, AlertRule.error, item: 'F301', acknowledged: true),
      _alert(4, AlertRule.exhaustTemp, acknowledged: true),
    ]);
    List<Key> keys() => [
      for (final e
          in tester
              .widget<AlertScrollArea>(find.byType(AlertScrollArea))
              .entries)
        e.key,
    ];
    for (final grouping in AlertGrouping.values) {
      for (final sections in [false, true]) {
        c
            .read(appSettingsProvider.notifier)
            .setAlertSettings(
              c
                  .read(appSettingsProvider)
                  .alerts
                  .copyWith(grouping: grouping, byProjectGroups: sections),
            );
        await tester.pumpAndSettle();
        for (final fold in [false, true]) {
          final reason = '$grouping, sections $sections, folded $fold';
          final toggle = fold ? Icons.unfold_less : Icons.unfold_more;
          if (find.byIcon(toggle).evaluate().isNotEmpty) {
            await tester.tap(find.byIcon(toggle));
            await tester.pumpAndSettle();
          }
          expect(keys(), hasLength(greaterThan(2)), reason: reason);
          expect(keys().toSet(), hasLength(keys().length), reason: reason);
        }
      }
    }
  }, variant: windows);
}
