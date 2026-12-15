import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/event_log_view.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_filter.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_filter_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/bar_chip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_header.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_bar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

/// Tabs until the focus is inside [target]; false if it never gets there.
Future<bool> _tabTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 40; i++) {
    await _tab(tester);
    if (hasFocusInside(tester, target)) return true;
  }
  return false;
}

/// The chip's own ring, and no other focus look: its InkWell paints no
/// focus fill.
void _expectOneFocusLook(WidgetTester tester, Finder chip) {
  final ink = tester.widget<InkWell>(
    find.descendant(of: chip, matching: find.byType(InkWell)),
  );
  expect(ink.focusColor, Colors.transparent);
  expect(find.descendant(of: chip, matching: find.byType(FocusRing)), findsOne);
}

ProjectorNode _projector(String id, PowerStatus power) => ProjectorNode(
  id: id,
  name: 'RZ34K',
  ipAddress: '10.0.0.$id',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  polled: true,
  powerStatus: power,
  signal: '1920x1080/60p',
  input: 'HDMI 1',
);

void main() {
  useTempConfigDir();

  // A desktop's focus highlight: a mouse click leaves the mode on traditional
  // there, so only the ring's own pointer rule hides it after a click.
  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });
  setUpAll(loadAppFonts);

  group('Monitoring quick filters', () {
    final online = find.byKey(const ValueKey('monitoring-filter-online'));

    Future<void> pumpBar(WidgetTester tester) async {
      tester.view.physicalSize = const Size(3000, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: Column(children: [MonitoringBar()])),
          ),
        ),
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(MonitoringBar)),
      );
      c.read(workspaceProvider.notifier).setNodes([
        _projector('1', PowerStatus.on),
        _projector('2', PowerStatus.standby),
      ]);
      await tester.pumpAndSettle();
    }

    testWidgets('the chip is a BarChip, Tab shows its ring, a click none', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(
        find.descendant(of: online, matching: find.byType(BarChip)),
        findsNothing,
        reason: 'the key is on the chip itself',
      );
      expect(tester.widget(online), isA<BarChip>());
      expect(shownFocusRing(tester, online), isNull);

      expect(await _tabTo(tester, online), isTrue);
      expect(shownFocusRing(tester, online), isNotNull);
      _expectOneFocusLook(tester, online);

      await tester.tap(online, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(
        ProviderScope.containerOf(tester.element(find.byType(MonitoringBar)))
            .read(monitoringFilterProvider)
            .quick,
        MonitoringQuickFilter.online,
      );
      expect(shownFocusRing(tester, online), isNull);
    });
  });

  group('Event log filters', () {
    final alerts = find.byKey(const ValueKey('event-log-filter-alerts'));

    testWidgets('the chip is a BarChip, Tab shows its ring, a click none', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final search = TextEditingController();
      final searchFocus = FocusNode();
      addTearDown(search.dispose);
      addTearDown(searchFocus.dispose);
      var picked = EventLogFilter.all;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                EventLogHeader(
                  narrow: false,
                  filter: picked,
                  counts: {for (final f in EventLogFilter.values) f: 3},
                  onFilter: (f) => picked = f,
                  search: search,
                  searchFocus: searchFocus,
                  onSearch: (_) {},
                  follow: true,
                  onFollow: () {},
                  copiedCount: null,
                  onCopy: null,
                  onClear: null,
                  onClose: () {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.widget(alerts), isA<BarChip>());
      expect(shownFocusRing(tester, alerts), isNull);

      expect(await _tabTo(tester, alerts), isTrue);
      expect(shownFocusRing(tester, alerts), isNotNull);
      _expectOneFocusLook(tester, alerts);

      await tester.tap(alerts, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(picked, EventLogFilter.alerts);
      expect(shownFocusRing(tester, alerts), isNull);
    });
  });
}
