import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/remote_preview_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/active_alerts_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_filter_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/remote_preview_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alignment_banner.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row_actions.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/group_inline_editor.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/group_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/new_group_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/manage_groups_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_no_matches.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/projector_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preview_viewport.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/toolbar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/ink_ring.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// Never opens the projector's WebSocket.
class _IdlePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewConnecting();
}

class _UnavailablePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewUnavailable();
}

class _FakeAlerts extends AlertsNotifier {
  @override
  Map<AlertKey, ActiveAlert> build() {
    final since = DateTime.now().subtract(const Duration(minutes: 5));
    final alerts = [
      ActiveAlert(
        nodeId: '1',
        rule: AlertRule.offline,
        item: '',
        severity: AlertSeverity.critical,
        value: 'No answer',
        since: since,
        acknowledged: false,
        restoredAt: null,
      ),
    ];
    return {for (final a in alerts) a.key: a};
  }
}

/// Alignment switched on directly, without the entry handshake.
class _FakeAlignment extends AlignmentNotifier {
  void setActive(Set<String> scope) =>
      state = state.copyWith(active: true, scope: scope, focusedId: '1');
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  // Real fonts, or the alert panel's filters overflow.
  setUpAll(loadAppFonts);

  /// Buttons of the workspace screens that are not in a [RingFocus] and are
  /// meant not to be: none today. A control that is not a button of this
  /// app's own (a menu item, the dropdown field's arrow) is skipped by the
  /// helper itself.
  const allowed = <String>[];

  /// `InkWell`s that take focus and are meant not to wear a ring: none today.
  const allowedInk = <String>[];

  Future<ProviderContainer> pump(WidgetTester tester) async {
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        remotePreviewProvider.overrideWith2((_) => _IdlePreview()),
        alertsProvider.overrideWith(_FakeAlerts.new),
        alignmentProvider.overrideWith(_FakeAlignment.new),
      ],
    );
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier)
      ..setGroups(const [
        ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
      ])
      ..setNodes([node('1', groupId: 'g1'), node('2', x: 300)]);
    c.read(customCommandsProvider.notifier).add('Dynamic', 'OSH:1');
    c.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    return c;
  }

  /// [present] is a screen part the sweep must really have found buttons in,
  /// so a screen that failed to open cannot pass for an all-ringed one.
  /// Ends with a Tab walk: at most one ring on screen at every stop.
  Future<void> expectAllRinged(
    WidgetTester tester,
    String where,
    Finder present,
  ) async {
    expect(
      buttonsIn(present),
      findsWidgets,
      reason: '$where: nothing to check',
    );
    final bare = [
      for (final line in buttonsWithoutRing(tester))
        if (!allowed.any(line.contains)) line,
    ];
    expect(bare, isEmpty, reason: '$where: buttons without a ring');
    // An `InkWell` that takes keyboard focus is a control too: it wears the
    // same ring, not the InkWell's own fill.
    final bareInk = [
      for (final line in inkWellsWithoutRing(tester))
        if (!allowedInk.any(line.contains)) line,
    ];
    expect(bareInk, isEmpty, reason: '$where: InkWells without a ring');
    await expectAtMostOneRingPerStop(tester, where);
  }

  group('every button of a workspace screen is in a ring', () {
    testWidgets('the Controls view and its bar, all three tabs', (
      tester,
    ) async {
      await pump(tester);
      final bar = find.byType(ControlBar);
      final toolbar = find.byType(MainToolbar);
      await expectAllRinged(tester, 'Controls, General', bar);
      await expectAllRinged(tester, 'Controls, toolbar', toolbar);
      await expectAllRinged(
        tester,
        'Controls, canvas',
        find.byType(ProjectorWorkspace),
      );
      for (final tab in ['System', 'Custom', 'General']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        await expectAllRinged(tester, 'Controls, $tab', bar);
      }
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_vert), findsWidgets);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Alignment mode', (tester) async {
      final c = await pump(tester);
      (c.read(alignmentProvider.notifier) as _FakeAlignment).setActive({
        '1',
        '2',
      });
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Alignment', find.byType(AlignmentBanner));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Monitoring, its panel and an empty result', (tester) async {
      final c = await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Monitoring', find.byType(MonitoringBar));
      c.read(monitoringPanelProvider.notifier).open('1');
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Monitoring panel',
        find.byType(ProjectorPanel),
      );
      c.read(monitoringPanelProvider.notifier).close();
      c.read(monitoringFilterProvider.notifier).setQuery('zzz-no-such');
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Monitoring, no match',
        find.byType(MonitoringNoMatches),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the event log, its header and a row\'s actions', (
      tester,
    ) async {
      final c = await pump(tester);
      c
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              type: LogEventType.alert,
              severity: LogSeverity.error,
              message: 'Error F305',
              projectorIp: '10.0.0.1',
              timestamp: DateTime.now(),
            ),
          );
      c.read(eventLogRequestProvider.notifier).show();
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Event log', find.byType(EventLogPanel));
      // The row's actions exist only while the pointer is over the row.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: tester.getCenter(find.text('Error F305')),
      );
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Event log, row actions',
        find.byType(EventLogRowActions),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the quick status popover', (tester) async {
      final fake = FakeProtocolService();
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: ProjectorWorkspace()),
          ),
        ),
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(ProjectorWorkspace)),
      );
      c.read(workspaceProvider.notifier).setNodes([node('1', x: 40, y: 40)]);
      c.read(selectionProvider.notifier).set({'1'});
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Quick status popover',
        find.byKey(const ValueKey('quick-status')),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the preview viewport\'s Retry, single and in a grid', (
      tester,
    ) async {
      for (final inGrid in [false, true]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              protocolServiceProvider.overrideWithValue(FakeProtocolService()),
              remotePreviewProvider.overrideWith2((_) => _UnavailablePreview()),
            ],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: inGrid ? 240 : 640,
                    child: PreviewViewport(
                      node: node('1'),
                      showCaption: inGrid,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectAllRinged(
          tester,
          'Preview viewport, ${inGrid ? 'grid' : 'single'}',
          find.byType(PreviewViewport),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the canvas card\'s Reset', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 600,
                height: 400,
                child: CanvasCard(
                  title: 'Canvas',
                  resetLabel: 'Reset',
                  onReset: () {},
                  body: const SizedBox.expand(),
                  legend: const SizedBox(height: 16),
                ),
              ),
            ),
          ),
        ),
      );
      await expectAllRinged(tester, 'Canvas card', find.byType(CanvasCard));
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the Active alerts panel', (tester) async {
      final c = await pump(tester);
      c.read(activeAlertsRequestProvider.notifier).open();
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Active alerts',
        find.byType(ActiveAlertsPanel),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Manage Groups with the new group form and an editor', (
      tester,
    ) async {
      await pump(tester);
      final context = tester.element(find.byType(Scaffold).first);
      showDialog<void>(
        context: context,
        builder: (_) => const ManageGroupsDialog(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Main stage'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'New group'));
      await tester.pumpAndSettle();
      // Only the rows and cards the workspace owns: the dialog's own title
      // bar and footer buttons belong to the dialogs.
      for (final (name, owned) in [
        ('a group row', find.byType(GroupRow)),
        ('the inline editor', find.byType(GroupInlineEditor)),
        ('the new group card', find.byType(NewGroupCard)),
      ]) {
        expect(buttonsIn(owned), findsWidgets, reason: name);
        expect(
          buttonsWithoutRing(tester, within: owned),
          isEmpty,
          reason: name,
        );
        expect(
          inkWellsWithoutRing(tester, within: owned),
          isEmpty,
          reason: '$name: InkWells without a ring',
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
