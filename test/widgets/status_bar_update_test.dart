import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/osc_status.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/osc_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/poll_status_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/status_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/status_bar_item.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

class _FakeOsc extends OscNotifier {
  _FakeOsc(this.status);

  final OscStatus status;

  @override
  OscStatus build() => status;
}

class _FakeWeb extends WebServerNotifier {
  _FakeWeb(this.running);

  final bool running;

  @override
  bool build() => running;
}

ProjectorNode _node(int i, {ConnectionStatus? status}) => ProjectorNode(
  id: 'n$i',
  name: 'PT-RZ$i',
  ipAddress: '10.0.1.$i',
  x: 0,
  y: 0,
  connectionStatus: status ?? ConnectionStatus.connected,
  polled: true,
);

const _slot = ValueKey('status-update-slot');
const _entry = ValueKey('status-update');
const _fixedKeys = [
  ValueKey('status-osc'),
  ValueKey('status-web'),
  ValueKey('status-updated'),
];

/// Where the bar's other items are, by key, plus the first word.
Map<Object, Rect> _rects(WidgetTester tester) => {
  for (final k in const [
    ValueKey('status-online'),
    ValueKey('status-offline'),
    ValueKey('status-alerts'),
    ValueKey('status-osc'),
    ValueKey('status-web'),
    ValueKey('status-updated'),
  ])
    k: tester.getRect(find.byKey(k).first),
  'projectors': tester.getRect(find.text('Projectors')),
};

