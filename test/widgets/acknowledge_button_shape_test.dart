import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_badge.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/anchored_panel_layout.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/ink_ring.dart';
import '../helpers/test_config_dir.dart';

class _FakeAlerts extends AlertsNotifier {
  _FakeAlerts(this.initial);

  final List<ActiveAlert> initial;

  @override
  Map<AlertKey, ActiveAlert> build() => {for (final a in initial) a.key: a};
}

ActiveAlert _alert(String node, AlertRule rule, String value) => ActiveAlert(
  nodeId: node,
  rule: rule,
  item: '',
  severity: AlertSeverity.critical,
  value: value,
  since: DateTime.now().subtract(const Duration(minutes: 5)),
);

/// The face painted under the button: the `Ink` decoration's radius.
double _faceRadius(WidgetTester tester, Finder button) {
  final decoration =
      tester
              .widget<Ink>(
                find.descendant(of: button, matching: find.byType(Ink)),
              )
              .decoration
          as BoxDecoration;
  return (decoration.borderRadius! as BorderRadius).topLeft.x;
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  test('the radius is half of the 30 px face', () {
    expect(AcknowledgeButton.size, 30);
    expect(AcknowledgeButton.radius, 15);
  });

  /// Face, ink shape and ring all round at 15, rect unchanged.
  Future<void> expectRound(WidgetTester tester, Finder button) async {
    expect(tester.getSize(button), const Size.square(30));
    expect(_faceRadius(tester, button), 15);
    final ink = find.descendant(of: button, matching: find.byType(InkWell));
    expect(tester.widget<InkWell>(ink).borderRadius, BorderRadius.circular(15));
    final rect = tester.getRect(button);
    await expectRingedInk(tester, button, radius: 15);
    expect(tester.getRect(button), rect);
  }

  testWidgets('the Active alerts panel: row check and group double-check', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alertsProvider.overrideWith(
            () => _FakeAlerts([
              _alert('1', AlertRule.offline, 'No answer'),
              _alert('2', AlertRule.offline, 'No answer'),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: CustomSingleChildLayout(
                    delegate: AnchoredPanelLayout(
                      anchor: const Rect.fromLTWH(300, 96, 120, 28),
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
    final c = ProviderScope.containerOf(
      tester.element(find.byType(ActiveAlertsPanel)),
    );
    c.read(workspaceProvider.notifier)
      ..setGroups(const [
        ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
      ])
      ..setNodes([
        for (var i = 1; i <= 2; i++)
          ProjectorNode(
            id: '$i',
            name: 'PT-RZ$i',
            ipAddress: '10.0.0.$i',
            x: 0,
            y: 0,
            groupId: i == 1 ? 'g1' : null,
          ),
      ]);
    await tester.pumpAndSettle();

    final row = find.descendant(
      of: find.byType(AlertRow).first,
      matching: find.byType(AcknowledgeButton),
    );
    await expectRound(tester, row);
    // The header's own button: the first one on screen is a group's.
    final all = find.byType(AcknowledgeButton);
    for (var i = 0; i < all.evaluate().length; i++) {
      expect(_faceRadius(tester, all.at(i)), 15);
    }
    await expectRound(tester, all.first);
  }, variant: windows);

  testWidgets('the projector alert panel', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          alertsProvider.overrideWith(
            () => _FakeAlerts([_alert('1', AlertRule.offline, 'No answer')]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: EdgeInsets.all(40),
                child: AlertBadge(
                  node: ProjectorNode(
                    id: '1',
                    name: 'PRJ-03 Right',
                    ipAddress: '10.0.0.13',
                    x: 0,
                    y: 0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(AlertBadge)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ProjectorAlertPanel), findsOneWidget);

    await expectRound(tester, find.byType(AcknowledgeButton));
  }, variant: windows);
}
