// UI round 2 of multi-select Brightness Control (UI-R-133 to UI-R-144, and
// UI-R-145 through the shared scroll body): each test failed on `9828aa6`
// and holds now.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/skeleton.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

/// Holds every answer until [gate] completes (the dialog stays in its
/// loading state), and can drop the writes to some projectors.
class _GateFake extends FakeProtocolService {
  Completer<void>? gate;
  final Set<String> failWrites = {};

  /// Projectors whose reads get no answer.
  final Set<String> failReads = {};

  Future<bool> _drop(String ip, String cmd) async {
    await gate?.future;
    return (cmd.startsWith('VXX:') && failWrites.contains(ip)) ||
        (cmd.startsWith('QVX:') && failReads.contains(ip));
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (await _drop(ip, cmd)) return null;
    return super.sendRawCommand(ip, port, login, password, cmd);
  }

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (await _drop(ip, cmd)) return null;
    return super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    );
  }
}

String ip(int n) => '192.168.0.$n';

ProjectorNode pn(
  int n, {
  String name = 'PT-RZ34K',
  String? address,
  ConnectionStatus connection = ConnectionStatus.connected,
  PowerStatus power = PowerStatus.on,
}) => ProjectorNode(
  id: 'n$n',
  name: name,
  ipAddress: address ?? ip(n),
  x: 0,
  y: 0,
  connectionStatus: connection,
  powerStatus: power,
);

