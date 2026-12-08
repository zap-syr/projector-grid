// The Mixed slider's range band (q_mr A to L, UI-R-159): a band from the
// lowest to the highest level with a dot at each end instead of a tick per
// projector, and a keyboard focus ring 4 px wider on each side.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/multi_brightness.dart';
import 'package:projector_grid/features/workspace/domain/operating_mode.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/brightness_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  const ringKey = ValueKey('mixed-slider-focus-ring');
  const elsewhere = ValueKey('elsewhere');

  final committed = <double>[];

  setUp(committed.clear);

  Future<void> pumpSlider(
    WidgetTester tester, {
    ThemeData? theme,
    LevelSpread? mixed = const LevelSpread(60.5, 77.1, [60.5, 77.1]),
    double? cap,
    bool locked = false,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                PercentSlider(
                  icon: Icons.wb_sunny_outlined,
                  title: 'Light output',
                  subtitle: 'Brightness',
                  value: mixed?.min ?? 70,
                  cap: cap,
                  locked: locked,
                  onCommit: committed.add,
                  mixed: mixed,
                  onShift: (_) {},
                  valueSlotWidth: 100,
                ),
                const SizedBox(
                  key: elsewhere,
                  width: 80,
                  height: 24,
                  child: ColoredBox(color: Colors.transparent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// What the slider draws, on its own canvas, in the slider's own
  /// coordinates (0, 0 is the left end of the track box).
  TestRecordingCanvas paintOf(WidgetTester tester, [int index = 0]) {
    final canvas = TestRecordingCanvas();
    tester
        .renderObject(find.byType(Slider).at(index))
        // ignore: invalid_use_of_protected_member
        .paint(TestRecordingPaintingContext(canvas), Offset.zero);
    return canvas;
  }

  Iterable<Invocation> calls(TestRecordingCanvas canvas, Symbol name) => canvas
      .invocations
      .map((i) => i.invocation)
      .where((i) => i.memberName == name);

  /// The band: the one rounded rect that is 10 px high (the track is 6).
  List<RRect> bands(TestRecordingCanvas canvas) => [
    for (final i in calls(canvas, #drawRRect))
      if ((i.positionalArguments[0] as RRect).height == 10)
        i.positionalArguments[0] as RRect,
  ];

  /// The circles drawn, without the slider's own empty overlay (radius 0
  /// while the slider is not pressed).
  List<(Offset, double, Paint)> circles(TestRecordingCanvas canvas) => [
    for (final i in calls(canvas, #drawCircle))
      if ((i.positionalArguments[1] as double) > 0)
        (
          i.positionalArguments[0] as Offset,
          i.positionalArguments[1] as double,
          i.positionalArguments[2] as Paint,
        ),
  ];

  /// Where the slider puts the thumb for [fraction] of 8 to 100% on a track
  /// [width] wide: half the 6 px track height in from each end.
  double xOf(double fraction, double width) => fraction * (width - 6) + 3;

  double fractionOf(double percent) => (percent - 8) / 92;

  Color cardOf(WidgetTester tester) =>
      DialogSurfaces.of(tester.element(find.byType(PercentSlider))).card;

  group('the band and the end dots', () {
    testWidgets('mixed slider draws one band and two end dots, no ticks', (
      tester,
    ) async {
      await pumpSlider(tester);
      final width = tester.getSize(find.byType(Slider)).width;
      final canvas = paintOf(tester);

      final band = bands(canvas).single;
      final low = xOf(fractionOf(60.5), width);
      final high = xOf(fractionOf(77.1), width);
      expect(band.left, closeTo(low, 0.01));
      expect(band.right, closeTo(high, 0.01));
      // 10 px over the 6 px track: 2 px proud each side, fully rounded ends.
      expect(band.height, 10);
      expect(band.tlRadius, const Radius.circular(5));
      expect(band.brRadius, const Radius.circular(5));
      final track = bands(canvas).single.center.dy;
      expect(track, 16);

      // Two dots: a 6 px ring in the card colour under a 4 px primary core.
      final dots = circles(canvas);
      expect(dots, hasLength(4));
      final primary = AppTheme.darkTheme.colorScheme.primary;
      for (final x in [low, high]) {
        final at = dots.where((d) => (d.$1.dx - x).abs() < 0.01).toList();
        expect(at.map((d) => d.$2), [6, 4]);
        expect(at.every((d) => d.$1.dy == 16), isTrue);
        expect(at[0].$3.color.toARGB32(), cardOf(tester).toARGB32());
        expect(at[1].$3.color.toARGB32(), primary.toARGB32());
      }

      // No tick per projector: no lines at all (no cap, so no hatching).
      expect(calls(canvas, #drawLine), isEmpty);
      // And no thumb.
      expect(dots.where((d) => d.$2 == 9), isEmpty);
    });

    for (final (theme, blend) in [
      (AppTheme.darkTheme, 0.40),
      (AppTheme.lightTheme, 0.50),
    ]) {
      testWidgets('band colour is primary blended onto the card at '
          '${(blend * 100).round()}% ${theme.brightness.name}', (tester) async {
        await pumpSlider(tester, theme: theme);
        final card = cardOf(tester);
        final primary = theme.colorScheme.primary;
        final band = calls(
          paintOf(tester),
          #drawRRect,
        ).where((i) => (i.positionalArguments[0] as RRect).height == 10).single;
        final paint = band.positionalArguments[1] as Paint;
        // Opaque: one even tone over track and card.
        expect(paint.color.a, 1);
        // Within one 8-bit step a channel: a half-way blend of two colours
        // may land on either side of .5.
        final want = Color.lerp(card, primary, blend)!;
        expect(
          (paint.color.r * 255 - want.r * 255).abs(),
          lessThanOrEqualTo(1),
        );
        expect(
          (paint.color.g * 255 - want.g * 255).abs(),
          lessThanOrEqualTo(1),
        );
        expect(
          (paint.color.b * 255 - want.b * 255).abs(),
          lessThanOrEqualTo(1),
        );
        // And it is the blend, not the primary or the card themselves.
        expect(paint.color.toARGB32(), isNot(primary.toARGB32()));
        expect(paint.color.toARGB32(), isNot(card.toARGB32()));
      });
    }

    testWidgets('one distinct level shows the normal thumb, no band', (
      tester,
    ) async {
      // Within the tolerance LevelSpread.mixed is false and the dialog passes
      // no spread at all: a plain slider with its thumb.
      await pumpSlider(tester, mixed: null);
      final canvas = paintOf(tester);
      expect(bands(canvas), isEmpty);
      expect(circles(canvas).where((d) => d.$2 == 9), isNotEmpty);
      expect(circles(canvas).where((d) => d.$2 == 6 || d.$2 == 4), isEmpty);
      expect(const LevelSpread(70, 70.04, [70, 70.04]).mixed, isFalse);
    });

    testWidgets('close levels 70.0 and 70.4 draw two dots without a minimum '
        'band length', (tester) async {
      await pumpSlider(tester, mixed: const LevelSpread(70, 70.4, [70, 70.4]));
      final width = tester.getSize(find.byType(Slider)).width;
      final canvas = paintOf(tester);
      final low = xOf(fractionOf(70), width);
      final high = xOf(fractionOf(70.4), width);
      // Drawn as they fall: a few px apart, far less than a dot's 12, so the
      // two dots merge into one bead; the band is as long as the gap.
      expect(high - low, lessThan(3));
      final band = bands(canvas).single;
      expect(band.left, closeTo(low, 0.01));
      expect(band.right, closeTo(high, 0.01));
      expect(band.width, closeTo(high - low, 0.01));
      final dots = circles(canvas);
      expect(dots.map((d) => d.$2), [6, 4, 6, 4]);
      expect(dots[0].$1.dx, closeTo(low, 0.01));
      expect(dots[2].$1.dx, closeTo(high, 0.01));
    });

    testWidgets('press collapses band and dots into the thumb in one frame '
        'and release sends one value', (tester) async {
      await pumpSlider(tester);
      expect(find.text('Mixed'), findsOneWidget);
      expect(bands(paintOf(tester)), hasLength(1));
      expect(committed, isEmpty);

      final rect = tester.getRect(find.byType(Slider));
      final gesture = await tester.startGesture(
        rect.center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 150));
      // One pump: the band and the dots are gone, the thumb is there and the
      // value slot reads the dragged value, not Mixed.
      final pressed = paintOf(tester);
      expect(bands(pressed), isEmpty);
      expect(circles(pressed).where((d) => d.$2 == 6 || d.$2 == 4), isEmpty);
      expect(circles(pressed).where((d) => d.$2 == 9), isNotEmpty);
      expect(find.text('Mixed'), findsNothing);
      expect(committed, isEmpty);

      await gesture.up();
      await tester.pump();
      // One value, to every projector.
      expect(committed, hasLength(1));
    });

    testWidgets('a cap keeps its hatching and the band and dots stay', (
      tester,
    ) async {
      await pumpSlider(
        tester,
        mixed: const LevelSpread(40, 60, [40, 60]),
        cap: 80,
      );
      final canvas = paintOf(tester);
      expect(bands(canvas), hasLength(1));
      expect(circles(canvas).map((d) => d.$2), [6, 4, 6, 4]);
      // The hatch lines past the cap and the cap's own tick.
      expect(calls(canvas, #drawLine).length, greaterThan(2));
    });
  });

  group('Max light output in Mixed', () {
    late FakeProtocolService fake;
    late ProviderContainer container;

    setUp(() {
      fake = FakeProtocolService();
      container = ProviderContainer(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
    });

    testWidgets('uses the same band and dots', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final (n, max) in [(1, 700), (2, 900)]) {
        fake.rawResponsesByIp['192.168.0.$n'] = {
          'QVX:OPEI1': 'OPEI1=${OperatingMode.user1.protocolValue}',
          'QVX:LOPI2': 'LOPI2=+00500',
          'QVX:LOPI3': 'LOPI3=+${max.toString().padLeft(5, '0')}',
        };
      }
      final nodes = [
        for (final n in [1, 2])
          ProjectorNode(
            id: 'n$n',
            name: 'PT-RZ34K',
            ipAddress: '192.168.0.$n',
            x: 0,
            y: 0,
            connectionStatus: ConnectionStatus.connected,
            powerStatus: PowerStatus.on,
          ),
      ];
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => MultiBrightnessDialog(nodes: nodes),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      for (var t = 0; t < 600; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Light output is not Mixed (both at 50.0%); Max light output is.
      expect(find.text('Mixed'), findsOneWidget);
      expect(find.text('70.0 to 90.0%'), findsOneWidget);
      final canvas = paintOf(tester, 1);
      final band = bands(canvas).single;
      expect(band.height, 10);
      expect(circles(canvas).map((d) => d.$2), [6, 4, 6, 4]);
      expect(calls(canvas, #drawLine), isEmpty);
      // The light slider has its thumb, as one level.
      expect(bands(paintOf(tester, 0)), isEmpty);
    });
  });

  group('the focus ring (UI-R-159)', () {
    Future<void> tabToSlider(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus != null &&
            focus.findAncestorWidgetOfExactType<Slider>() != null) {
          return;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      fail('the slider never got the focus');
    }

    /// The ring's stroke on its own canvas, as the rect of its outer edge
    /// in the slider's coordinates, or null while it paints nothing.
    Rect? ringOuter(WidgetTester tester) {
      final ring = find.byKey(ringKey);
      if (shownFocusRing(tester, ring) == null) return null;
      final paint = find
          .descendant(of: ring, matching: find.byType(CustomPaint))
          .first;
      final canvas = TestRecordingCanvas();
      tester
          .widget<CustomPaint>(paint)
          .foregroundPainter!
          .paint(canvas, tester.getSize(ring));
      final draw = calls(canvas, #drawRRect).single;
      // The stroke is centred on the path: its outer edge is 1 px further.
      return (draw.positionalArguments[0] as RRect).outerRect.inflate(1);
    }

    testWidgets('mixed slider focus ring is 4 px wider on each side and '
        'keeps its height', (tester) async {
      await pumpSlider(tester);
      final track = tester.getSize(find.byType(Slider));
      expect(ringOuter(tester), isNull);
      await tabToSlider(tester);
      final outer = ringOuter(tester)!;
      expect(outer.left, -4);
      expect(outer.right, track.width + 4);
      expect(outer.width, track.width + 8);
      expect(outer.height, 32);
      expect(outer.top, 0);
      // The shared look otherwise: 2 px primary, radius 8, inside its box.
      final ring = tester.widget<FocusRing>(find.byKey(ringKey));
      expect(ring.radius, 8);
      expect(ring.outside, isFalse);
      expect(ring.distance, 0);

      // Painted over the slider: nothing is laid out differently.
      final box = tester.getRect(find.byKey(ringKey));
      expect(box.width, track.width);
      expect(box.height, 32);

      // 8 px clear of the - / + buttons (12 px gap, 4 px taken).
      final buttons = tester.widgetList(find.byType(StepButton)).toList();
      expect(buttons, hasLength(2));
      final minus = tester.getRect(find.byType(StepButton).first);
      final plus = tester.getRect(find.byType(StepButton).last);
      expect(box.left - 4 - minus.right, 8);
      expect(plus.left - (box.right + 4), 8);
    });

    testWidgets('the ring is hidden after a mouse click until a key', (
      tester,
    ) async {
      await pumpSlider(tester);
      await tabToSlider(tester);
      expect(ringOuter(tester), isNotNull);
      await tester.tap(find.byKey(elsewhere), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(ringOuter(tester), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      expect(ringOuter(tester), isNotNull);
    });

    testWidgets('values at 8 and 100 keep the dots inside the ring', (
      tester,
    ) async {
      await pumpSlider(tester, mixed: const LevelSpread(8, 100, [8, 100]));
      await tabToSlider(tester);
      final outer = ringOuter(tester)!;
      // The stroke's inner edge.
      final inner = outer.deflate(2);
      final dots = circles(paintOf(tester));
      expect(dots, hasLength(4));
      for (final d in dots) {
        final (centre, radius, _) = d;
        final box = Rect.fromCircle(center: centre, radius: radius);
        // The 4 px primary core sits clear of the line, with a gap; the 6 px
        // card-colour halo is within the ring's outer edge.
        if (radius == 4) {
          expect(inner.left < box.left && box.right < inner.right, isTrue);
        } else {
          expect(outer.left < box.left && box.right < outer.right, isTrue);
        }
        expect(inner.top < box.top && box.bottom < inner.bottom, isTrue);
      }
      // And the first and last dots really are at 3 px and width - 3.
      final width = tester.getSize(find.byType(Slider)).width;
      expect(dots.first.$1.dx, 3);
      expect(dots.last.$1.dx, width - 3);
    });
  });
}
