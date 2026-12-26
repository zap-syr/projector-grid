import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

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

/// Corner Correction with a register the projector did not report: the dialog
/// shows 0 for it. A number that was not read is not changed; the attempt
/// asks for it, and only an explicit reset writes without a read.
/// `GMFI6` is the Upper left corner's H register, `GMFI1` its V register.
void main() {
  useTempConfigDir();

  late _HoldingFake fake;

  setUp(() {
    fake = _HoldingFake();
    fake.rawResponses.addAll({
      'QVX:GMMI0': 'GMMI0=+00010',
      'QID': 'PT-RQ25K',
      'QVX:GMFI1': 'GMFI1=+00050',
      'QVX:GMFI2': 'GMFI2=+00000',
    });
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 20));

  Future<void> pumpDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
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
                    builder: (_) => const GeometryCorrectionDialog(
                      node: ProjectorNode(
                        id: '1',
                        name: 'P',
                        ipAddress: '10.0.0.1',
                        x: 0,
                        y: 0,
                      ),
                    ),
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
    await tester.pumpAndSettle();
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  Finder field(String k) =>
      find.descendant(of: key(k), matching: find.byType(TextField));

  String fieldText(WidgetTester tester, String k) =>
      tester.widget<TextField>(field(k)).controller!.text;

  Finder up(String k) =>
      find.descendant(of: key(k), matching: find.byIcon(Icons.arrow_drop_up));

  Future<void> stepUp(WidgetTester tester, String k) async {
    await tester.tap(up(k), kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String k, String text) async {
    await tester.tap(field(k), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field(k), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> blur(WidgetTester tester) async {
    FocusManager.instance.primaryFocus!.unfocus();
    await settle(tester);
  }

  Future<void> selectUpperLeft(WidgetTester tester) async {
    await tester.tap(key('corner-handle-ul'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await settle(tester);
  }

  Future<void> doubleClick(WidgetTester tester, String k) async {
    await tester.tap(key(k), kind: PointerDeviceKind.mouse);
    await tester.tap(key(k), kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<TestGesture> startDrag(WidgetTester tester, Offset by) async {
    final drag = await tester.startGesture(
      tester.getCenter(key('corner-handle-ul')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(by / 2);
    await drag.moveBy(by / 2);
    await tester.pump();
    return drag;
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentRaw) cmd];

  List<String> writes() => [
    for (final cmd in sent())
      if (cmd.startsWith('VXX:')) cmd,
  ];

  List<String> writesOf(String register) => [
    for (final cmd in writes())
      if (cmd.startsWith('VXX:$register=')) cmd,
  ];

  int asked(String register) =>
      sent().where((cmd) => cmd == 'QVX:$register').length;

  /// The projector holds [value] in [register], from now on.
  void holds(String register, int value) => fake.rawResponses['QVX:$register'] =
      '$register=+${'$value'.padLeft(5, '0')}';

  testWidgets('what got no reply at load is asked once more', (tester) async {
    await pumpDialog(tester);

    expect(asked('GMFI6'), 2);
    expect(asked('GMFI1'), 1);
  });

  testWidgets('nothing is asked twice when the burst got no reply at all', (
    tester,
  ) async {
    fake.rawResponses
      ..remove('QVX:GMFI1')
      ..remove('QVX:GMFI2');
    await pumpDialog(tester);

    expect(asked('GMFI6'), 1);
    expect(asked('GMFI1'), 1);
  });

  testWidgets('the first step of an unread field sends nothing and shows the '
      'real number, the next steps from it', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    await stepUp(tester, 'corner-h-ul');

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '400');

    await stepUp(tester, 'corner-h-ul');
    expect(writes(), ['VXX:GMFI6=+00401', 'VXX:GMFI1=+00050']);
  });

  testWidgets('no reply to the ask: a notice, nothing sent, and the next step '
      'asks again', (tester) async {
    await pumpDialog(tester);
    await stepUp(tester, 'corner-h-ul');

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '0');
    expect(find.text('Failed to send: QVX:GMFI6'), findsOneWidget);

    holds('GMFI6', 30);
    await stepUp(tester, 'corner-h-ul');
    expect(fieldText(tester, 'corner-h-ul'), '30');
    expect(writes(), isEmpty);
  });

  testWidgets('a held arrow asks once and does not step when the read lands '
      'under it', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    fake.hold('QVX:GMFI6');
    final held = await tester.startGesture(
      tester.getCenter(up('corner-h-ul')),
      kind: PointerDeviceKind.mouse,
    );
    var at = 0;
    Future<void> to(int ms) async {
      await tester.pump(Duration(milliseconds: ms - at));
      at = ms;
    }

    for (var ms = 10; ms <= 650; ms += 10) {
      await to(ms);
    }
    // The reply comes at 655 ms, where a repeat would fall at 660 ms.
    Timer(const Duration(milliseconds: 5), fake.release);
    await to(666);
    await to(1500);
    await held.up();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '400');
    expect(asked('GMFI6'), 3);
  });

  testWidgets('a typed 0 is asked for first and sent the second time', (
    tester,
  ) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    await type(tester, 'corner-h-ul', '0');

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '400');

    await type(tester, 'corner-h-ul', '0');
    expect(writes(), ['VXX:GMFI6=+00000', 'VXX:GMFI1=+00050']);
  });

  testWidgets('a text left in an unread field is asked about, not sent', (
    tester,
  ) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    await tester.tap(field('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field('corner-h-ul'), '');
    await blur(tester);

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '400');
  });

  testWidgets('passing through an unread field asks and sends nothing', (
    tester,
  ) async {
    await pumpDialog(tester);
    await tester.tap(field('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await blur(tester);

    expect(writes(), isEmpty);
    expect(asked('GMFI6'), 2);
  });

  testWidgets('an arrow with a typed number in an unread field asks once and '
      'takes the number back', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    await tester.tap(field('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field('corner-h-ul'), '50');
    await tester.pump();
    await stepUp(tester, 'corner-h-ul');

    expect(writes(), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '400');
    expect(asked('GMFI6'), 3);

    await stepUp(tester, 'corner-h-ul');
    expect(writes(), ['VXX:GMFI6=+00401', 'VXX:GMFI1=+00050']);
  });

  testWidgets('what is typed while the read lands stays, and is sent as '
      'typed', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(field('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field('corner-h-ul'), '12');
    await tester.pump();
    fake.release();
    await tester.pump();
    expect(fieldText(tester, 'corner-h-ul'), '12');
    await tester.enterText(field('corner-h-ul'), '1');
    await blur(tester);

    expect(writes(), ['VXX:GMFI6=+00001', 'VXX:GMFI1=+00050']);
  });

  testWidgets('a read V is sent at once while H is being read', (tester) async {
    await pumpDialog(tester);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(up('corner-v-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 200));

    expect(writes(), ['VXX:GMFI1=+00051']);
    fake.release();
    await settle(tester);
  });

  testWidgets('an arrow key along the read axis sends it and asks nothing', (
    tester,
  ) async {
    await pumpDialog(tester);
    await selectUpperLeft(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);

    expect(writes(), ['VXX:GMFI1=+00051']);
    expect(asked('GMFI6'), 2);
  });

  testWidgets('an arrow key along an unread axis asks and leaves it, the next '
      'one moves it', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    await selectUpperLeft(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);

    // The corner's other register goes out as it is, as with any arrow.
    expect(writes(), ['VXX:GMFI1=+00050']);
    expect(fieldText(tester, 'corner-h-ul'), '400');

    fake.sentRaw.clear();
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(writes(), ['VXX:GMFI6=+00401', 'VXX:GMFI1=+00050']);
  });

  testWidgets('an unread axis stands still for the whole drag, also when the '
      'read lands under it', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 30);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();

    final drag = await startDrag(tester, const Offset(24, 24));
    expect(fieldText(tester, 'corner-h-ul'), '0');
    fake.release();
    await tester.pump(const Duration(milliseconds: 50));
    await drag.moveBy(const Offset(20, 0));
    await tester.pump();
    expect(fieldText(tester, 'corner-h-ul'), '30');
    await drag.up();
    await settle(tester);

    // Read by the time of the release, it goes out as the projector has it.
    expect(writesOf('GMFI6'), ['VXX:GMFI6=+00030']);
    expect(writesOf('GMFI1'), [isNot('VXX:GMFI1=+00050')]);
    fake.sentRaw.clear();
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(writesOf('GMFI6'), ['VXX:GMFI6=+00031']);
  });

  testWidgets('a drag along an unread axis asks for it at its end', (
    tester,
  ) async {
    await pumpDialog(tester);
    holds('GMFI6', 30);
    final drag = await startDrag(tester, const Offset(24, 0));
    expect(asked('GMFI6'), 2);
    await drag.up();
    await settle(tester);

    expect(asked('GMFI6'), 3);
    expect(writesOf('GMFI6'), isEmpty);
    expect(fieldText(tester, 'corner-h-ul'), '30');
  });

  testWidgets('double click resets an unread corner without a read, and a '
      'late reply changes nothing', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(key('corner-handle-ul'), kind: PointerDeviceKind.mouse);
    await tester.tap(key('corner-handle-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    fake.release();
    await settle(tester);

    expect(writes(), ['VXX:GMFI6=+00000', 'VXX:GMFI1=+00000']);
    expect(fieldText(tester, 'corner-h-ul'), '0');
    await stepUp(tester, 'corner-h-ul');
    expect(writesOf('GMFI6').last, 'VXX:GMFI6=+00001');
  });

  testWidgets('Reset all sends zeros for unread registers, and a late reply '
      'changes nothing', (tester) async {
    await pumpDialog(tester);
    holds('GMFI6', 400);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(find.text('Reset all'), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    fake.release();
    await settle(tester);

    expect(writes(), hasLength(8));
    expect(writes(), everyElement(endsWith('=+00000')));
    expect(fieldText(tester, 'corner-h-ul'), '0');
  });

  testWidgets('closing while the register is asked for sends nothing', (
    tester,
  ) async {
    await pumpDialog(tester);
    fake.hold('QVX:GMFI6');
    await tester.tap(up('corner-h-ul'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close), kind: PointerDeviceKind.mouse);
    await settle(tester);
    fake.release();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(find.textContaining('Failed to send'), findsNothing);
  });

  testWidgets('with every register read the dialog sends what it always did', (
    tester,
  ) async {
    for (var i = 1; i <= 9; i++) {
      if (i != 5) holds('GMFI$i', 10);
    }
    await pumpDialog(tester);
    fake.sentRaw.clear();

    await stepUp(tester, 'corner-v-ul');
    await type(tester, 'corner-h-ul', '5');
    final drag = await startDrag(tester, const Offset(24, 24));
    await drag.up();
    await settle(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await doubleClick(tester, 'corner-handle-ul');
    await tester.tap(find.text('Reset all'), kind: PointerDeviceKind.mouse);
    await settle(tester);

    expect(sent(), [
      'VXX:GMFI6=+00010',
      'VXX:GMFI1=+00011',
      'VXX:GMFI6=+00005',
      'VXX:GMFI1=+00011',
      'VXX:GMFI6=+00157',
      'VXX:GMFI1=+00163',
      'VXX:GMFI6=+00158',
      'VXX:GMFI1=+00163',
      'VXX:GMFI6=+00158',
      'VXX:GMFI1=+00164',
      'VXX:GMFI6=+00000',
      'VXX:GMFI1=+00000',
      for (final i in [1, 2, 3, 4, 6, 7, 8, 9]) 'VXX:GMFI$i=+00000',
    ]);
  });
}