UpdateState _state(UpdatePhase phase, {int received = 11200000}) =>
    fakeUpdateState(phase, received: received);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  Future<ProviderContainer> pump(
    WidgetTester tester,
    FakeUpdateNotifier notifier, {
    double width = 1600,
    ThemeData? theme,
    List<ProjectorNode> nodes = const [],
    List<Override> overrides = const [],
    OscStatus osc = const OscListening(9000),
    bool web = true,
  }) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A fresh scope and bar each time: a second pump would keep the first's
    // providers and the bar's last mode.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ...updateBaseOverrides(FakeUpdateService()),
          updateProvider.overrideWith(() => notifier),
          oscProvider.overrideWith(() => _FakeOsc(osc)),
          webServerProvider.overrideWith(() => _FakeWeb(web)),
          ...overrides,
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                LayoutBuilder(builder: (_, _) => const StatusBar()),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.byType(StatusBar)));
    c.read(workspaceProvider.notifier).setNodes(nodes);
    c.read(pollStatusProvider.notifier).completed();
    await tester.pump();
    return c;
  }

  Future<void> hover(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(target));
    await tester.pump(const Duration(milliseconds: 800));
  }

  Rect rectOf(WidgetTester tester, Key key) =>
      tester.getRect(find.byKey(key).first);

  group('entry', () {
    testWidgets('is absent without a found version', (tester) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.idle));
      await pump(tester, notifier);
      expect(find.byKey(_entry), findsNothing);
      expect(find.byKey(_slot), findsNothing);
      for (final phase in [
        UpdatePhase.checking,
        UpdatePhase.upToDate,
        UpdatePhase.error,
      ]) {
        notifier.set(_state(phase));
        await tester.pump();
        expect(find.byKey(_entry), findsNothing, reason: phase.name);
      }
    });

    testWidgets('is absent for a skipped version', (tester) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
      final c = await pump(tester, notifier);
      expect(find.byKey(_entry), findsOneWidget);
      c.read(appSettingsProvider.notifier).setSkippedUpdateVersion('2.2.0');
      await tester.pump();
      expect(find.byKey(_entry), findsNothing);
    });

    for (final (name, osc, web) in [
      ('OSC and Web on', const OscListening(9000), true),
      ('OSC and Web off', const OscOff(), false),
      ('OSC on only', const OscListening(9000), false),
      ('Web on only', const OscOff(), true),
    ]) {
      testWidgets('OSC, Web and Updated do not move when it comes and goes '
          '($name)', (tester) async {
        final notifier = FakeUpdateNotifier(_state(UpdatePhase.idle));
        await pump(tester, notifier, nodes: [_node(1)], osc: osc, web: web);
        // The items that are shown; the others are not on the bar.
        final keys = [
          for (final k in _fixedKeys)
            if (find.byKey(k).evaluate().isNotEmpty) k,
        ];
        expect(keys, contains(const ValueKey('status-updated')));
        final without = [for (final k in keys) rectOf(tester, k)];
        final dividersWithout = find.byType(StatusBarDivider).evaluate().length;
        final ownDivider = osc is OscOff && !web ? 0 : 1;

        for (final phase in [
          UpdatePhase.available,
          UpdatePhase.downloading,
          UpdatePhase.ready,
        ]) {
          notifier.set(_state(phase));
          await tester.pump();
          expect(find.byKey(_entry), findsOneWidget, reason: phase.name);
          expect(
            find.byType(StatusBarDivider).evaluate().length,
            dividersWithout + ownDivider,
            reason: '${phase.name}: its own divider',
          );
          expect(
            [for (final k in keys) rectOf(tester, k)],
            without,
            reason: phase.name,
          );
        }
        notifier.set(_state(UpdatePhase.idle));
        await tester.pump();
        expect(
          find.byType(StatusBarDivider).evaluate().length,
          dividersWithout,
        );
        expect([for (final k in keys) rectOf(tester, k)], without);
      });
    }

    /// The dividers between the entry and Updated.
    int dividersAfterEntry(WidgetTester tester) {
      final entry = rectOf(tester, _slot);
      final updated = rectOf(tester, const ValueKey('status-updated'));
      return [
        for (final d in find.byType(StatusBarDivider).evaluate())
          tester.getRect(find.byWidget(d.widget)),
      ].where((r) => r.left > entry.right && r.right < updated.left).length;
    }

    testWidgets('with OSC and Web off, one divider stands between the entry '
        'and Updated', (tester) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        nodes: [_node(1)],
        osc: const OscOff(),
        web: false,
      );
      expect(find.byKey(const ValueKey('status-osc')), findsNothing);
      expect(find.byKey(const ValueKey('status-web')), findsNothing);
      expect(dividersAfterEntry(tester), 1);
    });

    testWidgets('with OSC on, the entry has its divider and the one before '
        'Updated stays', (tester) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        nodes: [_node(1)],
        osc: const OscListening(9000),
        web: false,
      );
      expect(dividersAfterEntry(tester), 2);
    });

    testWidgets('with Web on, the entry has its divider too', (tester) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        nodes: [_node(1)],
        osc: const OscOff(),
        web: true,
      );
      expect(dividersAfterEntry(tester), 2);
    });

    testWidgets('a port that failed to bind keeps the OSC item and the '
        'divider', (tester) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        nodes: [_node(1)],
        osc: const OscBindFailed(9000),
        web: false,
      );
      expect(find.byKey(const ValueKey('status-osc')), findsOneWidget);
      expect(dividersAfterEntry(tester), 2);
    });

    testWidgets('sits between the alerts and OSC, with its divider after it', (
      tester,
    ) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        nodes: [_node(1)],
      );
      final alerts = rectOf(tester, const ValueKey('status-alerts'));
      final slot = rectOf(tester, _slot);
      final osc = rectOf(tester, const ValueKey('status-osc'));
      expect(slot.left, greaterThan(alerts.right));
      expect(slot.right, lessThan(osc.left));
      // The divider's 8 px margin and 4 px gap, then OSC.
      expect(osc.left - slot.right, greaterThanOrEqualTo(8 + 1 + 8));
    });
  });

  group('labels', () {
    testWidgets('available, downloading and ready', (tester) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
      await pump(tester, notifier);
      expect(find.text('Update 2.2.0 available'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_circle_up), findsOneWidget);

      notifier.set(_state(UpdatePhase.downloading));
      await tester.pump();
      expect(find.text('Downloading update 45%'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_circle_up), findsNothing);
      final ring = tester.widget<CircularProgressIndicator>(
        find.descendant(
          of: find.byKey(_entry),
          matching: find.byType(CircularProgressIndicator),
        ),
      );
      expect(ring.value, closeTo(11.2 / 24.6, 0.001));
      // In the 14 px box the icon has, like the Updated spinner.
      expect(
        tester.getSize(
          find
              .ancestor(
                of: find.byType(CircularProgressIndicator),
                matching: find.byType(SizedBox),
              )
              .first,
        ),
        const Size.square(14),
      );

      notifier.set(_state(UpdatePhase.ready));
      await tester.pump();
      expect(find.text('Update 2.2.0 ready to install'), findsOneWidget);
      expect(find.byIcon(Icons.restart_alt), findsOneWidget);
    });

    testWidgets('an error with an offer still shows the version', (
      tester,
    ) async {
      final base = _state(UpdatePhase.available);
      await pump(
        tester,
        FakeUpdateNotifier(
          UpdateState(
            phase: UpdatePhase.error,
            currentVersion: base.currentVersion,
            offer: base.offer,
            failure: const UpdateFailure(
              UpdateStage.download,
              UpdateFailureReason.diskError,
            ),
          ),
        ),
      );
      expect(find.text('Update 2.2.0 available'), findsOneWidget);
    });

    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('the version and the percentage are bold like the counts, '
          '$name', (tester) async {
        final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
        await pump(tester, notifier, theme: theme);
        final t = AppText.of(tester.element(find.byKey(_entry)));

        /// The bold span of the label with [text]: its style and the words
        /// around it.
        (TextStyle?, List<String>) parts(String text) {
          final span =
              tester.widget<Text>(find.text(text)).textSpan! as TextSpan;
          final children = span.children!.cast<TextSpan>();
          return (children[1].style, [for (final c in children) c.text!]);
        }

        for (final (text, words) in [
          ('Update 2.2.0 available', ['Update ', '2.2.0', ' available']),
        ]) {
          final (style, got) = parts(text);
          expect(got, words);
          expect(style!.fontWeight, FontWeight.w600);
          expect(style.color, t.primary);
          expect(style.fontSize, t.body.fontSize);
          expect(
            style.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
        }
        // The words around it stay in the bar's description style.
        final plain =
            (tester.widget<Text>(find.text('Update 2.2.0 available')).textSpan!
                    as TextSpan)
                .children!
                .first;
        expect(plain.style, isNull);

        notifier.set(_state(UpdatePhase.downloading));
        await tester.pump();
        final (pctStyle, pct) = parts('Downloading update 45%');
        expect(pct, ['Downloading update ', '45%', '']);
        expect(pctStyle!.fontWeight, FontWeight.w600);

        notifier.set(_state(UpdatePhase.ready));
        await tester.pump();
        final (readyStyle, ready) = parts('Update 2.2.0 ready to install');
        expect(ready, ['Update ', '2.2.0', ' ready to install']);
        expect(readyStyle!.fontWeight, FontWeight.w600);
      });
    }

    testWidgets('the narrow label is the bold value alone', (tester) async {
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.available)),
        width: 800,
        nodes: [
          for (var i = 1; i <= 120; i++) _node(i),
          for (var i = 121; i <= 230; i++)
            _node(i, status: ConnectionStatus.offline),
        ],
      );
      final span =
          tester.widget<Text>(find.text('2.2.0')).textSpan! as TextSpan;
      expect(span.style!.fontWeight, FontWeight.w600);
    });

    testWidgets('the icon is 14 px in the primary colour', (tester) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.available)));
      final icon = tester.widget<Icon>(find.byIcon(Icons.arrow_circle_up));
      expect(icon.size, 14);
      expect(icon.color, AppTheme.darkTheme.colorScheme.primary);
    });

    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('the narrow bar shows the icon and the version, $name', (
        tester,
      ) async {
        final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
        await pump(
          tester,
          notifier,
          width: 800,
          theme: theme,
          nodes: [
            for (var i = 1; i <= 120; i++) _node(i),
            for (var i = 121; i <= 230; i++)
              _node(i, status: ConnectionStatus.offline),
          ],
        );
        expect(tester.takeException(), isNull);
        // Narrow: no word of the bar is shown.
        expect(find.text('Projectors'), findsNothing);
        expect(find.text('Update 2.2.0 available'), findsNothing);
        expect(find.text('2.2.0'), findsOneWidget);
        expect(find.byIcon(Icons.arrow_circle_up), findsOneWidget);

        notifier.set(_state(UpdatePhase.downloading));
        await tester.pump();
        expect(find.text('45%'), findsOneWidget);
        expect(find.text('Downloading update 45%'), findsNothing);

        notifier.set(_state(UpdatePhase.ready));
        await tester.pump();
        expect(find.text('2.2.0'), findsOneWidget);
        expect(find.byIcon(Icons.restart_alt), findsOneWidget);

        // Everything is inside the window, in order.
        for (final k in [_slot, ..._fixedKeys]) {
          final r = rectOf(tester, k);
          expect(r.left, greaterThanOrEqualTo(0), reason: '$k');
          expect(r.right, lessThanOrEqualTo(800), reason: '$k');
        }
        expect(
          rectOf(tester, const ValueKey('status-alerts')).right,
          lessThan(rectOf(tester, _slot).left),
        );
        expect(
          rectOf(tester, _slot).right,
          lessThan(rectOf(tester, const ValueKey('status-osc')).left),
        );
      });
    }

    testWidgets('the narrow slot is the same width for every label', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
      await pump(
        tester,
        notifier,
        width: 800,
        nodes: [
          for (var i = 1; i <= 120; i++) _node(i),
          for (var i = 121; i <= 230; i++)
            _node(i, status: ConnectionStatus.offline),
        ],
      );
      final widths = <double>[];
      for (final state in [
        _state(UpdatePhase.available),
        _state(UpdatePhase.downloading, received: 0),
        _state(UpdatePhase.downloading, received: 24600000),
        _state(UpdatePhase.ready),
      ]) {
        notifier.set(state);
        await tester.pump();
        widths.add(tester.getSize(find.byKey(_slot).first).width);
      }
      expect(widths.toSet(), hasLength(1), reason: '$widths');
    });
  });

  group('steps down', () {
    final nodes = [
      for (var i = 1; i <= 16; i++) _node(i),
      for (var i = 17; i <= 18; i++) _node(i, status: ConnectionStatus.offline),
    ];

    /// What the bar looks like at [width] with [state] in the entry.
    Future<String> modeAt(
      WidgetTester tester,
      double width,
      UpdateState state,
    ) async {
      await pump(tester, FakeUpdateNotifier(state), width: width, nodes: nodes);
      expect(tester.takeException(), isNull, reason: '$width');
      final words = find.text('Projectors').evaluate().isNotEmpty;
      if (!words) return 'narrow';
      if (find.text('Update 2.2.0 available').evaluate().isNotEmpty) {
        return 'full';
      }
      return find.text('2.2.0').evaluate().isNotEmpty ? 'compact' : 'no entry';
    }

    testWidgets('the entry steps down first, then the whole bar', (
      tester,
    ) async {
      final modes = <double, String>{};
      for (var w = 800.0; w <= 1500; w += 20) {
        modes[w] = await modeAt(tester, w, _state(UpdatePhase.available));
      }
      // Narrow, then compact, then full as the window grows, and each one
      // happens.
      final order = ['narrow', 'compact', 'full'];
      final seen = modes.values.map(order.indexOf).toList();
      expect(seen, [...seen]..sort(), reason: '$modes');
      expect(modes.values.toSet(), {
        'narrow',
        'compact',
        'full',
      }, reason: '$modes');
    });

    testWidgets('in the compact range only the entry changes', (tester) async {
      // The middle of the windows where the entry is narrow and the bar is
      // full, clear of the hysteresis at both ends.
      final compact = <double>[];
      for (var w = 800.0; w <= 1500; w += 10) {
        if (await modeAt(tester, w, _state(UpdatePhase.available)) ==
            'compact') {
          compact.add(w);
        }
      }
      expect(compact.length, greaterThan(10), reason: '$compact');
      final width = compact[compact.length ~/ 2];
      final entry = _state(UpdatePhase.available);
      await pump(tester, FakeUpdateNotifier(entry), width: width, nodes: nodes);
      expect(find.text('2.2.0'), findsOneWidget);
      expect(find.text('Projectors'), findsOneWidget);
      for (final word in ['Online', 'Offline', 'Alerts', 'Web']) {
        expect(find.text(word), findsOneWidget, reason: word);
      }
      expect(
        find.textContaining('OSC', findRichText: true),
        findsOneWidget,
        reason: 'the OSC item keeps its word',
      );
      expect(find.byIcon(Icons.arrow_circle_up), findsOneWidget);
      final shown = _rects(tester);

      // Without the entry the same width is the full bar, and nothing else
      // moved when the entry came.
      await pump(
        tester,
        FakeUpdateNotifier(_state(UpdatePhase.idle)),
        width: width,
        nodes: nodes,
      );
      expect(find.text('Projectors'), findsOneWidget);
      expect(find.byKey(_entry), findsNothing);
      final hidden = _rects(tester);
      expect(shown.keys, hidden.keys);
      for (final key in hidden.keys) {
        expect(shown[key], hidden[key], reason: '$key');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('below the lower threshold the whole bar is narrow', (
      tester,
    ) async {
      expect(
        await modeAt(tester, 800, _state(UpdatePhase.available)),
        'narrow',
      );
      expect(find.text('2.2.0'), findsOneWidget);
      expect(find.text('Online'), findsNothing);
    });
  });

  group('slot', () {
    testWidgets('has one width for every label and holds the item at its '
        'right edge', (tester) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.available));
      await pump(tester, notifier);
      final slotWidths = <double>[];
      final itemWidths = <double>[];
      for (final state in [
        _state(UpdatePhase.available),
        _state(UpdatePhase.downloading, received: 0),
        _state(UpdatePhase.downloading),
        _state(UpdatePhase.downloading, received: 24600000),
        _state(UpdatePhase.ready),
      ]) {
        notifier.set(state);
        await tester.pump();
        final slot = rectOf(tester, _slot);
        final item = rectOf(tester, _entry);
        slotWidths.add(slot.width);
        itemWidths.add(item.width);
        expect(item.right, closeTo(slot.right, 0.01), reason: state.phase.name);
        expect(item.left, greaterThanOrEqualTo(slot.left));
      }
      expect(slotWidths.toSet(), hasLength(1), reason: '$slotWidths');
      // The longest label fills it; the shorter ones leave room on the left.
      expect(itemWidths.last, closeTo(slotWidths.first, 0.5));
      expect(itemWidths.first, lessThan(itemWidths.last));
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the item is hit, not the empty part of the slot', (
      tester,
    ) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.available)));
      final slot = rectOf(tester, _slot);
      final item = rectOf(tester, _entry);
      expect(item.left, greaterThan(slot.left + 4));

      await tester.tapAt(
        Offset(slot.left + 2, slot.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(UpdateDialog), findsNothing);

      await tester.tap(find.byKey(_entry), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(UpdateDialog), findsOneWidget);
    });

    testWidgets('the item is a status bar item', (tester) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.ready)));
      expect(find.byKey(_entry), findsOneWidget);
      expect(tester.widget(find.byKey(_entry)), isA<StatusBarItem>());
    });
  });

  group('click', () {
    testWidgets('opens the dialog on the current state, with no check', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(_state(UpdatePhase.downloading));
      await pump(tester, notifier);
      await tester.tap(find.byKey(_entry), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Software Update'), findsOneWidget);
      expect(find.text('Downloading 2.2.0'), findsOneWidget);
      expect(notifier.calls, isEmpty);
    });
  });

  group('tooltip', () {
    /// How many lines each of [texts] takes in the open tooltip.
    List<int> lineCounts(WidgetTester tester, List<String> texts) {
      int lines(String text) {
        final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
        // The same text with all the room it wants is its one-line height.
        final oneLine = TextPainter(
          text: paragraph.text,
          textDirection: TextDirection.ltr,
          textScaler: paragraph.textScaler,
        )..layout();
        final count = (paragraph.size.height / oneLine.height).round();
        oneLine.dispose();
        return count;
      }

      return [for (final text in texts) lines(text)];
    }

    testWidgets('available', (tester) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.available)));
      await hover(tester, find.byKey(_entry));
      expect(find.text('Projector Grid 2.2.0 is available'), findsOneWidget);
      expect(
        find.text('You have 2.1.0. Nothing is downloaded.'),
        findsOneWidget,
      );
      expect(find.text("Click to see what's new and install"), findsOneWidget);
    });

    for (final (name, phase, texts) in [
      (
        'available',
        UpdatePhase.available,
        [
          'Projector Grid 2.2.0 is available',
          'You have 2.1.0. Nothing is downloaded.',
          "Click to see what's new and install",
        ],
      ),
      (
        'downloading',
        UpdatePhase.downloading,
        [
          'Downloading Projector Grid 2.2.0',
          '11.2 MB of 24.6 MB',
          'Click to see the progress',
        ],
      ),
      (
        'ready',
        UpdatePhase.ready,
        [
          'Projector Grid 2.2.0 is ready to install',
          'Downloaded and checked',
          'Click to install',
        ],
      ),
    ]) {
      testWidgets('$name: every line of text is one line, no word alone', (
        tester,
      ) async {
        await pump(tester, FakeUpdateNotifier(_state(phase)));
        await hover(tester, find.byKey(_entry));
        expect(lineCounts(tester, texts), [1, 1, 1], reason: name);
      });
    }

    testWidgets('downloading', (tester) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.downloading)));
      await hover(tester, find.byKey(_entry));
      expect(find.text('Downloading Projector Grid 2.2.0'), findsOneWidget);
      expect(find.text('11.2 MB of 24.6 MB'), findsOneWidget);
      expect(find.text('Click to see the progress'), findsOneWidget);
    });

    testWidgets('ready', (tester) async {
      await pump(tester, FakeUpdateNotifier(_state(UpdatePhase.ready)));
      await hover(tester, find.byKey(_entry));
      expect(
        find.text('Projector Grid 2.2.0 is ready to install'),
        findsOneWidget,
      );
      expect(find.text('Downloaded and checked'), findsOneWidget);
      expect(find.text('Click to install'), findsOneWidget);
    });
  });
}
