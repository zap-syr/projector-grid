import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/anchored_panel_layout.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/fixed_clock.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

class _FakeAlerts extends AlertsNotifier {
  _FakeAlerts(this.initial);

  final List<ActiveAlert> initial;

  @override
  Map<AlertKey, ActiveAlert> build() => {for (final a in initial) a.key: a};
}

final _since = minutesBeforeNoon(5);

ActiveAlert _alert(
  String node,
  AlertRule rule,
  AlertSeverity severity,
  String value,
) => ActiveAlert(
  nodeId: node,
  rule: rule,
  item: '',
  severity: severity,
  value: value,
  since: _since,
  acknowledged: false,
  restoredAt: null,
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);

  Future<void> pumpPanel(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alertsProvider.overrideWith(
            () => _FakeAlerts([
              _alert(
                '1',
                AlertRule.offline,
                AlertSeverity.critical,
                'No answer',
              ),
              _alert('2', AlertRule.exhaustTemp, AlertSeverity.warning, '58 C'),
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
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= 2; i++)
        ProjectorNode(
          id: '$i',
          name: 'PT-RZ$i',
          ipAddress: '10.0.0.$i',
          x: 0,
          y: 0,
        ),
    ]);
    await tester.pumpAndSettle();
  }

  group('the active alerts panel', () {
    testWidgets('the header icon buttons are 32 px circles', (tester) async {
      await pumpPanel(tester);
      final buttons = find.descendant(
        of: find.byType(AlertPanelIconButton),
        matching: find.byType(IconButton),
      );
      expect(buttons, findsWidgets);
      for (var i = 0; i < buttons.evaluate().length; i++) {
        await expectRingedButton(
          tester,
          buttons.at(i),
          radius: 16,
          face: const Size(32, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Event log and Acknowledge all wear the pill ring', (
      tester,
    ) async {
      await pumpPanel(tester);
      for (final key in ['alerts-event-log', 'alerts-acknowledge-all']) {
        final button = find.byKey(ValueKey(key));
        await expectRingedButton(
          tester,
          button,
          radius: RingFocus.buttonRadius,
          face: Size(tester.getSize(button).width, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Show all of an emptied filter wears the pill ring', (
      tester,
    ) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('alerts-filter-warning')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.textContaining('58'),
            matching: find.byType(AlertRow),
          ),
          matching: find.byType(AcknowledgeButton),
        ),
      );
      await tester.pumpAndSettle();
      final showAll = find.widgetWithText(TextButton, 'Show all');
      expect(showAll, findsOneWidget);
      await expectRingedButton(
        tester,
        showAll,
        radius: RingFocus.buttonRadius,
        face: Size(tester.getSize(showAll).width, 32),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the footer keeps its height and the buttons their rects', (
      tester,
    ) async {
      await pumpPanel(tester);
      final footer = tester.getRect(find.byType(AlertPanelFooter));
      final log = tester.getRect(
        find.byKey(const ValueKey('alerts-event-log')),
      );
      final ack = tester.getRect(
        find.byKey(const ValueKey('alerts-acknowledge-all')),
      );
      await tabOnto(tester, find.byKey(const ValueKey('alerts-event-log')));
      await tabOnto(
        tester,
        find.byKey(const ValueKey('alerts-acknowledge-all')),
      );
      expect(tester.getRect(find.byType(AlertPanelFooter)), footer);
      expect(
        tester.getRect(find.byKey(const ValueKey('alerts-event-log'))),
        log,
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('alerts-acknowledge-all'))),
        ack,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('Enter and Space press the focused footer button once each', (
    tester,
  ) async {
    var events = 0;
    var acks = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: AlertPanelFooter(
            onEventLog: () => events++,
            onAcknowledgeAll: () => acks++,
          ),
        ),
      ),
    );
    await tabOnto(tester, find.byKey(const ValueKey('alerts-event-log')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((events, acks), (1, 0));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect((events, acks), (2, 0));

    await tabOnto(tester, find.byKey(const ValueKey('alerts-acknowledge-all')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((events, acks), (2, 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
