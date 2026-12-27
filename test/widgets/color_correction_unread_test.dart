import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// Answers every write with an echo, holds the queries of [held].
class _Fake extends FakeProtocolService {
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
    final reply = await super.sendRawCommand(ip, port, login, password, cmd);
    return reply ?? (cmd.startsWith('Q') ? null : cmd);
  }
}

/// A Color Matching triple the projector did not report is shown as the
/// default (or an older read). Its channels are not changed: the try to change
/// one asks for the triple. `QMR` is the red triple of 3 colors, `C7CS0` of 7.
void main() {
  useTempConfigDir();

  late _Fake fake;

  setUp(() {
    fake = _Fake();
    fake.rawResponses.addAll({
      'QVX:CMAI0': 'CMAI0=+00001',
      'QTE': 'ER401',
      // The red triple (QMR) is left unanswered.
      'QMG': '0000,2048,0000',
      'QMB': '0000,0000,2048',
      'QHR': '128',
      'QHG': '128',
      'QHB': '128',
      'QOR': '128',
      'QOG': '128',
      'QOB': '128',
      for (var i = 0; i < 7; i++) 'QVX:C7CS$i': 'C7CS$i=1000,1000,1000',
    });
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 20));

  // Past the debounce of typed and stepped values.
  Future<void> pastDebounce(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
  }

  Future<void> pumpDialog(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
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
                    builder: (_) => const ColorCorrectionDialog(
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
    await settle(tester);
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentRaw) cmd];

  List<String> writes() => [
    for (final cmd in sent())
      if (!cmd.startsWith('Q')) cmd,
  ];

  /// The writes of a triple, without the method switches.
  List<String> triples() => [
    for (final cmd in writes())
      if (!cmd.startsWith('VXX:CMAI0')) cmd,
  ];

  int asked(String query) => sent().where((cmd) => cmd == query).length;

  Finder row(int channel) => find.byKey(ValueKey('color-channel-$channel'));

  Finder field(int channel) =>
      find.descendant(of: row(channel), matching: find.byType(TextField));

  Finder up(int channel) => find.descendant(
    of: row(channel),
    matching: find.byIcon(Icons.arrow_drop_up),
  );

  Finder slider(int channel) =>
      find.descendant(of: row(channel), matching: find.byType(Slider));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<void> stepUp(WidgetTester tester, int channel) async {
    await tap(tester, up(channel));
    await pastDebounce(tester);
  }

  Future<void> type(WidgetTester tester, int channel, String value) async {
    await tester.tap(field(channel), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field(channel), value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  Future<void> method(WidgetTester tester, String label) =>
      tap(tester, find.text(label).first);

  testWidgets('what got no reply at load is asked once more', (tester) async {
    fake.replyQueue['QMR'] = [null, '1500,0100,0200'];
    await pumpDialog(tester);

    expect(asked('QMR'), 2);
    expect(asked('QMG'), 1);
    expect(find.text('1500, 100, 200'), findsOneWidget);
  });

  testWidgets('nothing is asked twice when every reply arrived', (
    tester,
  ) async {
    fake.rawResponses['QMR'] = '2048,0000,0000';
    await pumpDialog(tester);

    expect(asked('QMR'), 1);
    expect(asked('QMG'), 1);
  });

  testWidgets('nothing is asked twice when the burst got no reply at all', (
    tester,
  ) async {
    fake.rawResponses.removeWhere(
      (cmd, _) => cmd != 'QVX:CMAI0' && cmd != 'QTE',
    );
    await pumpDialog(tester);

    expect(asked('QMR'), 1);
    expect(asked('QMG'), 1);
    expect(asked('QHR'), 1);
  });

  testWidgets('the first step of an unread channel sends nothing and shows the '
      'real triple, the next one steps from it', (tester) async {
    await pumpDialog(tester);
    fake.rawResponses['QMR'] = '1500,0100,0200';
    fake.sentRaw.clear();
    await stepUp(tester, 1);

    expect(writes(), isEmpty);
    expect(find.text('1500, 100, 200'), findsOneWidget);

    await stepUp(tester, 1);
    expect(writes(), ['VMR:1500,0101,0200']);
  });

  testWidgets('a typed value on an unread channel is asked for first', (
    tester,
  ) async {
    await pumpDialog(tester);
    fake.rawResponses['QMR'] = '1500,0100,0200';
    fake.sentRaw.clear();
    await type(tester, 1, '50');
    await pastDebounce(tester);

    expect(writes(), isEmpty);
    expect(find.text('1500, 100, 200'), findsOneWidget);

    await type(tester, 1, '50');
    await pastDebounce(tester);
    expect(writes(), ['VMR:1500,0050,0200']);
  });

  testWidgets('a change that got a notice does not come back after a method '
      'switch', (tester) async {
    await pumpDialog(tester);
    fake.sentRaw.clear();
    await type(tester, 0, '100');
    await pastDebounce(tester);

    expect(writes(), isEmpty);
    expect(find.text('Failed to send: QMR'), findsOneWidget);

    fake.rawResponses['QMR'] = '1500,0100,0200';
    await method(tester, '7 colors');
    await method(tester, '3 colors');
    await pastDebounce(tester);

    expect(triples(), isEmpty);
    expect(find.text('1500, 100, 200'), findsOneWidget);
  });

  testWidgets('a held arrow asks once and writes nothing', (tester) async {
    await pumpDialog(tester);
    fake.rawResponses['QMR'] = '1500,0100,0200';
    fake.sentRaw.clear();
    final held = await tester.startGesture(
      tester.getCenter(up(1)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(seconds: 1));
    await held.up();
    await pastDebounce(tester);

    expect(sent(), ['QMR']);
  });

  testWidgets(
    'a slider asks when it is let go and sends from the next one on',
    (tester) async {
      await pumpDialog(tester);
      fake.rawResponses['QMR'] = '1500,0100,0200';
      fake.sentRaw.clear();
      await tap(tester, slider(2));

      expect(sent(), ['QMR']);

      await tap(tester, slider(2));
      expect(writes().single, startsWith('VMR:1500,0100,'));
      expect(writes().single, isNot('VMR:1500,0100,0200'));
    },
  );

  testWidgets('after a method switch a press waits for the switch read, which '
      'is the ask', (tester) async {
    fake.rawResponses['QMR'] = '1500,0100,0200';
    await pumpDialog(tester);
    fake.sentRaw.clear();
    fake.hold('QVX:C7CS0');
    await method(tester, '7 colors');
    await tap(tester, up(0));
    await pastDebounce(tester);

    expect(triples(), isEmpty);

    fake.release();
    await pastDebounce(tester);
    expect(asked('QVX:C7CS0'), 1);
    await stepUp(tester, 0);
    expect(triples(), ['VXX:C7CS0=1001,1000,1000']);
  });

  testWidgets('a switch read without a reply gives no notice, the next press '
      'asks', (tester) async {
    fake.rawResponses['QMR'] = '1500,0100,0200';
    fake.rawResponses.remove('QVX:C7CS0');
    await pumpDialog(tester);
    fake.sentRaw.clear();
    await method(tester, '7 colors');

    expect(find.textContaining('Failed to send'), findsNothing);
    final before = asked('QVX:C7CS0');

    fake.rawResponses['QVX:C7CS0'] = 'C7CS0=1500,0100,0200';
    await stepUp(tester, 0);
    expect(asked('QVX:C7CS0'), before + 1);
    expect(triples(), isEmpty);

    await stepUp(tester, 0);
    expect(triples(), ['VXX:C7CS0=1501,0100,0200']);
  });

  testWidgets(
    'Reset sends without a read, and the read still out does not undo '
    'it',
    (tester) async {
      fake.rawResponses['QMR'] = '1500,0100,0200';
      await pumpDialog(tester);
      await method(tester, '7 colors');
      fake.sentRaw.clear();
      fake.hold('QMR');
      await method(tester, '3 colors');
      await tap(tester, find.byKey(const ValueKey('color-reset')));
      fake.release();
      await pastDebounce(tester);

      expect(triples(), ['VMR:2048,0000,0000']);
      expect(find.text('2048, 0, 0'), findsOneWidget);
      await stepUp(tester, 1);
      expect(triples().last, 'VMR:2048,0001,0000');
    },
  );

  testWidgets('a press still waiting at a method switch goes out', (
    tester,
  ) async {
    fake.rawResponses['QMR'] = '1500,0100,0200';
    await pumpDialog(tester);
    fake.sentRaw.clear();
    await type(tester, 1, '50');
    await method(tester, '7 colors');
    await pastDebounce(tester);

    expect(triples(), ['VMR:1500,0050,0200']);
  });

  testWidgets('a press still waiting at close goes out', (tester) async {
    fake.rawResponses['QMR'] = '1500,0100,0200';
    await pumpDialog(tester);
    fake.sentRaw.clear();
    await type(tester, 1, '50');
    await tap(tester, find.byIcon(Icons.close));

    expect(writes(), ['VMR:1500,0050,0200']);
  });

  testWidgets('closing while a triple is asked for sends nothing', (
    tester,
  ) async {
    await pumpDialog(tester);
    fake.sentRaw.clear();
    fake.hold('QMR');
    await tester.tap(up(1), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tap(tester, find.byIcon(Icons.close));
    fake.release();
    await pastDebounce(tester);

    expect(writes(), isEmpty);
    expect(find.textContaining('Failed to send'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with every triple read the dialog sends what it always did', (
    tester,
  ) async {
    fake.rawResponses['QMR'] = '1500,0100,0200';
    await pumpDialog(tester);
    fake.sentRaw.clear();

    await stepUp(tester, 1);
    await type(tester, 0, '1600');
    await pastDebounce(tester);
    await tap(tester, slider(2));
    await tap(tester, find.byKey(const ValueKey('color-reset')));
    await method(tester, '7 colors');
    await stepUp(tester, 0);
    await method(tester, '3 colors');

    const whiteBalance = ['QHR', 'QHG', 'QHB', 'QOR', 'QOG', 'QOB'];
    expect(sent(), [
      'VMR:1500,0101,0200',
      'VMR:1600,0101,0200',
      'VMR:1600,0101,1024',
      'VMR:2048,0000,0000',
      'VXX:CMAI0=+00002',
      for (var i = 0; i < 7; i++) 'QVX:C7CS$i',
      ...whiteBalance,
      'VXX:C7CS0=1001,1000,1000',
      'VXX:CMAI0=+00001',
      'QMR',
      'QMG',
      'QMB',
      ...whiteBalance,
    ]);
  });
}
