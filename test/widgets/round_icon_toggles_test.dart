import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/alert_rule.dart';
import 'package:projector_grid/features/workspace/domain/alerts.dart';
import 'package:projector_grid/features/workspace/domain/list_selection.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_badge.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/selection_checkbox.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/selection_header_control.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row_actions.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

// The round icon toggles, steps and row actions (shape round S4). Every rect
// below was measured on the base (before the round shapes), with the app
// fonts: apart from the selection header control, which grows from 48 to 52
// and moves 4 px left, none of them may change.

String _r(Rect r) =>
    '${r.left.toStringAsFixed(2)},${r.top.toStringAsFixed(2)},'
    '${r.width.toStringAsFixed(2)},${r.height.toStringAsFixed(2)}';

/// The corner radius of a face's shape (a stadium or a circle reads as half
/// its short side).
double _corner(ShapeBorder? shape, Size size) => switch (shape) {
  RoundedRectangleBorder(:final borderRadius) =>
    borderRadius.resolve(TextDirection.ltr).topLeft.x,
  StadiumBorder() || CircleBorder() => size.shortestSide / 2,
  _ => throw StateError('unexpected shape $shape'),
};

/// The face radius of a button: its Material's shape.
double _faceRadius(WidgetTester tester, Finder button) {
  final material = find
      .descendant(of: button, matching: find.byType(Material))
      .first;
  return _corner(
    tester.widget<Material>(material).shape,
    tester.getSize(button),
  );
}

/// The radius the hover and press ink is clipped to.
double _inkRadius(WidgetTester tester, Finder button) {
  final ink = tester.widget<InkResponse>(
    find
        .descendant(
          of: button,
          matching: find.byWidgetPredicate((w) => w is InkResponse),
        )
        .first,
  );
  final size = tester.getSize(button);
  final custom = ink.customBorder;
  if (custom != null) return _corner(custom, size);
  return ink.borderRadius!.resolve(TextDirection.ltr).topLeft.x;
}

/// The corner radius of a Container / DecoratedBox fill.
double _fillRadius(WidgetTester tester, Finder box) {
  final w = tester.widget(box);
  final decoration = w is Container
      ? w.decoration! as BoxDecoration
      : (w as DecoratedBox).decoration as BoxDecoration;
  return (decoration.borderRadius! as BorderRadius)
      .resolve(TextDirection.ltr)
      .topLeft
      .x;
}

