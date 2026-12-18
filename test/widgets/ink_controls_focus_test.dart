import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/group_palette.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/about_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/active_alerts_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/anchored_panel_layout.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_command_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/group_color_palette.dart'
    show GroupColorPalette, contrastOn;
import 'package:projector_grid/features/workspace/presentation/widgets/manage_groups_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_group_header.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/ink_ring.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// A private widget class found by its name.
Finder _byTypeName(String name) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == name);

final _since = DateTime.now().subtract(const Duration(minutes: 5));

ActiveAlert _alert(
  String node,
  AlertRule rule,
  AlertSeverity severity,
  String value, {
  bool acknowledged = false,
}) => ActiveAlert(
  nodeId: node,
  rule: rule,
  item: '',
  severity: severity,
  value: value,
  since: _since,
  acknowledged: acknowledged,
  restoredAt: null,
);

class _FakeAlerts extends AlertsNotifier {
  @override
  Map<AlertKey, ActiveAlert> build() {
    final alerts = [
      _alert('1', AlertRule.offline, AlertSeverity.critical, 'No answer'),
      _alert('2', AlertRule.exhaustTemp, AlertSeverity.warning, '58 C'),
      _alert(
        '2',
        AlertRule.offline,
        AlertSeverity.critical,
        'No answer',
        acknowledged: true,
      ),
    ];
    return {for (final a in alerts) a.key: a};
  }
}

