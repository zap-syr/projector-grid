import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_alert_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/list_row_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart' show pinTraditionalHighlight;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  const keys = [LogicalKeyboardKey.enter, LogicalKeyboardKey.space];
  const frame = Duration(milliseconds: 16);

  /// Presses [key], lets [meanwhile] happen before the next frame, and holds
  /// it through some repeats.
  Future<void> hold(
    WidgetTester tester,
    LogicalKeyboardKey key,
    VoidCallback meanwhile,
  ) async {
    await tester.sendKeyDownEvent(key);
    meanwhile();
    for (var i = 0; i < 4; i++) {
      await tester.pump(frame);
      await tester.sendKeyRepeatEvent(key);
    }
    await tester.sendKeyUpEvent(key);
    await tester.pump(frame);
  }

  final offline = [
    for (var i = 1; i <= 3; i++) stagedAlert(i, AlertRule.offline),
  ];
  final all = find.byKey(const ValueKey('alerts-acknowledge-all'));
  const onePanel = ProjectorAlertPanel(
    node: ProjectorNode(
      id: '1',
      name: 'PT-RZ1',
      ipAddress: '10.0.0.11',
      x: 0,
      y: 0,
    ),
  );
  final hot = stagedAlert(1, AlertRule.exhaustTemp);

  group('a held key takes nothing that comes after the press:', () {
    for (final (name, panel, grouping, sections, button, late) in [
      (
        'Acknowledge alert group',
        const ActiveAlertsPanel(),
        AlertGrouping.alert,
        false,
        acknowledgeNamed('Acknowledge alert group'),
        stagedAlert(4, AlertRule.offline),
      ),
      (
        'Acknowledge projector',
        const ActiveAlertsPanel(),
        AlertGrouping.projector,
        false,
        acknowledgeNamed('Acknowledge projector').first,
        hot,
      ),
      (
        'Acknowledge a project group',
        const ActiveAlertsPanel(),
        AlertGrouping.projector,
        true,
        acknowledgeNamed('Acknowledge Stage'),
        hot,
      ),
      (
        'Acknowledge all',
        const ActiveAlertsPanel(),
        AlertGrouping.projector,
        false,
        all,
        hot,
      ),
      (
        'Acknowledge all of one projector',
        onePanel,
        AlertGrouping.projector,
        false,
        all,
        hot,
      ),
      // The same alert again: it cleared and came back.
      (
        'Acknowledge',
        const ActiveAlertsPanel(),
        AlertGrouping.projector,
        false,
        acknowledgeOf(offline.first),
        offline.first,
      ),
      (
        'Acknowledge in one projector\'s panel',
        onePanel,
        AlertGrouping.projector,
        false,
        acknowledgeOf(offline.first),
        offline.first,
      ),
    ]) {
      testWidgets(name, (tester) async {
        for (final key in keys) {
          final c = await pumpAlertPanel(
            tester,
            offline,
            panel: panel,
            grouping: grouping,
            sections: sections,
          );
          await tabUntil(tester, button);
          await hold(tester, key, () => stagedAlerts(c).raise(late));
          final reason = key.keyLabel;
          expect(c.read(alertsProvider)[late.key]!.acknowledged, isFalse);
          expect(hasFocusInside(tester, button), isTrue, reason: reason);

          // A press of its own works at once.
          await tester.sendKeyDownEvent(key);
          expect(
            acknowledgedAlerts(c),
            contains(late.key),
            reason: '$reason, pressed again',
          );
          await tester.sendKeyUpEvent(key);
          await tester.pumpAndSettle();
        }
      }, variant: windows);
    }
  });

  group('a held key signs out once:', () {
    for (final everyone in [false, true]) {
      testWidgets(everyone ? 'Sign out all' : 'Sign out', (tester) async {
        for (final key in keys) {
          final clients = [
            stagedClient('a', '10.0.0.31'),
            stagedClient('b', '10.0.0.32'),
          ];
          final c = await pumpWebSessions(tester, clients);
          final button = everyone
              ? find.widgetWithText(OutlinedButton, 'Sign out all')
              : signOuts().first;
          await tabUntil(tester, button);
          final once = [everyone ? 'all' : 'a'];
          // The list can be a moment behind.
          await hold(
            tester,
            key,
            () => c.read(webClientsProvider.notifier).set(clients),
          );
          expect(signedOut(c), once, reason: key.keyLabel);
          await tester.sendKeyDownEvent(key);
          expect(signedOut(c), [...once, ...once], reason: key.keyLabel);
          await tester.sendKeyUpEvent(key);
          await tester.pumpAndSettle();
        }
      }, variant: windows);
    }
  });
}
