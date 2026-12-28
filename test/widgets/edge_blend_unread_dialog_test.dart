import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_canvas.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';

import '../helpers/blend_replies.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _a = ProjectorNode(
  id: 'a',
  name: 'P1',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);
const _b = ProjectorNode(
  id: 'b',
  name: 'P2',
  ipAddress: '10.0.0.2',
  x: 200,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);

/// Holds every query of [held] until [release].
class _HoldingFake extends FakeProtocolService {
  String? held;
  Completer<void>? _gate;

  /// Call inside the test body, so the completer is in its fake-async zone.
  void hold(String cmd) {
    held = cmd;
    _gate = Completer<void>();
  }

  void release() {
    held = null;
    _gate?.complete();
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final gate = _gate;
    if (cmd == held && gate != null) await gate.future;
    return super.sendRawCommand(ip, port, login, password, cmd);
  }
}

/// Edge Blending with a number the projector did not report: it shows 0, and
/// the first try to change it only asks for it. `QEL` is the Left Start.
void main() {
  useTempConfigDir();

  late _HoldingFake fake;

  setUp(() {
    fake = _HoldingFake();
    fake.rawResponses.addAll({
      ...zeroBlendReplies(),
      'QID': 'PT-RQ35K',
      'QVX:EDBI0': 'EDBI0=+00001',
      'QGL': '1',
      'QGR': '1',
      'QVX:ELWI0': 'ELWI0=+00192',
      'QVX:ERWI0': 'ERWI0=+00192',
    });
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 20));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<void> pump(WidgetTester tester, {bool pair = false}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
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
    await tap(tester, find.text('open'));
    fake.sentRaw.clear();
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentRaw) cmd];

  List<String> writes() => [
    for (final cmd in sent())
      if (cmd.startsWith('V')) cmd,
  ];

  int asked(String query) => sent().where((cmd) => cmd == query).length;

  /// The Left Start is not reported while loading.
  void unreadStart() => fake.rawResponses.remove('QEL');

  /// And answers 60 from now on.
  void answers() => fake.rawResponses['QEL'] = '60';

  Finder row(String name) => find.byKey(ValueKey(name));

  Finder slider(String name) =>
      find.descendant(of: row(name), matching: find.byType(Slider));

  double shown(WidgetTester tester, String name) =>
      tester.widget<Slider>(slider(name)).value;

  Future<void> arrow(WidgetTester tester, String name, IconData icon) =>
      tap(tester, find.descendant(of: row(name), matching: find.byIcon(icon)));

  /// The middle of the handle [units] in from the Left edge of the canvas.
  Offset leftHandle(WidgetTester tester, int units) {
    final canvas = tester.getRect(find.byType(EdgeBlendCanvas));
    // The raster of the RQ35K in the canvas and its margins.
    final scale = min((canvas.width - 112) / 3840, (canvas.height - 32) / 2400);
    return Offset(
      canvas.center.dx - 1920 * scale + units * scale,
      canvas.center.dy,
    );
  }

  group('an unread Start', () {
    testWidgets('the first press of its arrow sends nothing and shows the real '
        'number, the second steps from it', (tester) async {
      unreadStart();
      await pump(tester);
      answers();
      await arrow(tester, 'edge-left-start', Icons.arrow_drop_up);

      expect(writes(), isEmpty);
      expect(shown(tester, 'edge-left-start'), 60);

      await arrow(tester, 'edge-left-start', Icons.arrow_drop_up);
      expect(writes(), ['VEL:0061']);
    });

    testWidgets('a slider drag begun on it stands still, also when the read '
        'lands meanwhile', (tester) async {
      unreadStart();
      await pump(tester);
      answers();
      fake.hold('QEL');
      final r = tester.getRect(slider('edge-left-start'));
      // Asked for by the first try.
      await tester.tapAt(
        Offset(r.left + r.width * 0.2, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 500));
      final drag = await tester.startGesture(
        Offset(r.left + r.width * 0.2, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(Offset(r.width * 0.2, 0));
      fake.release();
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(Offset(r.width * 0.2, 0));
      await tester.pump(const Duration(milliseconds: 20));
      expect(shown(tester, 'edge-left-start'), 60);
      await drag.up();
      await settle(tester);

      expect(writes(), isEmpty);
      expect(asked('QEL'), 1);
      expect(shown(tester, 'edge-left-start'), 60);

      // The next drag is as any other.
      await tester.tapAt(
        Offset(r.left + r.width * 0.2, r.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
      expect(writes().single, startsWith('VEL:'));
    });

    testWidgets('an arrow key held on its slider stands still, also when the '
        'read lands meanwhile', (tester) async {
      unreadStart();
      await pump(tester);
      answers();
      fake.hold('QEL');
      Focus.of(
        tester.element(
          find.descendant(
            of: slider('edge-left-start'),
            matching: find.byWidgetPredicate(
              (w) => '${w.runtimeType}' == '_SliderRenderObjectWidget',
            ),
          ),
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      fake.release();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);

      expect(writes(), isEmpty);
      expect(shown(tester, 'edge-left-start'), 60);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect(writes(), ['VEL:0061']);
    });

    testWidgets('a handle drag begun on it stands still, also when the read '
        'lands meanwhile', (tester) async {
      unreadStart();
      await pump(tester);
      answers();
      fake.hold('QEL');
      final from = leftHandle(tester, 0);
      // Asked for by the first try.
      final first = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await first.moveBy(const Offset(30, 0));
      await first.up();
      await tester.pump(const Duration(milliseconds: 500));
      final drag = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(30, 0));
      fake.release();
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(const Offset(30, 0));
      await tester.pump(const Duration(milliseconds: 20));
      expect(shown(tester, 'edge-left-start'), 60);
      await drag.up();
      await settle(tester);

      expect(writes(), isEmpty);
      expect(asked('QEL'), 1);
      expect(shown(tester, 'edge-left-start'), 60);
    });

    testWidgets('an arrow key held on the canvas asks once and sends nothing, '
        'also when the read lands meanwhile', (tester) async {
      unreadStart();
      await pump(tester);
      answers();
      fake.hold('QEL');
      await tester.tapAt(leftHandle(tester, 0), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 600));
      fake.release();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);

      expect(writes(), isEmpty);
      expect(asked('QEL'), 1);
      expect(shown(tester, 'edge-left-start'), 60);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect(writes(), ['VEL:0061']);
    });

    testWidgets('no reply to the ask: a notice and nothing sent', (
      tester,
    ) async {
      unreadStart();
      await pump(tester);
      await arrow(tester, 'edge-left-start', Icons.arrow_drop_up);

      expect(writes(), isEmpty);
      expect(shown(tester, 'edge-left-start'), 0);
      expect(find.text('Failed to send: QEL'), findsOneWidget);
    });

    testWidgets('Reset all writes its 0', (tester) async {
      unreadStart();
      fake.rawResponses['VEL:0000'] = 'VEL:0000';
      await pump(tester);
      await tap(tester, find.byKey(const ValueKey('edge-blend-reset')));

      expect(writes(), contains('VEL:0000'));
      expect(asked('QEL'), 0);
    });
  });

  testWidgets('an unread border width asks first', (tester) async {
    fake.rawResponses.remove('QJL');
    // One black level reply, so the tab has something to show.
    fake.rawResponses['QJO'] = '005,005,005,005';
    await pump(tester);
    await tap(
      tester,
      find.descendant(
        of: find.byKey(edgeBlendTabsKey),
        matching: find.text('Black Level'),
      ),
    );
    fake.sentRaw.clear();
    fake.rawResponses['QJL'] = '40';
    await arrow(tester, 'border-width-left', Icons.arrow_drop_up);

    expect(writes(), isEmpty);
    expect(asked('QJL'), 1);

    await arrow(tester, 'border-width-left', Icons.arrow_drop_up);
    expect(writes(), ['VJL:0041']);
  });

  group('Link turned on with an unread source Width', () {
    Future<void> relink(WidgetTester tester) async {
      await tap(tester, find.text('Linked with B Left'));
      fake.sentRaw.clear();
      await tap(tester, find.text('Link with B Left'));
    }

    Future<void> pumpPair(WidgetTester tester) async {
      fake.rawResponsesByIp[_a.ipAddress] = {'QVX:ERWI0': null};
      await pump(tester, pair: true);
    }

    void aAnswers() =>
        fake.rawResponsesByIp[_a.ipAddress] = {'QVX:ERWI0': 'ERWI0=+00020'};

    List<String> widthWrites() => [
      for (final cmd in writes())
        if (cmd.startsWith('VXX:ELWI0=')) cmd,
    ];

    testWidgets('asks for it and copies it when it has come', (tester) async {
      await pumpPair(tester);
      aAnswers();
      await relink(tester);

      expect(asked('QVX:ERWI0'), 1);
      expect(widthWrites(), ['VXX:ELWI0=+00020']);
    });

    testWidgets('copies nothing without a reply', (tester) async {
      await pumpPair(tester);
      await relink(tester);

      expect(asked('QVX:ERWI0'), 1);
      expect(widthWrites(), isEmpty);
    });

    testWidgets('and off again before the read lands copies nothing', (
      tester,
    ) async {
      await pumpPair(tester);
      aAnswers();
      fake.hold('QVX:ERWI0');
      await relink(tester);
      await tap(tester, find.text('Linked with B Left'));
      fake.release();
      await settle(tester);

      expect(widthWrites(), isEmpty);
    });
  });

  testWidgets('with every value read the dialog sends what it always did', (
    tester,
  ) async {
    await pump(tester);
    await arrow(tester, 'edge-left-start', Icons.arrow_drop_up);
    await arrow(tester, 'edge-left-width', Icons.arrow_drop_up);

    expect(sent(), ['VEL:0001', 'VXX:ELWI0=+00193']);
  });
}