/// The open state of a fold header: its chevron's.
bool _open(WidgetTester tester, Finder header) => tester
    .widget<AlertChevron>(
      find.descendant(of: header, matching: find.byType(AlertChevron)),
    )
    .open;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry())
      ..pollResults['10.0.0.2'] = (ProbeResult.online, telemetry());
  });

  /// The control bar on the right of a tall window with one selected node.
  Future<ProviderContainer> pumpBar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    return container;
  }

  group('the control bar', () {
    testWidgets('Lens setup wears the ring and opens once per key', (
      tester,
    ) async {
      await pumpBar(tester);
      final toggle = find.byKey(const ValueKey('lens-setup-toggle'));
      await expectRingedInk(tester, toggle);
      // The row keeps its size and place with the setup closed or open.
      final rect = tester.getRect(toggle);
      await expectActivatedByKeys(
        tester,
        toggle,
        state: () => find.text('Calibration').evaluate().length,
        spaceToo: false,
      );
      expect(tester.getRect(toggle), rect);
    }, variant: windows);

    testWidgets('Lens setup shows no ring after a mouse click', (tester) async {
      await pumpBar(tester);
      await expectNoRingAfterClick(
        tester,
        find.byKey(const ValueKey('lens-setup-toggle')),
      );
    }, variant: windows);

    testWidgets('an empty favourite slot wears the ring outside its dashes', (
      tester,
    ) async {
      await pumpBar(tester);
      final slot = find.byKey(const ValueKey('favorite-slot-1'));
      await expectRingedInk(tester, slot);
      // The slot keeps its 36 px height.
      expect(tester.getSize(slot).height, 36);
    }, variant: windows);

    testWidgets('Enter on an empty favourite slot adds the pattern once', (
      tester,
    ) async {
      await pumpBar(tester);
      final slot = find.byKey(const ValueKey('favorite-slot-0'));
      await expectActivatedByKeys(
        tester,
        slot,
        state: () => find
            .descendant(of: slot, matching: find.byType(OutlinedButton))
            .evaluate()
            .length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('an empty favourite slot shows no ring after a click', (
      tester,
    ) async {
      await pumpBar(tester);
      await expectNoRingAfterClick(
        tester,
        find.byKey(const ValueKey('favorite-slot-2')),
      );
    }, variant: windows);

    testWidgets('Add command wears the ring outside its dashes', (
      tester,
    ) async {
      await pumpBar(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      final add = find.byKey(const ValueKey('add-custom-command'));
      await expectRingedInk(tester, add);
      expect(tester.getSize(add).height, 36);
    }, variant: windows);

    testWidgets('Enter on Add command opens the dialog once', (tester) async {
      await pumpBar(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await expectActivatedByKeys(
        tester,
        find.byKey(const ValueKey('add-custom-command')),
        state: () => find.byType(CustomCommandDialog).evaluate().length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('Add command shows no ring after a click', (tester) async {
      await pumpBar(tester);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await expectNoRingAfterClick(
        tester,
        find.byKey(const ValueKey('add-custom-command')),
      );
    }, variant: windows);
  });

  /// The main window with two nodes, one online and one offline.
  Future<ProviderContainer> pumpMain(WidgetTester tester) async {
    await pumpApp(tester, fake);
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      node('1', groupId: 'g1'),
      node('2', status: ConnectionStatus.offline),
    ]);
    await tester.pumpAndSettle();
    return c;
  }

  group('the toolbar', () {
    testWidgets('Groups, Scheduled tasks and Alignment wear the ring', (
      tester,
    ) async {
      await pumpMain(tester);
      for (final key in [
        'toolbar-groups',
        'toolbar-tasks',
        'toolbar-alignment',
      ]) {
        // The toolbar is outside the Tab scope of the body.
        await expectRingedInk(tester, find.byKey(ValueKey(key)), viaTab: false);
        expect(
          tester.getSize(find.byKey(ValueKey(key))).height,
          36,
          reason: key,
        );
      }
    }, variant: windows);

    testWidgets('Enter on Groups opens Manage Groups once', (tester) async {
      await pumpMain(tester);
      await expectActivatedByKeys(
        tester,
        find.byKey(const ValueKey('toolbar-groups')),
        viaTab: false,
        state: () => find.byType(ManageGroupsDialog).evaluate().length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a tool button shows no ring after a click', (tester) async {
      await pumpMain(tester);
      await expectNoRingAfterClick(
        tester,
        find.byKey(const ValueKey('toolbar-groups')),
      );
    }, variant: windows);

    testWidgets('the tool buttons keep their rects with the ring on', (
      tester,
    ) async {
      await pumpMain(tester);
      final keys = ['toolbar-groups', 'toolbar-tasks', 'toolbar-alignment'];
      final rects = [
        for (final k in keys) tester.getRect(find.byKey(ValueKey(k))),
      ];
      for (final k in keys) {
        focusInside(tester, find.byKey(ValueKey(k)));
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      }
      expect([
        for (final k in keys) tester.getRect(find.byKey(ValueKey(k))),
      ], rects);
      // The ring reaches 4 px out and the buttons are 6 px apart.
      for (var i = 0; i < 2; i++) {
        expect(rects[i].inflate(4).overlaps(rects[i + 1]), isFalse);
      }
    }, variant: windows);
  });

  group('the status bar', () {
    testWidgets('the Online and Offline items wear the ring', (tester) async {
      await pumpMain(tester);
      for (final key in ['status-online', 'status-offline']) {
        await expectRingedInk(tester, find.byKey(ValueKey(key)), viaTab: false);
      }
    }, variant: windows);

    testWidgets('Enter on Online shows Monitoring once', (tester) async {
      final c = await pumpMain(tester);
      await expectActivatedByKeys(
        tester,
        find.byKey(const ValueKey('status-online')),
        viaTab: false,
        state: () => c.read(appSettingsProvider).isMonitoringView,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('an item shows no ring after a click', (tester) async {
      await pumpMain(tester);
      await expectNoRingAfterClick(
        tester,
        find.byKey(const ValueKey('status-offline')),
      );
    }, variant: windows);

    testWidgets('the items keep their rects with the ring on', (tester) async {
      await pumpMain(tester);
      final keys = ['status-online', 'status-offline'];
      final rects = [
        for (final k in keys) tester.getRect(find.byKey(ValueKey(k))),
      ];
      for (final k in keys) {
        focusInside(tester, find.byKey(ValueKey(k)));
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      }
      expect([
        for (final k in keys) tester.getRect(find.byKey(ValueKey(k))),
      ], rects);
      // Rings reach 4 px out and the items are 4 px apart: they touch, no more.
      expect(rects[0].inflate(4).intersect(rects[1]).isEmpty, isTrue);
    }, variant: windows);
  });

  group('the Active alerts panel', () {
    Future<ProviderContainer> pumpPanel(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(fake),
            alertsProvider.overrideWith(_FakeAlerts.new),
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
      return c;
    }

    testWidgets('the alert group, section and Acknowledged headers ring', (
      tester,
    ) async {
      await pumpPanel(tester);
      for (final header in [
        _byTypeName('_GroupHeader').first,
        _byTypeName('_SectionHeader').first,
        find.byType(AcknowledgedHeader),
      ]) {
        expect(header, findsOneWidget);
        await expectRingedInk(
          tester,
          find.descendant(of: header, matching: find.byType(InkWell)).first,
        );
      }
    }, variant: windows);

    testWidgets('Enter and Space fold a header once each', (tester) async {
      await pumpPanel(tester);
      final header = _byTypeName('_GroupHeader').first;
      await expectActivatedByKeys(
        tester,
        find.descendant(of: header, matching: find.byType(InkWell)).first,
        state: () => _open(tester, header),
      );
    }, variant: windows);

    testWidgets('Acknowledge wears a round ring around its 30 px face', (
      tester,
    ) async {
      await pumpPanel(tester);
      final ack = find.descendant(
        of: find.byType(AlertRow).first,
        matching: find.byType(AcknowledgeButton),
      );
      await expectRingedInk(tester, ack, radius: AcknowledgeButton.radius);
      expect(tester.getSize(ack), const Size.square(AcknowledgeButton.size));
      // A group's Acknowledge is the same button.
      await expectRingedInk(
        tester,
        find.byType(AcknowledgeButton).first,
        radius: AcknowledgeButton.radius,
      );
    }, variant: windows);

    testWidgets('Enter on Acknowledge acknowledges one alert', (tester) async {
      final c = await pumpPanel(tester);
      await expectActivatedByKeys(
        tester,
        find.descendant(
          of: find.byType(AlertRow).first,
          matching: find.byType(AcknowledgeButton),
        ),
        state: () =>
            c.read(alertsProvider).values.where((a) => a.acknowledged).length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a header and its Acknowledge keep their rects', (
      tester,
    ) async {
      await pumpPanel(tester);
      final header = _byTypeName('_GroupHeader').first;
      final ink = find
          .descendant(of: header, matching: find.byType(InkWell))
          .first;
      final ack = find
          .descendant(of: header, matching: find.byType(AcknowledgeButton))
          .first;
      final rects = [tester.getRect(ink), tester.getRect(ack)];
      await tabOnto(tester, ink);
      await tabOnto(tester, ack);
      expect([tester.getRect(ink), tester.getRect(ack)], rects);
    }, variant: windows);

    testWidgets(
      'a header at the top and a row at the bottom keep their rings',
      (tester) async {
        // The scroll area leaves 4 px around every row for the ring.
        await pumpPanel(tester);
        final ink = find
            .descendant(
              of: _byTypeName('_GroupHeader').first,
              matching: find.byType(InkWell),
            )
            .first;
        await tabOnto(tester, ink);
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        final ring = tester.getRect(ink).inflate(4);
        final list = tester.getRect(find.byType(AlertPanelList));
        expect(list.contains(ring.topLeft), isTrue);
        expect(list.contains(ring.bottomRight), isTrue);
      },
      variant: windows,
    );
  });

  group('Monitoring', () {
    Future<ProviderContainer> showMonitoring(WidgetTester tester) async {
      final c = await pumpMain(tester);
      c.read(workspaceProvider.notifier).setGroups(const [
        ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
      ]);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('a group header wears the ring inside its band', (
      tester,
    ) async {
      await showMonitoring(tester);
      final header = find.byType(MonitoringGroupHeader).first;
      await expectRingedInk(
        tester,
        header,
        outside: false,
        radius: MonitoringGroupHeader.radius,
      );
    }, variant: windows);

    for (final (name, enter) in [('Enter', true), ('Space', false)]) {
      testWidgets('$name folds a group once', (tester) async {
        final c = await showMonitoring(tester);
        await expectActivatedByKeys(
          tester,
          find.byType(MonitoringGroupHeader).first,
          state: () => c.read(monitoringViewProvider).collapsed.length,
          enter: enter,
          spaceToo: !enter,
        );
      }, variant: windows);
    }

    testWidgets('a group header shows no ring after a click', (tester) async {
      await showMonitoring(tester);
      await expectNoRingAfterClick(
        tester,
        find.byType(MonitoringGroupHeader).first,
      );
    }, variant: windows);
  });

  group('Manage Groups colour swatches', () {
    const left = ProjectorGroup(
      id: 'g1',
      name: 'Left wall',
      color: 0xFFF97316,
      oscAddress: '/group/left-wall',
    );

    Future<void> openEditor(
      WidgetTester tester, {
      ThemeData? theme,
      int color = 0xFFF97316,
    }) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: theme ?? AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const ManageGroupsDialog(),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      container.listen(workspaceProvider, (_, _) {});
      container.read(workspaceProvider.notifier)
        ..setGroups([
          ProjectorGroup(
            id: left.id,
            name: left.name,
            color: color,
            oscAddress: left.oscAddress,
          ),
        ])
        ..setNodes([node('1', groupId: 'g1')]);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Left wall'));
      await tester.pumpAndSettle();
    }

    Finder swatch(int color) => find.byKey(ValueKey('group-color-$color'));

    testWidgets('a swatch wears a 7 px ring 2 px out', (tester) async {
      await openEditor(tester);
      final other = groupPalette.firstWhere((c) => c != left.color);
      await expectRingedInk(
        tester,
        swatch(other),
        radius: GroupColorPalette.swatchRadius,
        reach: 4,
      );
    }, variant: windows);

    AnimatedContainer faceOf(WidgetTester tester, Finder swatch) =>
        tester.widget<AnimatedContainer>(
          find
              .ancestor(of: swatch, matching: find.byType(AnimatedContainer))
              .first,
        );

    testWidgets('the selected swatch wears the same ring and keeps its border '
        'inside the face', (tester) async {
      await openEditor(tester);
      final selected = swatch(left.color);
      expect(selected, findsOneWidget);
      // One ring, 2 px out like every other swatch.
      await expectRingedInk(
        tester,
        selected,
        radius: GroupColorPalette.swatchRadius,
        reach: 4,
      );
      // The selection is a border drawn inside the face: no halo outside it.
      final face = faceOf(tester, selected);
      expect((face.decoration! as BoxDecoration).boxShadow, isNull);
      final border = face.foregroundDecoration! as BoxDecoration;
      expect(border.border!.top.width, GroupColorPalette.selectedBorderWidth);
      expect(
        border.border!.top.color,
        Theme.of(tester.element(selected)).colorScheme.onSurface,
      );
      expect(border.borderRadius, BorderRadius.circular(7));
      // The check mark stays.
      expect(
        find.descendant(of: selected, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      // The ring is the only thing outside the face: the face is the swatch.
      expect(tester.getSize(find.byWidget(face)), tester.getSize(selected));
    }, variant: windows);

    testWidgets('a focused neighbour of the selected swatch has a whole ring', (
      tester,
    ) async {
      await openEditor(tester);
      final index = groupPalette.indexOf(left.color);
      for (final other in [
        groupPalette[index - 1],
        groupPalette[index + 1],
        groupPalette[index - 16],
        groupPalette[index + 16],
      ]) {
        await expectRingedInk(
          tester,
          swatch(other),
          radius: GroupColorPalette.swatchRadius,
          reach: 4,
        );
        // The ring reaches 4 px out and the swatches are 5 px apart: it
        // paints over no swatch, the selected one included.
        final ring = tester.getRect(swatch(other)).inflate(4);
        for (final c in groupPalette) {
          if (c == other) continue;
          expect(
            ring.overlaps(tester.getRect(swatch(c))),
            isFalse,
            reason: 'ring of $other over $c',
          );
        }
      }
    }, variant: windows);

    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      testWidgets(
        'the selection shows without focus, ${theme.brightness.name}: '
        'a border inside the face and the check mark',
        (tester) async {
          // The lightest and darkest swatches of the palette, and one between.
          for (final color in [0xFFA3E635, 0xFFF97316, 0xFF4338CA]) {
            await tester.pumpWidget(const SizedBox());
            await openEditor(tester, theme: theme, color: color);
            final selected = swatch(color);
            expect(shownFocusRingOrNull(tester, selected), isNull);
            final border =
                faceOf(tester, selected).foregroundDecoration! as BoxDecoration;
            expect(border.border!.top.color, theme.colorScheme.onSurface);
            expect(border.border!.top.width, 2);
            final check = tester.widget<Icon>(
              find.descendant(of: selected, matching: find.byIcon(Icons.check)),
            );
            expect(check.color, contrastOn(Color(color)));
          }
        },
        variant: windows,
      );
    }

    test('the check mark tells from every swatch colour', () {
      double contrast(Color a, Color b) {
        final l1 = a.computeLuminance() + 0.05;
        final l2 = b.computeLuminance() + 0.05;
        return l1 > l2 ? l1 / l2 : l2 / l1;
      }

      for (final c in groupPalette) {
        expect(
          contrast(contrastOn(Color(c)), Color(c)),
          greaterThan(2.5),
          reason: c.toRadixString(16),
        );
      }
    });

    testWidgets('a swatch shows no ring after a click', (tester) async {
      await openEditor(tester);
      await expectNoRingAfterClick(tester, swatch(left.color));
    }, variant: windows);

    /// Focus sits on [swatch] and exactly one ring shows, on it.
    void expectFocusAndOneRingOn(WidgetTester tester, Finder swatch) {
      expect(hasFocusInside(tester, swatch), isTrue, reason: 'focus stays');
      expect(shownFocusRingOrNull(tester, swatch), isNotNull);
      expect(shownRingCount(tester), 1, reason: 'one ring on screen');
    }

    for (final (name, key) in [
      ('Enter', LogicalKeyboardKey.enter),
      ('Space', LogicalKeyboardKey.space),
    ]) {
      testWidgets('$name on a focused swatch selects it and keeps focus on it '
          'with one ring', (tester) async {
        await openEditor(tester);
        final target = swatch(groupPalette[5]);
        expect(await tabOnto(tester, target), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        // Selected now: the check mark shows.
        expect(
          find.descendant(of: target, matching: find.byIcon(Icons.check)),
          findsOneWidget,
        );
        expectFocusAndOneRingOn(tester, target);
        // A second press acts on the same swatch, not a neighbour.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expectFocusAndOneRingOn(tester, target);
      }, variant: windows);
    }

    testWidgets('two swatches selected by key in a row keep focus on the '
        'last, with one ring', (tester) async {
      await openEditor(tester);
      for (final color in [groupPalette[5], groupPalette[6]]) {
        final target = swatch(color);
        expect(await tabOnto(tester, target), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expectFocusAndOneRingOn(tester, target);
      }
      expect(
        find.descendant(
          of: swatch(groupPalette[6]),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
    }, variant: windows);

    testWidgets('selecting a swatch by mouse leaves keyboard focus and its '
        'ring alone', (tester) async {
      await openEditor(tester);
      final focused = swatch(groupPalette[5]);
      expect(await tabOnto(tester, focused), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expectFocusAndOneRingOn(tester, focused);
      // The click hides every ring; the selection change must not move the
      // focus.
      final clicked = swatch(groupPalette[8]);
      await tester.tap(clicked, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(shownRingCount(tester), 0, reason: 'no ring after a click');
      expect(
        find.descendant(of: clicked, matching: find.byIcon(Icons.check)),
        findsOneWidget,
        reason: 'the click selected it',
      );
      // The focus is where it was, not moved on by the rebuild; the next key
      // shows the one ring on it.
      expect(hasFocusInside(tester, focused), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expectFocusAndOneRingOn(tester, focused);
    }, variant: windows);
  });

  group('the event log', () {
    testWidgets('the new events pill wears a stadium ring', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = makeContainer(fake);
      container.read(workspaceProvider.notifier).setNodes([node('1')]);
      LogEvent event(int i) => LogEvent(
        type: LogEventType.connectivity,
        severity: LogSeverity.info,
        message: 'event $i',
        projectorIp: '10.0.0.1',
        timestamp: DateTime.now(),
      );
      for (var i = 0; i < 40; i++) {
        container.read(eventLogProvider.notifier).log(event(i));
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Column(children: [Spacer(), EventLogPanel(maxHeight: 750)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('event-log-list')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      container.read(eventLogProvider.notifier).log(event(40));
      await tester.pumpAndSettle();
      final pill = find.byKey(const ValueKey('event-log-new-events'));
      expect(pill, findsOneWidget);
      await expectRingedInk(tester, pill);
      expect(tester.getSize(pill).height, 32);
      await tester.pumpAndSettle();
      await expectActivatedByKeys(
        tester,
        pill,
        state: () => find.text('1 new event').evaluate().isNotEmpty,
        spaceToo: false,
      );
    }, variant: windows);
  });

  group('the About dialog', () {
    final opened = <String>[];

    setUp(() {
      opened.clear();
      debugOpenInBrowserOverride = opened.add;
      PackageInfo.setMockInitialValues(
        appName: 'Projector Grid',
        packageName: 'projector_grid',
        version: '1.4.2',
        buildNumber: '11',
        buildSignature: '',
      );
    });
    tearDown(() => debugOpenInBrowserOverride = null);

    Future<Finder> pumpAbout(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceSetupAccountProvider.overrideWithValue(
              fakeDeviceSetupAccount,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AppAboutDialog(),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // The first link row that opens a page: the row before it, Check for
      // Updates, closes About and opens the update dialog instead.
      return find
          .descendant(
            of: _byTypeName('_LinkRow'),
            matching: find.byWidgetPredicate(
              (w) => w is InkWell && w.onTap != null,
            ),
          )
          .at(1);
    }

    testWidgets('a link wears the ring around its hint and icon', (
      tester,
    ) async {
      final link = await pumpAbout(tester);
      await expectRingedInk(tester, link);
    }, variant: windows);

    testWidgets('Enter and Space open a link once each', (tester) async {
      final link = await pumpAbout(tester);
      await expectActivatedByKeys(tester, link, state: () => opened.length);
    }, variant: windows);

    testWidgets('a link shows no ring after a click', (tester) async {
      final link = await pumpAbout(tester);
      await expectNoRingAfterClick(tester, link);
    }, variant: windows);
  });
}
