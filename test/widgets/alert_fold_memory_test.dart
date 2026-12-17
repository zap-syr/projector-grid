import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/acked_fold_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

class _Alerts extends AlertsNotifier {
  _Alerts(this.initial);

  final List<ActiveAlert> initial;

  @override
  Map<AlertKey, ActiveAlert> build() => {for (final a in initial) a.key: a};
}

final _since = DateTime.now().subtract(const Duration(minutes: 5));

ActiveAlert _alert(String node, int n, {required bool acked}) => ActiveAlert(
  nodeId: node,
  rule: AlertRule.error,
  item: 'E$n',
  severity: AlertSeverity.critical,
  value: 'Error $n',
  since: _since,
  acknowledged: acked,
  restoredAt: null,
);

/// [open] to acknowledge and [acked] acknowledged alerts of one projector.
List<ActiveAlert> _alertsOf(String node, {required int open, int acked = 0}) =>
    [
      for (var i = 0; i < open; i++) _alert(node, i, acked: false),
      for (var i = 0; i < acked; i++) _alert(node, 100 + i, acked: true),
    ];

ProjectorNode _node(String id) =>
    ProjectorNode(id: id, name: 'PT-$id', ipAddress: '10.0.0.$id', x: 0, y: 0);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  // Nodes 1 and 2 start with the fold closed (a to-do alert and four
  // acknowledged); 3 starts open (acknowledged ones only); 4 starts open
  // (a to-do alert and three acknowledged).
  final alerts = [
    ..._alertsOf('1', open: 1, acked: 4),
    ..._alertsOf('2', open: 1, acked: 4),
    ..._alertsOf('3', open: 0, acked: 2),
    ..._alertsOf('4', open: 1, acked: 3),
  ];

  ProviderContainer newContainer() {
    final container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        alertsProvider.overrideWith(() => _Alerts(alerts)),
      ],
    );
    addTearDown(container.dispose);
    container.read(workspaceProvider.notifier).setNodes([
      for (final id in ['1', '2', '3', '4']) _node(id),
    ]);
    return container;
  }

  Future<void> pumpPanel(
    WidgetTester tester,
    ProviderContainer container,
    Widget? panel,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(alignment: Alignment.topLeft, child: panel),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget projectorPanel(String id) =>
      ProjectorAlertPanel(key: ValueKey('panel-$id'), node: _node(id));

  // The header's chevron: a quarter turn while open. The lines themselves are
  // built lazily, so a closed-looking list could just be scrolled away.
  bool foldOpen() {
    final chevron = find
        .descendant(
          of: find.byType(AcknowledgedHeader),
          matching: find.byType(AnimatedRotation),
        )
        .evaluate()
        .single
        .widget;
    return (chevron as AnimatedRotation).turns == 0.25;
  }

  Future<void> toggleFold(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AcknowledgedHeader),
        matching: find.byType(InkWell),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  group('the Acknowledged fold is remembered for the session', () {
    testWidgets(
      'remembers the acknowledged fold after the Active alerts panel closes and reopens',
      (tester) async {
        final container = newContainer();
        await pumpPanel(tester, container, const ActiveAlertsPanel());
        expect(foldOpen(), isFalse);
        await toggleFold(tester);
        expect(foldOpen(), isTrue);

        await pumpPanel(tester, container, null);
        expect(find.byType(ActiveAlertsPanel), findsNothing);
        await pumpPanel(tester, container, const ActiveAlertsPanel());
        expect(foldOpen(), isTrue, reason: 'the choice outlives the panel');

        await toggleFold(tester);
        await pumpPanel(tester, container, null);
        await pumpPanel(tester, container, const ActiveAlertsPanel());
        expect(foldOpen(), isFalse, reason: 'a closed choice is kept too');
      },
      variant: windows,
    );

    testWidgets(
      'remembers the acknowledged fold after a projector panel closes and reopens',
      (tester) async {
        final container = newContainer();
        await pumpPanel(tester, container, projectorPanel('1'));
        expect(foldOpen(), isFalse);
        await toggleFold(tester);
        expect(foldOpen(), isTrue);

        await pumpPanel(tester, container, null);
        await pumpPanel(tester, container, projectorPanel('1'));
        expect(foldOpen(), isTrue, reason: 'the choice outlives the panel');
      },
      variant: windows,
    );

    testWidgets('the two panels keep their acknowledged folds apart', (
      tester,
    ) async {
      final container = newContainer();
      await pumpPanel(tester, container, const ActiveAlertsPanel());
      await toggleFold(tester);
      expect(foldOpen(), isTrue);

      // Node 1's own panel still follows the rule: closed.
      await pumpPanel(tester, container, projectorPanel('1'));
      expect(foldOpen(), isFalse);
      await toggleFold(tester);
      expect(foldOpen(), isTrue);
      expect(container.read(ackedFoldProvider), {
        AckedFoldPanel.active: true,
        AckedFoldPanel.projector: true,
      });

      // Closing it in the projector panel leaves the Active alerts one.
      await toggleFold(tester);
      await pumpPanel(tester, container, const ActiveAlertsPanel());
      expect(foldOpen(), isTrue);
    }, variant: windows);

    testWidgets(
      'one projector\'s acknowledged fold choice carries to another projector\'s panel',
      (tester) async {
        final container = newContainer();
        await pumpPanel(tester, container, projectorPanel('1'));
        await toggleFold(tester);
        expect(foldOpen(), isTrue);

        // Node 2 alone would start closed.
        await pumpPanel(tester, container, projectorPanel('2'));
        expect(foldOpen(), isTrue);

        await toggleFold(tester);
        await pumpPanel(tester, container, projectorPanel('3'));
        expect(foldOpen(), isFalse, reason: 'node 3 would start open');
      },
      variant: windows,
    );

    testWidgets('the default fold rule applies before any toggle', (
      tester,
    ) async {
      final container = newContainer();
      // To do and more than three acknowledged: closed.
      await pumpPanel(tester, container, projectorPanel('1'));
      expect(foldOpen(), isFalse);
      // Only acknowledged ones: open.
      await pumpPanel(tester, container, projectorPanel('3'));
      expect(foldOpen(), isTrue);
      // To do and three acknowledged: open.
      await pumpPanel(tester, container, projectorPanel('4'));
      expect(foldOpen(), isTrue);
      expect(container.read(ackedFoldProvider), isEmpty);

      // The Active alerts panel: 3 to do, 13 acknowledged.
      await pumpPanel(tester, container, const ActiveAlertsPanel());
      expect(foldOpen(), isFalse);

      // A new session starts from the rule again.
      await toggleFold(tester);
      expect(foldOpen(), isTrue);
      final fresh = newContainer();
      await pumpPanel(tester, fresh, const ActiveAlertsPanel());
      expect(foldOpen(), isFalse);
    }, variant: windows);
  });
}
