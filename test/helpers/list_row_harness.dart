import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/web_clients.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';

import 'fake_protocol_service.dart';
import 'fixed_clock.dart';
import 'focus_ring_probe.dart';

/// Alerts that come and go only when the test says so.
class StagedAlerts extends AlertsNotifier {
  StagedAlerts(this.initial);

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

ActiveAlert stagedAlert(
  int node,
  AlertRule rule, {
  String item = '',
  bool acknowledged = false,
  DateTime? since,
  DateTime? restoredAt,
}) => ActiveAlert(
  nodeId: '$node',
  rule: rule,
  item: item,
  severity: AlertSeverity.critical,
  value: item.isEmpty ? 'No answer' : 'Error $item',
  since: since ?? minutesBeforeNoon(5),
  acknowledged: acknowledged,
  restoredAt: restoredAt,
);

StagedAlerts stagedAlerts(ProviderContainer c) =>
    c.read(alertsProvider.notifier) as StagedAlerts;

Set<AlertKey> acknowledgedAlerts(ProviderContainer c) => {
  for (final a in c.read(alertsProvider).values)
    if (a.acknowledged) a.key,
};

/// [count] projectors, the first three in the group Stage.
void stageProjectors(ProviderContainer c, int count) {
  c.read(workspaceProvider.notifier)
    ..setGroups(const [
      ProjectorGroup(id: 'stage', name: 'Stage', color: 0xFFE53935),
    ])
    ..setNodes([
      for (var i = 1; i <= count; i++)
        ProjectorNode(
          id: '$i',
          name: 'PT-RZ$i',
          ipAddress: '10.0.0.${i + 10}',
          x: 0,
          y: 0,
          groupId: i <= 3 ? 'stage' : null,
        ),
    ]);
}

/// [panel] over [alerts], with [projectors] in the project, under [beside].
/// Each call starts anew.
Future<ProviderContainer> pumpAlertPanel(
  WidgetTester tester,
  List<ActiveAlert> alerts, {
  AlertGrouping grouping = AlertGrouping.projector,
  bool sections = false,
  int projectors = 4,
  Size size = const Size(900, 900),
  Widget panel = const ActiveAlertsPanel(),
  Widget? beside,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        alertsProvider.overrideWith(() => StagedAlerts(alerts)),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?beside,
              Flexible(child: panel),
            ],
          ),
        ),
      ),
    ),
  );
  final c = ProviderScope.containerOf(tester.element(find.byWidget(panel)));
  c
      .read(appSettingsProvider.notifier)
      .setAlertSettings(
        c
            .read(appSettingsProvider)
            .alerts
            .copyWith(grouping: grouping, byProjectGroups: sections),
      );
  stageProjectors(c, projectors);
  await tester.pumpAndSettle();
  return c;
}

Finder alertRow(ActiveAlert alert) => find.byWidgetPredicate(
  (w) => w is AlertRow && w.alert.key == alert.key,
  description: 'the row of ${alert.key}',
);

Finder acknowledgeOf(ActiveAlert alert) => find.descendant(
  of: alertRow(alert),
  matching: find.byType(AcknowledgeButton),
);

/// A header's Acknowledge, by what it takes.
Finder acknowledgeNamed(String label) => find.byWidgetPredicate(
  (w) => w is AcknowledgeButton && w.label == label,
  description: '"$label"',
);

/// Web Access on, without a server: notes who is signed out.
class StagedWeb extends WebServerNotifier {
  final signedOut = <String>[];

  @override
  bool build() => true;

  @override
  void signOut(String token) {
    signedOut.add(token);
    ref.read(webClientsProvider.notifier).set([
      for (final c in ref.read(webClientsProvider))
        if (c.id != token) c,
    ]);
  }

  @override
  void signOutAll() => signedOut.add('all');
}

List<String> signedOut(ProviderContainer c) =>
    (c.read(webServerProvider.notifier) as StagedWeb).signedOut;

WebClient stagedClient(String id, String ip) => WebClient(
  id: id,
  ip: ip,
  role: WebRole.viewer,
  pages: 1,
  lastSeen: DateTime(2026),
);

/// Preferences on Web Access with [clients] signed in, opened from a button.
/// Each call starts anew.
Future<ProviderContainer> pumpWebSessions(
  WidgetTester tester,
  List<WebClient> clients,
) async {
  tester.view.physicalSize = const Size(900, 700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        webServerProvider.overrideWith(StagedWeb.new),
      ],
      child: MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const PreferencesDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  final c = ProviderScope.containerOf(tester.element(find.text('open')));
  c.read(webClientsProvider.notifier).set(clients);
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Web Access').first);
  await tester.pumpAndSettle();
  return c;
}

/// The Sign out buttons in list order (two clients may share an address).
Finder signOuts() => find.ancestor(
  of: find.byIcon(Icons.logout),
  matching: find.byType(IconButton),
);

/// One Tab, or Shift+Tab with [back]; without [settle] no frame follows it.
Future<void> tabStep(
  WidgetTester tester, {
  bool back = false,
  bool settle = true,
}) async {
  if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (settle) await tester.pumpAndSettle();
}

/// Tab, or Shift+Tab with [back], until the focus is in [target], which a list
/// may build only on the way there.
Future<void> tabUntil(
  WidgetTester tester,
  Finder target, {
  bool back = false,
}) async {
  for (var i = 0; i < 90; i++) {
    if (target.evaluate().isNotEmpty && hasFocusInside(tester, target)) return;
    await tabStep(tester, back: back);
  }
  fail('${back ? 'Shift+Tab' : 'Tab'} never reached $target');
}

/// Presses [key] once, or holds it through some repeats and lets it go.
Future<void> pressKey(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool held = false,
}) async {
  await tester.sendKeyDownEvent(key);
  await tester.pumpAndSettle();
  for (var i = 0; held && i < 3; i++) {
    await tester.sendKeyRepeatEvent(key);
    await tester.pumpAndSettle();
  }
  await tester.sendKeyUpEvent(key);
  await tester.pumpAndSettle();
}

/// Whether the focus waits where a control was, on none of them.
bool focusWaits() =>
    FocusManager.instance.primaryFocus?.debugLabel == 'focus hold';