String lopi(int tenths) => '+${tenths.toString().padLeft(5, '0')}';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late _GateFake fake;
  late ProviderContainer container;

  setUp(() {
    fake = _GateFake();
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
  });

  void seed(
    String address, {
    String mode = '+00000',
    int light = 500,
    int max = 1000,
  }) {
    fake.rawResponsesByIp[address] = {
      'QVX:OPEI1': 'OPEI1=$mode',
      'QVX:LOPI2': 'LOPI2=${lopi(light)}',
      'QVX:LOPI3': 'LOPI3=${lopi(max)}',
    };
  }

  Future<void> pumpFor(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openDialog(
    WidgetTester tester,
    Widget dialog, {
    Size size = const Size(1600, 1000),
    ThemeData? theme,
    int wait = 600,
    bool ownScope = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    // A dialog with a projector in its title bar starts the workspace's
    // polling: its timers end with the tree only in a scope of its own.
    await tester.pumpWidget(
      ownScope
          ? ProviderScope(
              // The root scope of the test app, not a nested one.
              // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
              overrides: [protocolServiceProvider.overrideWithValue(fake)],
              child: app,
            )
          : UncontrolledProviderScope(container: container, child: app),
    );
    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await pumpFor(tester, wait);
  }

  Future<void> openMulti(
    WidgetTester tester,
    List<ProjectorNode> nodes, {
    Size size = const Size(1600, 1000),
    int wait = 600,
  }) => openDialog(
    tester,
    MultiBrightnessDialog(nodes: nodes),
    size: size,
    wait: wait,
  );

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  List<Rect> cardRects(WidgetTester tester) => [
    for (final w in tester.widgetList(find.byType(DialogCard)))
      tester.getRect(find.byWidget(w)),
  ];

  Rect dialogRect(WidgetTester tester) => tester.getRect(
    find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first,
  );

  String footerText(WidgetTester tester) => tester
      .widget<Text>(
        find
            .descendant(
              of: find.byType(DialogFooter),
              matching: find.byType(Text),
            )
            .first,
      )
      .data!;

  group('UI-R-133 the skeleton has the filled cards\' heights', () {
    testWidgets('several projectors: no card moves when the reads end', (
      tester,
    ) async {
      for (var i = 1; i <= 3; i++) {
        seed(ip(i));
      }
      fake.gate = Completer<void>();
      await openMulti(tester, [pn(1), pn(2), pn(3)]);
      expect(find.byType(Skeleton), findsWidgets);
      final loading = cardRects(tester);
      final frame = dialogRect(tester);
      fake.gate!.complete();
      await pumpFor(tester, 600);
      expect(find.byType(Skeleton), findsNothing);
      expect(loading, hasLength(4));
      expect(cardRects(tester), loading);
      expect(dialogRect(tester), frame);
    });

    testWidgets('one projector: the frame keeps its height', (tester) async {
      seed('10.0.0.1');
      fake.gate = Completer<void>();
      await openDialog(
        tester,
        const BrightnessControlDialog(
          node: ProjectorNode(
            id: '1',
            name: 'P',
            ipAddress: '10.0.0.1',
            x: 0,
            y: 0,
          ),
        ),
        ownScope: true,
      );
      expect(find.byType(Skeleton), findsWidgets);
      final loading = cardRects(tester);
      final frame = dialogRect(tester);
      fake.gate!.complete();
      await pumpFor(tester, 600);
      expect(find.byType(Skeleton), findsNothing);
      expect(loading, hasLength(3));
      expect(cardRects(tester), loading);
      expect(dialogRect(tester), frame);
    });
  });

  bool sliderFocused() {
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        context.findAncestorWidgetOfExactType<Slider>() != null;
  }

  Future<void> tabToSlider(WidgetTester tester) async {
    for (var i = 0; i < 20 && !sliderFocused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(sliderFocused(), isTrue);
  }

  group('UI-R-134 the Mixed slider shows keyboard focus', () {
    // The Light output card's: the first slider in the dialog.
    Finder ring() =>
        find.byKey(const ValueKey('mixed-slider-focus-ring')).first;

    FocusRing? shown(WidgetTester tester) => shownFocusRing(tester, ring());

    testWidgets('a ring around the track by keyboard, none after a click', (
      tester,
    ) async {
      seed(ip(1), light: 500);
      seed(ip(2), light: 620);
      await openMulti(tester, [pn(1), pn(2)]);
      expect(find.text('Mixed'), findsWidgets);
      // Not focused yet: the ring is there but draws nothing.
      expect(shown(tester), isNull);
      await tabToSlider(tester);
      expect(
        FocusManager.instance.highlightMode,
        FocusHighlightMode.traditional,
      );
      // Inside the track area, 2 px, radius 8, as before the shared ring.
      final look = shown(tester)!;
      expect(look.radius, 8);
      expect(look.outside, isFalse);
      expect(look.distance, 0);
      expect(FocusRing.width, 2);
      // Around the track, not around the whole card.
      final slider = tester.getRect(find.byType(Slider).first);
      final box = tester.getRect(ring());
      expect(box.contains(slider.center), isTrue);
      expect(box.width, lessThan(slider.width + 8));
      expect(box.height, lessThan(48));

      // Touch highlights (a click that is not a key press): the focus stays,
      // the ring goes, and it is back with the next key.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pump();
      expect(sliderFocused(), isTrue);
      expect(shown(tester), isNull);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pump();
      expect(shown(tester), isNotNull);
    });

    testWidgets('a mouse press on the track ends Mixed, so no ring', (
      tester,
    ) async {
      seed(ip(1), light: 500);
      seed(ip(2), light: 620);
      await openMulti(tester, [pn(1), pn(2)]);
      await tabToSlider(tester);
      expect(shown(tester), isNotNull);
      final r = tester.getRect(find.byType(Slider).first);
      await tester.tapAt(
        Offset(r.left + 16 + (r.width - 32) * 0.5, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await pumpFor(tester, 600);
      expect(find.text('Mixed'), findsNothing);
      expect(shown(tester), isNull);
    });
  });

  group('UI-R-136 nothing can be set', () {
    testWidgets('the footer does not say changes are sent', (tester) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [
        pn(1, connection: ConnectionStatus.offline),
        pn(2, power: PowerStatus.standby),
      ]);
      expect(footerText(tester), isNot(contains('sent')));
      expect(
        footerText(tester),
        'Nothing to send, all are offline or in standby',
      );
    });

    testWidgets('and still says it when something can be set', (tester) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [
        pn(1),
        pn(2, connection: ConnectionStatus.offline),
      ]);
      expect(
        footerText(tester),
        'Changes are sent to the projectors right away',
      );
    });
  });

  group('UI-R-137 the scroll body shows its thumb at rest', () {
    bool thumbPainted(WidgetTester tester) {
      final render = tester.renderObject<RenderCustomPaint>(
        find
            .descendant(
              of: find.byType(AppScrollbar),
              matching: find.byType(CustomPaint),
            )
            .first,
      );
      final painter = render.foregroundPainter! as ScrollbarPainter;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, render.size);
      return canvas.invocations.any(
        (i) =>
            i.invocation.memberName == #drawRect ||
            i.invocation.memberName == #drawRRect,
      );
    }

    Future<void> pumpBody(WidgetTester tester, double contentHeight) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: DialogScrollBody(child: SizedBox(height: contentHeight)),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('content larger than the viewport: the thumb is there', (
      tester,
    ) async {
      await pumpBody(tester, 600);
      expect(
        tester.widget<AppScrollbar>(find.byType(AppScrollbar)).thumbVisibility,
        true,
      );
      expect(thumbPainted(tester), isTrue);
    });

    testWidgets('content that fits: nothing is drawn', (tester) async {
      await pumpBody(tester, 100);
      expect(
        tester.widget<AppScrollbar>(find.byType(AppScrollbar)).thumbVisibility,
        isNot(true),
      );
      expect(thumbPainted(tester), isFalse);
    });

    testWidgets('the thumb goes when the content shrinks to fit', (
      tester,
    ) async {
      await pumpBody(tester, 600);
      await pumpBody(tester, 100);
      expect(thumbPainted(tester), isFalse);
    });

    testWidgets('Brightness Control at 800 x 600: the thumb at rest', (
      tester,
    ) async {
      seed(ip(1), light: 500);
      seed(ip(2), light: 620);
      await openMulti(tester, [pn(1), pn(2)], size: const Size(800, 600));
      expect(thumbPainted(tester), isTrue);
    });

    testWidgets('Brightness Control at 1600 x 1000: none, all fits', (
      tester,
    ) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [pn(1), pn(2)]);
      expect(thumbPainted(tester), isFalse);
    });
  });

  group('the list', () {
    List<ProjectorNode> twenty() => [for (var i = 1; i <= 20; i++) pn(i)];

    Future<void> openList(
      WidgetTester tester,
      List<ProjectorNode> nodes, {
      Size size = const Size(1600, 1000),
    }) async {
      await openMulti(tester, nodes, size: size);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await pumpFor(tester, 300);
    }

    testWidgets('UI-R-138 opens with 20 px above the card', (tester) async {
      for (var i = 1; i <= 20; i++) {
        seed(ip(i));
      }
      await openList(tester, twenty());
      final body = tester.getRect(find.byType(SingleChildScrollView).first);
      final card = tester.getRect(find.byType(ProjectorsCard));
      expect(card.top - body.top, closeTo(20, 1));
    });

    testWidgets('UI-R-138 a short list stops at the end of the scroll', (
      tester,
    ) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [pn(1), pn(2)], size: const Size(800, 600));
      await tester.ensureVisible(find.byTooltip('Show the projector list'));
      await pumpFor(tester, 600);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await pumpFor(tester, 300);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      // The card cannot go 20 px down from the top here: the scroll ends.
      expect(position.pixels, position.maxScrollExtent);
      final body = tester.getRect(find.byType(SingleChildScrollView).first);
      final card = tester.getRect(find.byType(ProjectorsCard));
      expect(card.top, greaterThanOrEqualTo(body.top + 20 - 0.5));
      expect(card.bottom, lessThanOrEqualTo(body.bottom - 20 + 0.5));
    });

    testWidgets('UI-R-139 the worst case cells are not cut at 560 px', (
      tester,
    ) async {
      seed('192.168.100.200');
      seed(ip(2));
      await openList(tester, [
        pn(1, name: 'PT-RQ25KE', address: '192.168.100.200'),
        pn(2, power: PowerStatus.standby),
      ]);
      RenderParagraph paragraph(Finder f) =>
          tester.renderObject<RenderParagraph>(f);
      expect(
        paragraph(find.textContaining('PT-RQ25KE', findRichText: true))
            .didExceedMaxLines,
        isFalse,
      );
      expect(
        find.textContaining('192.168.100.200', findRichText: true),
        findsWidgets,
      );
      expect(
        paragraph(find.text('Skipped (in standby)')).didExceedMaxLines,
        isFalse,
      );
      // The header and the Mode cell still fit their columns.
      expect(
        paragraph(find.text('Light output').last).didExceedMaxLines,
        isFalse,
      );
      expect(
        paragraph(
          find.descendant(
            of: find.byType(ProjectorsCard),
            matching: find.text('Normal'),
          ),
        ).didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets('UI-R-140 values read as in the app\'s other lists', (
      tester,
    ) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [pn(1), pn(2)]);
      fake.failWrites.add(ip(2));
      final track = tester.getRect(find.byType(Slider).first);
      await tester.tapAt(
        Offset(track.left + 16 + (track.width - 32) * 0.5, track.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await pumpFor(tester, 800);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await pumpFor(tester, 300);

      final cs = AppTheme.darkTheme.colorScheme;
      final scope = find.byType(ProjectorsCard);
      Text cell(String text, {int at = 0}) => tester.widget<Text>(
        find.descendant(of: scope, matching: find.text(text)).at(at),
      );
      // Mode: the list's body size, secondary (it only tells rows apart).
      final mode = cell('Normal');
      expect(mode.style!.fontSize, 14);
      expect(mode.style!.color, cs.onSurfaceVariant);
      // Light output: the value acted on, primary, tabular.
      final lights = tester
          .widgetList<Text>(
            find.descendant(
              of: scope,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Text &&
                    w.data != null &&
                    RegExp(r'^\d+\.\d%$').hasMatch(w.data!),
              ),
            ),
          )
          .toList();
      expect(lights, hasLength(2));
      // The failed row is listed first and shows the value it still holds,
      // in secondary.
      expect(lights.first.style!.color, cs.onSurfaceVariant);
      expect(lights.last.style!.color, cs.onSurface);
      for (final l in lights) {
        expect(l.style!.fontSize, 14);
        expect(
          l.style!.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
      }
    });
  });

  group('UI-R-142 a corner count never covers the icon', () {
    Future<void> pumpTiles(WidgetTester tester, int count) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 480,
                child: ModeTileRow<int>(
                  height: 60,
                  selected: null,
                  onSelected: (_) {},
                  tiles: [
                    for (var i = 0; i < 6; i++)
                      ModeTileData(
                        value: i,
                        icon: Icons.person_outline,
                        label: 'Mode $i',
                        gapBefore: i == 3,
                        partialCount: i == 0 ? count : null,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final (count, shown) in [(12, '12'), (99, '99'), (108, '99+')]) {
      testWidgets('$count reads $shown, clear of the icon', (tester) async {
        await pumpTiles(tester, count);
        expect(find.text(shown), findsOneWidget);
        final pill = tester.getRect(
          find
              .ancestor(of: find.text(shown), matching: find.byType(Container))
              .first,
        );
        final tile = tester.getRect(find.byType(ModeTile).first);
        final icon = tester.getRect(find.byIcon(Icons.person_outline).first);
        expect(tile.contains(pill.topLeft), isTrue);
        expect(tile.contains(pill.bottomRight), isTrue);
        // The icon's glyph sits about 3 px inside its 20 px box.
        expect(
          pill.overlaps(icon.deflate(3)),
          isFalse,
          reason: 'pill $pill over icon $icon',
        );
      });
    }
  });

  group('UI-R-144 the footer is the shared note', () {
    testWidgets('the dialog uses SentRightAwayNote for every line', (
      tester,
    ) async {
      seed(ip(1));
      seed(ip(2));
      fake.gate = Completer<void>();
      await openMulti(tester, [pn(1), pn(2)]);
      // While reading: the spinner state of the shared note.
      expect(find.byType(SentRightAwayNote), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      fake.gate!.complete();
      await pumpFor(tester, 600);
      expect(find.byType(SentRightAwayNote), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
    });
  });

  // QA-133: a Result cell sits at the dialog's right edge; its tooltip is
  // centred on it, so it must wrap rather than run past the dialog.
  group('QA-133 the list tooltips stay inside the dialog', () {
    Future<void> hover(WidgetTester tester, Finder f) async {
      // The mouse is already on the screen from the earlier presses.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(f));
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> openFailing(WidgetTester tester) async {
      seed(ip(1));
      seed(ip(2));
      seed(ip(3), mode: '+00000');
      fake.failReads.add(ip(2));
      await openMulti(tester, [
        pn(1),
        pn(2, connection: ConnectionStatus.unauthorized),
        pn(3, name: 'PT-RQ25KE', address: '192.168.100.200'),
      ]);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await pumpFor(tester, 600);
    }

    void insideDialog(WidgetTester tester) {
      final bubble = tester.getRect(find.byType(TooltipBubble));
      final dialog = dialogRect(tester);
      expect(bubble.left, greaterThanOrEqualTo(dialog.left));
      expect(bubble.right, lessThanOrEqualTo(dialog.right));
    }

    testWidgets('the Wrong login tooltip', (tester) async {
      await openFailing(tester);
      await hover(tester, find.text('Wrong login'));
      expect(find.byType(TooltipBubble), findsOneWidget);
      insideDialog(tester);
    });

    testWidgets('a refusal tooltip', (tester) async {
      seed(ip(1));
      seed(ip(2));
      await openMulti(tester, [pn(1), pn(2)]);
      fake.failWrites.add(ip(2));
      final r = tester.getRect(find.byType(Slider).first);
      await tester.tapAt(
        Offset(r.left + 16 + (r.width - 32) * 0.5, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await pumpFor(tester, 800);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await pumpFor(tester, 600);
      await hover(tester, find.textContaining('Failed, '));
      expect(find.byType(TooltipBubble), findsOneWidget);
      insideDialog(tester);
    });

    testWidgets('the first column', (tester) async {
      await openFailing(tester);
      await hover(tester, find.textContaining('PT-RQ25KE', findRichText: true));
      // Not cut at this width: no tooltip is needed, and none sticks out.
      if (find.byType(TooltipBubble).evaluate().isNotEmpty) {
        insideDialog(tester);
      }
    });
  });

  // QA-132: a key on a Mixed slider shifts each unit from its own value, as
  // the - / + buttons do; only a pointer press sets one absolute value.
  group('QA-132 keys on a Mixed slider shift each unit', () {
    List<String> writesTo(String address) => [
      for (final (i, cmd) in fake.sentRaw)
        if (i == address && cmd.startsWith('VXX:')) cmd,
    ];

    Future<void> openMixed(
      WidgetTester tester, {
      int a = 500,
      int b = 600,
    }) async {
      seed(ip(1), light: a);
      seed(ip(2), light: b);
      await openMulti(tester, [pn(1), pn(2)]);
      expect(find.text('Mixed'), findsOneWidget);
      await tabToSlider(tester);
    }

    testWidgets('Right sends 50.1 and 60.1, not one value for both', (
      tester,
    ) async {
      await openMixed(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), ['VXX:LOPI2=+00501']);
      expect(writesTo(ip(2)), ['VXX:LOPI2=+00601']);
      // Still Mixed: nothing made them equal.
      expect(find.text('Mixed'), findsOneWidget);
    });

    testWidgets('Up and Down are Right and Left', (tester) async {
      await openMixed(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await pumpFor(tester, 800);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), ['VXX:LOPI2=+00501', 'VXX:LOPI2=+00499']);
      expect(writesTo(ip(2)), ['VXX:LOPI2=+00601', 'VXX:LOPI2=+00599']);
    });

    testWidgets('Left clamps each unit at the minimum', (tester) async {
      await openMixed(tester, a: 80, b: 100);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), isEmpty, reason: 'already at 8.0%');
      expect(writesTo(ip(2)), ['VXX:LOPI2=+00099']);
    });

    testWidgets('a held Right shifts with the debounce: one write each', (
      tester,
    ) async {
      await openMixed(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      expect(writesTo(ip(1)), isEmpty, reason: 'still inside the debounce');
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), ['VXX:LOPI2=+00505']);
      expect(writesTo(ip(2)), ['VXX:LOPI2=+00605']);
    });

    testWidgets('Page Up, Page Down, Home and End do nothing', (tester) async {
      await openMixed(tester);
      for (final key in [
        LogicalKeyboardKey.pageUp,
        LogicalKeyboardKey.pageDown,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), isEmpty);
      expect(writesTo(ip(2)), isEmpty);
      expect(find.text('Mixed'), findsOneWidget);
    });

    testWidgets('a slider that is not Mixed keeps its keys', (tester) async {
      seed(ip(1), light: 500);
      seed(ip(2), light: 500);
      await openMulti(tester, [pn(1), pn(2)]);
      await tabToSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), ['VXX:LOPI2=+00501']);
      expect(writesTo(ip(2)), ['VXX:LOPI2=+00501']);
    });

    testWidgets('a press on the track still sets one value for all', (
      tester,
    ) async {
      await openMixed(tester);
      final r = tester.getRect(find.byType(Slider).first);
      await tester.tapAt(
        Offset(r.left + 16 + (r.width - 32) * 0.5, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await pumpFor(tester, 800);
      final first = writesTo(ip(1)).single;
      expect(writesTo(ip(2)).single, first);
      expect(find.text('Mixed'), findsNothing);
    });

    testWidgets('Max light output, when Mixed, shifts each ceiling', (
      tester,
    ) async {
      seed(ip(1), mode: '+00101', light: 500, max: 800);
      seed(ip(2), mode: '+00101', light: 500, max: 900);
      await openMulti(tester, [pn(1), pn(2)]);
      final max = tester.getRect(find.byType(Slider).at(1));
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (sliderFocused() &&
            max.contains(FocusManager.instance.primaryFocus!.rect.center)) {
          break;
        }
      }
      expect(
        max.contains(FocusManager.instance.primaryFocus!.rect.center),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await pumpFor(tester, 800);
      expect(writesTo(ip(1)), ['VXX:LOPI3=+00801']);
      expect(writesTo(ip(2)), ['VXX:LOPI3=+00901']);
    });
  });
}
