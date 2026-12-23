import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_scroll_area.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fixed_clock.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/list_row_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart' show pinTraditionalHighlight;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// The focus is on [alert]'s own Acknowledge, and Enter takes that alert.
  Future<void> expectEnterAcknowledges(
    WidgetTester tester,
    ProviderContainer c,
    ActiveAlert alert,
  ) async {
    expect(hasFocusInside(tester, acknowledgeOf(alert)), isTrue);
    final before = acknowledgedAlerts(c);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(acknowledgedAlerts(c), {...before, alert.key});
  }

  final offline = [
    for (var i = 1; i <= 4; i++) stagedAlert(i, AlertRule.offline),
  ];

  for (final (name, grouping, sections) in [
    ('by projector', AlertGrouping.projector, false),
    ('by projector, in sections', AlertGrouping.projector, true),
    ('by alert', AlertGrouping.alert, false),
    ('by alert, in sections', AlertGrouping.alert, true),
  ]) {
    group('Active alerts $name: the focus stays with its alert when', () {
      Future<ProviderContainer> focusSecond(WidgetTester tester) async {
        final c = await pumpAlertPanel(
          tester,
          offline,
          grouping: grouping,
          sections: sections,
        );
        await tabUntil(tester, acknowledgeOf(offline[1]));
        return c;
      }

      testWidgets('the alert above it clears', (tester) async {
        final c = await focusSecond(tester);
        stagedAlerts(c).clear([offline[0]]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('the alert above it is acknowledged elsewhere', (
        tester,
      ) async {
        final c = await focusSecond(tester);
        stagedAlerts(c).acknowledge(offline[0].key);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('the alerts above and below it go at once', (tester) async {
        final c = await focusSecond(tester);
        stagedAlerts(c).clear([offline[0], offline[2]]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);

      testWidgets('an alert is raised above it', (tester) async {
        final c = await focusSecond(tester);
        stagedAlerts(c).clear([offline[0]]);
        await tester.pumpAndSettle();
        stagedAlerts(c).raise(offline[0]);
        await tester.pumpAndSettle();
        await expectEnterAcknowledges(tester, c, offline[1]);
      }, variant: windows);
    });
  }

  testWidgets('the focus stays with its alert when a group above is folded', (
    tester,
  ) async {
    final c = await pumpAlertPanel(tester, offline);
    await tabUntil(tester, acknowledgeOf(offline[1]));
    await tester.tap(find.text('10.0.0.11'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(alertRow(offline[0]), findsNothing);
    await expectEnterAcknowledges(tester, c, offline[1]);
  }, variant: windows);

  testWidgets('a group header keeps the focus when the group above goes', (
    tester,
  ) async {
    final c = await pumpAlertPanel(tester, offline);
    final header = find.ancestor(
      of: find.text('10.0.0.12'),
      matching: find.byType(InkWell),
    );
    await tabUntil(tester, header);
    stagedAlerts(c).clear([offline[0]]);
    await tester.pumpAndSettle();
    expect(hasFocusInside(tester, header), isTrue);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(alertRow(offline[1]), findsNothing, reason: 'its own group folds');
    expect(alertRow(offline[2]), findsOneWidget);
  }, variant: windows);

  testWidgets('the focus stays with its alert in one projector\'s panel', (
    tester,
  ) async {
    final errors = [
      for (final code in ['F301', 'F302', 'F303'])
        stagedAlert(1, AlertRule.error, item: code),
    ];
    final c = await pumpAlertPanel(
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
    await tabUntil(tester, acknowledgeOf(errors[1]));
    stagedAlerts(c).clear([errors[0]]);
    await tester.pumpAndSettle();
    await expectEnterAcknowledges(tester, c, errors[1]);
  }, variant: windows);

  group('a list longer than its panel', () {
    final many = [
      for (var i = 1; i <= 24; i++) stagedAlert(i, AlertRule.offline),
    ];

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(AlertScrollArea),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    Future<ProviderContainer> pumpMany(WidgetTester tester) => pumpAlertPanel(
      tester,
      many,
      grouping: AlertGrouping.alert,
      projectors: many.length,
      size: const Size(900, 600),
    );

    testWidgets('keeps the focus with its alert when rows above the built ones '
        'go', (tester) async {
      final c = await pumpMany(tester);
      await tabUntil(tester, acknowledgeOf(many[15]));
      expect(alertRow(many[0]), findsNothing, reason: 'the first is not built');
      stagedAlerts(c).clear([many[0], many[1]]);
      await tester.pumpAndSettle();
      await expectEnterAcknowledges(tester, c, many[15]);
    }, variant: windows);

    testWidgets('builds a row that was scrolled away as its own alert', (
      tester,
    ) async {
      final c = await pumpMany(tester);
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      expect(alertRow(many[1]), findsNothing);
      stagedAlerts(c).clear([many[0]]);
      await tester.pumpAndSettle();
      position(tester).jumpTo(0);
      await tester.pumpAndSettle();
      await tabUntil(tester, acknowledgeOf(many[1]));
      await expectEnterAcknowledges(tester, c, many[1]);
    }, variant: windows);
  });

  testWidgets('every row of a list has a key of its own', (tester) async {
    // The same rule on several projectors, several errors on one projector,
    // and acknowledged ones beside them.
    final c = await pumpAlertPanel(tester, [
      ...offline,
      stagedAlert(1, AlertRule.error, item: 'F301'),
      stagedAlert(1, AlertRule.error, item: 'F302'),
      stagedAlert(2, AlertRule.error, item: 'F301'),
      stagedAlert(3, AlertRule.error, item: 'F301', acknowledged: true),
      stagedAlert(4, AlertRule.exhaustTemp, acknowledged: true),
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
