import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_checkbox.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/labeled_slider_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_canvas.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/sleek_stepper_input.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_clear_probe.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _a = ProjectorNode(
  id: 'a',
  name: 'PRJ-01',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);
const _b = ProjectorNode(
  id: 'b',
  name: 'PRJ-02',
  ipAddress: '10.0.0.2',
  x: 200,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);

const _full = Size(1920, 1080);
const _small = Size(800, 600);

void main() {
  useTempConfigDir();

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:EDBI0': 'EDBI0=+00001',
      'QID': 'PT-RQ35K',
      'QGL': '1',
      'QGR': '1',
      'QVX:ELWI0': 'ELWI0=+00192',
      'QVX:ERWI0': 'ERWI0=+00192',
      'QJI': '000,000,000,000',
    });
  });

  /// B answers nothing at all.
  void silenceB() => fake.rawResponsesByIp[_b.ipAddress] = {
    for (final q in edgeBlendQueries()) q: null,
  };

  Future<void> pump(
    WidgetTester tester, {
    bool pair = false,
    Size size = _full,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // A fresh tree, so a second pump in one test opens a new dialog.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.darkTheme
              : AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    // Not const: the dialog's assert reads the length.
                    builder: (_) =>
                        EdgeBlendingDialog(nodes: pair ? [_a, _b] : [_a]),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(edgeBlendTabsKey),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  Rect rectOf(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));

  Map<Key, Rect> frame(WidgetTester tester) => {
    for (final k in [
      edgeBlendModeTilesKey,
      edgeBlendTabsKey,
      edgeBlendCanvasCardKey,
      edgeBlendControlsCardKey,
    ])
      k: rectOf(tester, k),
  };

  List<(String, String)> writes(String prefix) => [
    for (final (ip, cmd) in fake.sentRaw)
      if (cmd.startsWith(prefix)) (ip, cmd),
  ];

  group('pair', () {
    testWidgets('the facing card carries the Link chip, linked', (
      tester,
    ) async {
      await pump(tester, pair: true);
      expect(find.text('Linked with B Left'), findsOneWidget);
      expect(
        find.textContaining('Edges of A', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Online'), findsOneWidget);
    });

    testWidgets('the A / B switch is the dialogs\' tab strip', (tester) async {
      await pump(tester, pair: true);
      double tabHeight(Key strip) => tester
          .getSize(
            find
                .descendant(
                  of: find.byKey(strip),
                  matching: find.byType(AnimatedContainer),
                )
                .first,
          )
          .height;
      // The raised tab fills the track, as on the Edge Blending tabs.
      expect(
        tabHeight(const ValueKey('edge-blend-projector-switch')),
        tabHeight(edgeBlendTabsKey),
      );
      await tester.tap(find.bySemanticsLabel('B 10.0.0.2'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Edges of B', findRichText: true),
        findsOneWidget,
      );
    });

    test('the pair badge speaks for the one worse off', () {
      expect(
        worstConnection([
          ConnectionStatus.connected,
          ConnectionStatus.unprotected,
        ]),
        ConnectionStatus.unprotected,
      );
      expect(
        worstConnection([
          ConnectionStatus.unauthorized,
          ConnectionStatus.unprotected,
        ]),
        ConnectionStatus.unauthorized,
      );
      expect(
        worstConnection([
          ConnectionStatus.offline,
          ConnectionStatus.unauthorized,
        ]),
        ConnectionStatus.offline,
      );
    });

    testWidgets('the linked overlapped row shows the link icon', (
      tester,
    ) async {
      await pump(tester, pair: true);
      await tapTab(tester, 'Black Level');
      expect(
        find.descendant(
          of: find.byKey(edgeBlendControlsCardKey),
          matching: find.byIcon(Icons.link),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Link turned on before Black Level loads copies the level '
        'once it has', (tester) async {
      fake.rawResponsesByIp[_a.ipAddress] = {
        'QVX:EBBS3': 'EBBS3=010,010,010,010',
      };
      await pump(tester, pair: true);
      await tester.tap(find.text('Linked with B Left'));
      await tester.pumpAndSettle();
      expect(find.text('Link with B Left'), findsOneWidget);
      await tester.tap(find.text('Link with B Left'));
      await tester.pumpAndSettle();
      fake.sentRaw.clear();
      await tapTab(tester, 'Black Level');
      expect(
        fake.sentRaw,
        contains((_b.ipAddress, 'VXX:EBBS2=010,010,010,010')),
      );
    });

    testWidgets('the A / B switch switches the active projector', (
      tester,
    ) async {
      await pump(tester, pair: true);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('edge-blend-projector-switch')),
          matching: find.text(_b.ipAddress),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Edges of B', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Linked with A Right'), findsOneWidget);
    });

    testWidgets('Markers writes both projectors', (tester) async {
      await pump(tester, pair: true);
      await tester.tap(find.byKey(const ValueKey('edge-blend-markers')));
      await tester.pumpAndSettle();
      expect(
        writes('VGM'),
        unorderedEquals([(_a.ipAddress, 'VGM:1'), (_b.ipAddress, 'VGM:1')]),
      );
    });

    testWidgets('B not replying: Markers goes to A only, B keeps its place', (
      tester,
    ) async {
      await pump(tester, pair: true);
      final online = frame(tester);

      silenceB();
      await pump(tester, pair: true);
      expect(find.text('B not replying'), findsOneWidget);
      expect(find.text('Link needs B'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(frame(tester), online);

      await tester.tap(find.byKey(const ValueKey('edge-blend-markers')));
      await tester.pumpAndSettle();
      expect(writes('VGM'), [(_a.ipAddress, 'VGM:1')]);
    });

    testWidgets('the overlap readout follows the facing widths', (
      tester,
    ) async {
      await pump(tester, pair: true);
      // 192 of 3840 on both: the wider Width, 5% of a raster.
      expect(find.text('Overlap 192 px, 5% of a raster'), findsOneWidget);
    });
  });

  group('edges', () {
    testWidgets('a disabled edge collapses to one row', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('edge-left-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('edge-upper-start')), findsNothing);
      expect(find.byKey(const ValueKey('edge-upper-width')), findsNothing);
      expect(find.text('Off'), findsWidgets);
    });

    testWidgets('a disabled edge keeps its border width shown but disabled', (
      tester,
    ) async {
      await pump(tester);
      await tapTab(tester, 'Black Level');
      bool ignored(String edge) => tester
          .widget<IgnorePointer>(
            find
                .ancestor(
                  of: find.byKey(ValueKey('border-width-$edge')),
                  matching: find.byType(IgnorePointer),
                )
                .first,
          )
          .ignoring;
      expect(find.byKey(const ValueKey('border-width-upper')), findsOneWidget);
      expect(ignored('upper'), isTrue);
      expect(ignored('left'), isFalse);
      // R, G, B of the four edges and their widths.
      expect(find.byType(SleekStepperInput), findsAtLeastNWidgets(16));
    });

    testWidgets('Start is amber, Width primary', (tester) async {
      await pump(tester);
      final context = tester.element(find.byType(EdgeBlendingDialog));
      Color? colorOf(String key) =>
          tester.widget<LabeledSliderRow>(find.byKey(ValueKey(key))).color;
      expect(colorOf('edge-left-start'), AppStatusColors.of(context).warning);
      expect(colorOf('edge-left-width'), Theme.of(context).colorScheme.primary);
    });
  });

  group('Off', () {
    testWidgets('shows the note over the canvas and keeps the layout', (
      tester,
    ) async {
      await pump(tester);
      final on = frame(tester);
      expect(find.byKey(const ValueKey('edge-blend-off-note')), findsNothing);

      fake.rawResponses['QVX:EDBI0'] = 'EDBI0=+00000';
      await pump(tester);
      expect(find.byKey(const ValueKey('edge-blend-off-note')), findsOneWidget);
      expect(find.text('Edge blending is off'), findsOneWidget);
      expect(frame(tester), on);
    });

    testWidgets('choosing Off writes the mode', (tester) async {
      await pump(tester);
      await tester.tap(find.text('No blending'));
      await tester.pumpAndSettle();
      expect(writes('VXX:EDBI0'), [(_a.ipAddress, 'VXX:EDBI0=+00000')]);
    });
  });

  group('layout', () {
    for (final size in [_full, _small]) {
      testWidgets('nothing moves between tabs, single and pair '
          '(${size.width})', (tester) async {
        await pump(tester, size: size);
        final blend = frame(tester);
        await tapTab(tester, 'Black Level');
        expect(frame(tester), blend);
        await tapTab(tester, 'Edge Blending');
        expect(frame(tester), blend);

        await pump(tester, pair: true, size: size);
        expect(frame(tester), blend);
        await tapTab(tester, 'Black Level');
        expect(frame(tester), blend);
      });

      testWidgets('the frame is in place while loading (${size.width})', (
        tester,
      ) async {
        await pump(tester, size: size);
        final loaded = frame(tester);
        // A projector that never answers: the same frame, no spinner alone.
        fake.rawResponses.clear();
        await pump(tester, size: size);
        expect(find.text('Retry'), findsOneWidget);
        expect(frame(tester), loaded);
      });
    }

    for (final brightness in Brightness.values) {
      testWidgets('800x600 lays out without overflow ($brightness)', (
        tester,
      ) async {
        await pump(tester, size: _small, brightness: brightness);
        await tapTab(tester, 'Black Level');
        await pump(tester, pair: true, size: _small, brightness: brightness);
        await tapTab(tester, 'Black Level');
        silenceB();
        await pump(tester, pair: true, size: _small, brightness: brightness);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Black Level that cannot be read', () {
    for (final size in [_small, const Size(1280, 800)]) {
      testWidgets('no reply view in the controls card keeps title, detail and '
          'labelled retry at ${size.width.toInt()} x ${size.height.toInt()}', (
        tester,
      ) async {
        // The blend values are read, the Black Level ones get no reply.
        fake.rawResponses.addAll({
          for (final q in blackLevelQueries()) q: null,
        });
        await pump(tester, size: size);
        int reads() => fake.sentRaw.length;
        final loaded = reads();
        await tapTab(tester, 'Black Level');

        final card = tester.getRect(find.byKey(edgeBlendControlsCardKey));
        expect(find.text('No reply'), findsOneWidget);
        expect(
          find.text('The Black Level values could not be read'),
          findsOneWidget,
        );
        final retry = find.widgetWithText(FilledButton, 'Retry');
        expect(retry, findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsNothing);
        final button = tester.getRect(retry);
        expect(card.contains(button.center), isTrue);

        // The tab's first read is one round; a click adds exactly one more.
        final round = reads() - loaded;
        expect(round, greaterThan(0));
        await tester.tap(retry, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(reads() - loaded, 2 * round);
      });
    }
  });

  group('keyboard focus in the scrolling card at 800 x 600', () {
    Finder card() => find.byKey(edgeBlendControlsCardKey);

    testWidgets('Tab onto the last edge switch leaves its ring clear of the '
        'fade', (tester) async {
      await pump(tester, size: _small);
      final last = find.byType(AppSwitch).last;
      expect(await tabTo(tester, last), isTrue);
      expectClearOfBottomFade(tester, switchRing(tester, last), inside: card());
    });

    testWidgets('Tab onto the last black level checkbox leaves its ring clear '
        'of the fade', (tester) async {
      await pump(tester, size: _small);
      await tapTab(tester, 'Black Level');
      final last = find.byType(AppCheckbox).last;
      expect(await tabTo(tester, last), isTrue);
      final ring = tester.getRect(
        find.descendant(of: last, matching: find.byType(FocusRing)).first,
      );
      expectClearOfBottomFade(tester, ring, inside: card());
    });

    testWidgets('Tab wrapping to the Upper edge switch scrolls it into view', (
      tester,
    ) async {
      await pump(tester, size: _small);
      final first = find.byType(AppSwitch).first;
      final last = find.byType(AppSwitch).last;
      expect(await tabTo(tester, last), isTrue);
      expect(await tabTo(tester, first), isTrue, reason: 'the wrap');
      expectInView(
        switchRing(tester, first),
        bodyViewport(tester, inside: card()),
      );
      // And Shift+Tab back down to the last one scrolls it clear again.
      expect(await tabTo(tester, last, shift: true), isTrue);
      expectClearOfBottomFade(tester, switchRing(tester, last), inside: card());
    });

    testWidgets('Tab goes through the card as one group', (tester) async {
      await pump(tester, size: _small);
      final switches = find.byType(AppSwitch);
      final count = switches.evaluate().length;
      final seen = <int>[];
      for (var i = 0; i < 80; i++) {
        await tabOnce(tester);
        for (var s = 0; s < count; s++) {
          if (hasFocusInside(tester, switches.at(s))) seen.add(s);
        }
      }
      // The card's controls come one after the other, in order, each round.
      final round = [for (var s = 0; s < count; s++) s];
      expect(seen.take(count).toList(), round);
    });
  });

  testWidgets('the Black Level tab pill is there before the tab opens', (
    tester,
  ) async {
    fake.rawResponses['QVX:EBMI1'] = 'EBMI1=+00001';
    await pump(tester);
    expect(find.text('2 edges'), findsOneWidget);
    // Read with the first load, so the tab's label doesn't shift later.
    final pill = find.descendant(
      of: find.byKey(edgeBlendTabsKey),
      matching: find.text(BlackLevelMode.blackOnly.pill),
    );
    expect(pill, findsOneWidget);
    final before = tester.getRect(pill);
    await tapTab(tester, 'Black Level');
    expect(tester.getRect(pill), before);
    expect(EdgeBlendMode.on.detail, 'Built-in blend curve');
  });

  for (final pair in [false, true]) {
    testWidgets('the canvas stays put between the tabs, pair: $pair', (
      tester,
    ) async {
      await pump(tester, pair: pair);
      final canvas = find.byType(EdgeBlendCanvas);
      final blend = tester.getRect(canvas);
      final note = tester.getSize(
        find.byKey(const ValueKey('edge-blend-note')),
      );
      await tapTab(tester, 'Black Level');
      expect(tester.getRect(canvas), blend);
      // One line on both tabs.
      expect(
        tester.getSize(find.byKey(const ValueKey('edge-blend-note'))).height,
        note.height,
      );
    });
  }

  testWidgets('no Black Level pill while its mode is unknown', (tester) async {
    await pump(tester);
    for (final m in BlackLevelMode.values) {
      expect(find.text(m.pill), findsNothing);
    }
  });
}
