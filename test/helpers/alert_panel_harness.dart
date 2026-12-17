import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/anchored_panel_layout.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import 'fake_protocol_service.dart';

final _since = DateTime.now().subtract(const Duration(minutes: 5));

/// Twenty alerts on fourteen projectors: eight offline and six hot ones to
/// acknowledge, and six offline ones already acknowledged. A list that
/// scrolls in a window of 800 px or less, with an Acknowledged fold at its
/// end.
class ManyAlerts extends AlertsNotifier {
  @override
  Map<AlertKey, ActiveAlert> build() {
    ActiveAlert alert(
      int node,
      AlertRule rule,
      AlertSeverity severity,
      String value, {
      bool acknowledged = false,
    }) => ActiveAlert(
      nodeId: '$node',
      rule: rule,
      item: '',
      severity: severity,
      value: value,
      since: _since,
      acknowledged: acknowledged,
      restoredAt: null,
    );
    final alerts = [
      for (var i = 1; i <= 8; i++)
        alert(i, AlertRule.offline, AlertSeverity.critical, 'No answer'),
      for (var i = 1; i <= 6; i++)
        alert(i, AlertRule.exhaustTemp, AlertSeverity.warning, '5$i C'),
      for (var i = 9; i <= 14; i++)
        alert(
          i,
          AlertRule.offline,
          AlertSeverity.critical,
          'No answer',
          acknowledged: true,
        ),
    ];
    return {for (final a in alerts) a.key: a};
  }
}

/// One projector with an alert to acknowledge and five acknowledged ones: the
/// Acknowledged fold starts closed, at the end of a short list.
class OneProjectorAlerts extends AlertsNotifier {
  @override
  Map<AlertKey, ActiveAlert> build() {
    final alerts = [
      for (var i = 0; i < 6; i++)
        ActiveAlert(
          nodeId: '1',
          rule: AlertRule.error,
          item: 'E$i',
          severity: AlertSeverity.critical,
          value: 'Error $i',
          since: _since,
          acknowledged: i > 0,
          restoredAt: null,
        ),
    ];
    return {for (final a in alerts) a.key: a};
  }
}

/// [OneProjectorAlerts] in that projector's own panel, top left of a 1280 x
/// 800 window.
Future<void> pumpOneProjectorPanel(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        alertsProvider.overrideWith(OneProjectorAlerts.new),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: ProjectorAlertPanel(
              node: ProjectorNode(
                id: '1',
                name: 'PT-RZ1',
                ipAddress: '10.0.0.1',
                x: 0,
                y: 0,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The Active alerts panel with [ManyAlerts] in a [size] window, anchored
/// under a toolbar button, with fourteen projectors in the project.
Future<ProviderContainer> pumpManyAlerts(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        alertsProvider.overrideWith(ManyAlerts.new),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: AnchoredPanelLayout(
                    anchor: const Rect.fromLTWH(300, 56, 120, 28),
                    width: ActiveAlertsPanel.width,
                    flip: false,
                  ),
                  child: const ActiveAlertsPanel(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(ActiveAlertsPanel)),
  );
  container.read(workspaceProvider.notifier).setNodes([
    for (var i = 1; i <= 14; i++)
      ProjectorNode(
        id: '$i',
        name: 'PT-RZ$i',
        ipAddress: '10.0.0.$i',
        x: 0,
        y: 0,
      ),
  ]);
  await tester.pumpAndSettle();
  return container;
}