class _FakeAlerts extends AlertsNotifier {
  @override
  Map<AlertKey, ActiveAlert> build() => {
    for (final a in [
      ActiveAlert(
        nodeId: '1',
        rule: AlertRule.offline,
        item: '',
        severity: AlertSeverity.critical,
        value: 'No answer',
        since: DateTime.now().subtract(const Duration(minutes: 12)),
        acknowledged: false,
      ),
    ])
      a.key: a,
  };
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  // Desktop: the buttons take no 48 px tap target.
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [alertsProvider.overrideWith(_FakeAlerts.new)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: Padding(padding: const EdgeInsets.all(20), child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// Face radius, ink radius, the ring after Tab (radius = face, 2 px out)
  /// and the rect, of one button.
  Future<void> expectRound(
    WidgetTester tester,
    Finder button, {
    required double radius,
    required String rect,
    double distance = 2,
  }) async {
    expect(_r(tester.getRect(button)), rect, reason: 'rect');
    expect(_faceRadius(tester, button), radius, reason: 'face');
    expect(_inkRadius(tester, button), radius, reason: 'hover and press ink');
    expect(await tabOnto(tester, button), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final ring = shownFocusRing(tester, button);
    expect(ring, isNotNull, reason: 'ring');
    expect(ring!.radius, radius, reason: 'ring shares the face radius');
    expect(ring.outside, isTrue);
    expect(ring.distance, distance);
  }

  group('the alerts panel toggles', () {
    testWidgets('are 32 px circles, the ring and the ink round them', (
      tester,
    ) async {
      await pump(
        tester,
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            AlertPanelIconButton(
              key: const ValueKey('off'),
              icon: Icons.layers,
              label: 'Sort',
              selected: false,
              onPressed: () {},
            ),
            AlertPanelIconButton(
              key: const ValueKey('on'),
              icon: Icons.layers,
              label: 'Sort',
              selected: true,
              onPressed: () {},
            ),
          ],
        ),
      );
      Finder button(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(IconButton),
      );
      await expectRound(
        tester,
        button('off'),
        radius: 16,
        rect: '20.00,20.00,32.00,32.00',
      );
      await expectRound(
        tester,
        button('on'),
        radius: 16,
        rect: '62.00,20.00,32.00,32.00',
      );
    }, variant: windows);
  });

  group('the Edge Blending side toggles', () {
    testWidgets('are 34 px circles, the outline too', (tester) async {
      await pump(
        tester,
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            EdgeBlendToggle(
              key: const ValueKey('off'),
              icon: Icons.grid_4x4,
              tooltip: 'Markers',
              selected: false,
              onChanged: (_) {},
            ),
            EdgeBlendToggle(
              key: const ValueKey('on'),
              icon: Icons.grid_4x4,
              tooltip: 'Markers',
              selected: true,
              onChanged: (_) {},
            ),
          ],
        ),
      );
      Finder button(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(IconButton),
      );
      await expectRound(
        tester,
        button('off'),
        radius: 17,
        rect: '20.00,20.00,34.00,34.00',
      );
      await expectRound(
        tester,
        button('on'),
        radius: 17,
        rect: '64.00,20.00,34.00,34.00',
      );
    }, variant: windows);
  });

  group('the slider steps', () {
    testWidgets('are 32 px circles on the same square hit box', (tester) async {
      await pump(
        tester,
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            StepButton.minus(
              key: const ValueKey('minus'),
              onStep: (_) {},
              tooltip: 'Less',
            ),
            StepButton.plus(
              key: const ValueKey('plus'),
              onStep: (_) {},
              tooltip: 'More',
            ),
          ],
        ),
      );
      Finder button(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(IconButton),
      );
      await expectRound(
        tester,
        button('minus'),
        radius: 16,
        rect: '20.00,20.00,32.00,32.00',
      );
      await expectRound(
        tester,
        button('plus'),
        radius: 16,
        rect: '62.00,20.00,32.00,32.00',
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('plus'))),
        const Size(32, 32),
      );
    }, variant: windows);
  });

  group('the event log row actions', () {
    testWidgets('the text actions and their backing are 28 px pills', (
      tester,
    ) async {
      await pump(
        tester,
        EventLogRowActions(
          children: [
            EventLogTextAction(
              key: const ValueKey('locate'),
              label: 'Locate',
              icon: Icons.my_location,
              onPressed: () {},
            ),
            EventLogTextAction(
              key: const ValueKey('retry'),
              label: 'Retry failed',
              onPressed: () {},
            ),
          ],
        ),
      );
      final backing = find
          .descendant(
            of: find.byType(EventLogRowActions),
            matching: find.byType(DecoratedBox),
          )
          .first;
      expect(_r(tester.getRect(backing)), '20.00,20.00,172.85,28.00');
      expect(_fillRadius(tester, backing), 14);
      const rects = {
        'locate': '20.00,20.00,83.28,28.00',
        'retry': '105.28,20.00,87.57,28.00',
      };
      for (final key in rects.keys) {
        final action = find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(TextButton),
        );
        await expectRound(
          tester,
          action,
          radius: 14,
          rect: rects[key]!,
          distance: EventLogRowActions.ringDistance,
        );
      }
    }, variant: windows);
  });

  group('the event log Follow button', () {
    testWidgets('is a circle in both states, the ring follows', (tester) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = makeContainer(FakeProtocolService());
      container.read(workspaceProvider.notifier).setNodes([node('1')]);
      container
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              type: LogEventType.connectivity,
              severity: LogSeverity.info,
              message: 'Came online',
              projectorIp: '10.0.0.1',
              timestamp: DateTime(2026, 1, 1, 9, 30),
            ),
          );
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
      final follow = find.descendant(
        of: find.byKey(const ValueKey('event-log-follow')),
        matching: find.byType(IconButton),
      );
      // On by default: the selected face.
      expect(tester.getSize(follow), const Size(36, 36));
      expect(_faceRadius(tester, follow), 18);
      expect(_inkRadius(tester, follow), 18);
      final rectOn = _r(tester.getRect(follow));
      expect(await tabOnto(tester, follow), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(shownFocusRing(tester, follow)!.radius, 18);

      // Off: the same circle in the same place.
      await tester.tap(follow, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_r(tester.getRect(follow)), rectOn);
      expect(_faceRadius(tester, follow), 18);
    }, variant: windows);
  });

  group('the card alert badge', () {
    testWidgets('is a pill 18 px high', (tester) async {
      await pump(
        tester,
        const AlertBadge(
          node: ProjectorNode(
            id: '1',
            name: 'PRJ-03',
            ipAddress: '10.0.0.13',
            x: 0,
            y: 0,
          ),
        ),
      );
      final fill = find
          .descendant(
            of: find.byType(AlertBadge),
            matching: find.byType(Container),
          )
          .first;
      expect(_r(tester.getRect(fill)), '20.00,20.00,20.00,18.00');
      expect(_fillRadius(tester, fill), 9);
    }, variant: windows);
  });

  group('the selection header control', () {
    const checkKey = ValueKey('header-check');

    Future<void> pumpHeader(WidgetTester tester) async {
      await pump(
        tester,
        SizedBox(
          width: 56,
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectionHeaderControl<int>(
                  checkboxKey: checkKey,
                  level: SelectionLevel.none,
                  all: const SelectionMenuEntry(
                    value: 0,
                    label: 'Select all',
                    count: 3,
                  ),
                  filters: const [],
                  onToggle: () {},
                  onPick: (_) {},
                  onClear: () {},
                ),
              ),
              const SizedBox(height: 8),
              const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox.square(
                    key: ValueKey('row-check'),
                    dimension: kSelectionCheckboxSize,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Finder shape() => find
        .descendant(
          of: find.byType(SelectionHeaderControl<int>),
          matching: find.byType(Container),
        )
        .first;

    testWidgets('is a 52 x 28 pill at the column edge, the checkbox stays '
        'over the row checkboxes', (tester) async {
      await pumpHeader(tester);
      // Base: 48 x 28 at column x 4 (here the column starts at x 20).
      expect(_r(tester.getRect(shape())), '20.00,20.00,52.00,28.00');
      expect(_fillRadius(tester, shape()), 14);
      final check = tester.getRect(find.byKey(checkKey));
      final row = tester.getRect(find.byKey(const ValueKey('row-check')));
      expect(_r(check), '26.00,22.00,24.00,24.00');
      expect(check.left, row.left, reason: 'over the row checkboxes');
      expect(check.width, row.width);
    }, variant: windows);

    testWidgets('the chevron is centred in its 22 px part, 1 px right of '
        'where it was', (tester) async {
      await pumpHeader(tester);
      final control = tester.getRect(shape());
      final chevron = tester.getRect(find.byIcon(Icons.expand_more));
      // The 20 px arrow box sits 1 px in from the part's left edge.
      expect(_r(chevron), '51.00,20.00,20.00,28.00');
      final part = tester.getRect(
        find.byKey(const ValueKey('selection-part-arrow')),
      );
      expect(part.width, 22);
      expect(part.right, control.right);
      expect(chevron.center.dx, part.center.dx);
    }, variant: windows);

    testWidgets('the checkbox rings its own 24 px box, the arrow its centred '
        '22 x 28 part with a round end', (tester) async {
      await pumpHeader(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final check = shownFocusRing(
        tester,
        find.byKey(const ValueKey('selection-part-check')),
      );
      expect(check, isNotNull);
      expect(check!.radius, 8);
      expect(check.outside, isFalse);
      final checkRing = find.byWidget(check);
      expect(tester.getRect(checkRing), tester.getRect(find.byKey(checkKey)));
      expect(tester.getSize(checkRing), const Size(24, 24));

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final arrow = shownFocusRing(
        tester,
        find.byKey(const ValueKey('selection-part-arrow')),
      );
      expect(arrow, isNotNull);
      expect(arrow!.radius, 11);
      expect(tester.getSize(find.byWidget(arrow)), const Size(22, 28));
      expect(
        tester.getRect(find.byWidget(arrow)).center.dx,
        tester.getRect(find.byIcon(Icons.expand_more)).center.dx,
      );
    }, variant: windows);
  });
}
