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
