import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_checkbox.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/sleek_stepper_input.dart';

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

/// The Black Level tab with a level the projector did not report: it shows 0.
/// The first try to change it only asks for it; from the answer on it works as
/// any other. `EBBS0` is the upper overlapped level, `QJI` the non-overlapped
/// area; `EBBS3` is A's right level, `EBBS2` B's left one.
void main() {
  useTempConfigDir();

  late _HoldingFake fake;

  setUp(() {
    fake = _HoldingFake();
    fake.rawResponses.addAll({
      'QID': 'PT-RQ25K',
      'QVX:EDBI0': 'EDBI0=+00001',
      'QGL': '1',
      'QGR': '1',
      'QVX:ELWI0': 'ELWI0=+00192',
      'QVX:ERWI0': 'ERWI0=+00192',
      'QJO': '005,005,005,005',
    });
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 20));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<void> tapTab(WidgetTester tester, String label) => tap(
    tester,
    find.descendant(
      of: find.byKey(edgeBlendTabsKey),
      matching: find.text(label),
    ),
  );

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
    await tapTab(tester, 'Black Level');
    fake.sentRaw.clear();
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentRaw) cmd];

  List<String> writes() => [
    for (final cmd in sent())
      if (cmd.startsWith('V')) cmd,
  ];

  int asked(String query) => sent().where((cmd) => cmd == query).length;

  /// Both unread levels answer 60 in every channel from now on.
  void answers() => fake.rawResponses.addAll({
    'QVX:EBBS0': 'EBBS0=060,060,060,060',
    'QJI': '060,060,060,060',
  });

  Finder upperR() => find.byKey(const ValueKey('level-upper-r'));

  String upperText(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: upperR(), matching: find.byType(EditableText)),
      )
      .controller
      .text;

  Future<void> arrow(WidgetTester tester, IconData icon) =>
      tap(tester, find.descendant(of: upperR(), matching: find.byIcon(icon)));

  Future<void> type(WidgetTester tester, String text) async {
    final field = find.descendant(
      of: upperR(),
      matching: find.byType(EditableText),
    );
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  /// The R field of the non-overlapped area.
  String areaText(WidgetTester tester) => tester
      .widget<SleekStepperInput>(
        find
            .descendant(
              of: find.byType(RgbLevelGroup).first,
              matching: find.byType(SleekStepperInput),
            )
            .first,
      )
      .initialValue;

  Future<void> clickAreaSlider(WidgetTester tester, double at) async {
    final r = tester.getRect(find.byType(Slider).first);
    await tester.tapAt(
      Offset(r.left + r.width * at, r.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
  }

  Finder upperCheck() => find.descendant(
    of: find.byKey(const ValueKey('level-row-upper')),
    matching: find.byType(AppCheckbox),
  );

  testWidgets('the first press sends nothing and shows the real number, the '
      'second steps from it', (tester) async {
    await pump(tester);
    answers();
    await arrow(tester, Icons.arrow_drop_up);

    expect(writes(), isEmpty);
    expect(upperText(tester), '60');

    await arrow(tester, Icons.arrow_drop_up);
    expect(writes(), ['VXX:EBBS0=000,061,060,060']);
  });

  testWidgets('a down arrow at the shown 0 writes nothing', (tester) async {
    await pump(tester);
    answers();
    await arrow(tester, Icons.arrow_drop_down);

    expect(writes(), isEmpty);
    expect(upperText(tester), '60');
  });

  testWidgets('emptying the field and leaving it writes nothing', (
    tester,
  ) async {
    await pump(tester);
    answers();
    final field = find.descendant(
      of: upperR(),
      matching: find.byType(EditableText),
    );
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(field, '');
    FocusManager.instance.primaryFocus!.unfocus();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(upperText(tester), '60');
  });

  testWidgets('a typed 0 is asked for first and sent the second time', (
    tester,
  ) async {
    await pump(tester);
    answers();
    await type(tester, '0');

    expect(writes(), isEmpty);
    expect(upperText(tester), '60');

    await type(tester, '0');
    expect(writes(), ['VXX:EBBS0=000,000,060,060']);
  });

  testWidgets('a held arrow asks once and writes nothing', (tester) async {
    await pump(tester);
    answers();
    final held = await tester.startGesture(
      tester.getCenter(
        find.descendant(
          of: upperR(),
          matching: find.byIcon(Icons.arrow_drop_up),
        ),
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(seconds: 1));
    await held.up();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(asked('QVX:EBBS0'), 1);
    expect(upperText(tester), '60');
  });

  testWidgets(
    'a slider asks when it is let go and sends from the next one on',
    (tester) async {
      await pump(tester);
      answers();
      await clickAreaSlider(tester, 0.8);

      expect(writes(), isEmpty);
      expect(asked('QJI'), 1);
      expect(areaText(tester), '60');

      await clickAreaSlider(tester, 0.8);
      expect(writes().single, matches(RegExp(r'^VJI:000,\d{3},060,060$')));
    },
  );

  testWidgets('a dragged slider stays put and asks only at the release', (
    tester,
  ) async {
    await pump(tester);
    answers();
    final r = tester.getRect(find.byType(Slider).first);
    final drag = await tester.startGesture(
      Offset(r.left + r.width * 0.2, r.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(Offset(r.width * 0.3, 0));
    await drag.moveBy(Offset(r.width * 0.3, 0));
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider).first).value, 0);
    expect(sent(), isEmpty);
    await drag.up();
    await settle(tester);

    expect(sent(), ['QJI', 'QVX:EBII1']);
  });

  testWidgets('no reply to the ask: a notice and nothing sent', (tester) async {
    await pump(tester);
    await arrow(tester, Icons.arrow_drop_up);

    expect(writes(), isEmpty);
    expect(upperText(tester), '0');
    expect(find.text('Failed to send: QVX:EBBS0'), findsOneWidget);
  });

  testWidgets('the Interlocked box of an unread level asks and keeps flag and '
      'tuple', (tester) async {
    await pump(tester);
    answers();
    await tap(tester, upperCheck());

    expect(writes(), isEmpty);
    expect(upperText(tester), '60');

    await tap(tester, upperCheck());
    expect(writes(), ['VXX:EBII3=+00001']);
  });

  testWidgets('closing while a level is asked for sends nothing', (
    tester,
  ) async {
    await pump(tester);
    answers();
    fake.hold('QVX:EBBS0');
    await tester.tap(
      find.descendant(of: upperR(), matching: find.byIcon(Icons.arrow_drop_up)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await tap(tester, find.byIcon(Icons.close));
    fake.release();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(find.textContaining('Failed to send'), findsNothing);
  });

  group('Link turned on', () {
    Future<void> relink(WidgetTester tester) async {
      await tapTab(tester, 'Edge Blending');
      await tap(tester, find.text('Linked with B Left'));
      fake.sentRaw.clear();
      await tap(tester, find.text('Link with B Left'));
    }

    Future<void> pumpPair(WidgetTester tester) async {
      fake.rawResponsesByIp[_a.ipAddress] = {'QVX:EBBS3': null};
      fake.rawResponsesByIp[_b.ipAddress] = {'QVX:EBBS2': '000,010,010,010'};
      await pump(tester, pair: true);
    }

    void aAnswers() =>
        fake.rawResponsesByIp[_a.ipAddress] = {'QVX:EBBS3': '000,020,030,040'};

    List<String> levelWrites() => [
      for (final cmd in writes())
        if (cmd.startsWith('VXX:EBBS2=')) cmd,
    ];

    testWidgets('asks for an unread source level and copies it when it has '
        'come', (tester) async {
      await pumpPair(tester);
      aAnswers();
      await relink(tester);

      expect(asked('QVX:EBBS3'), 1);
      expect(levelWrites(), ['VXX:EBBS2=000,020,030,040']);
    });

    testWidgets('asks once when the read gets no reply', (tester) async {
      await pumpPair(tester);
      await relink(tester);
      expect(asked('QVX:EBBS3'), 1);
      // Something else that makes the side report a change.
      await tapTab(tester, 'Black Level');
      await tap(tester, find.text(BlackLevelMode.blackOnly.label));

      expect(asked('QVX:EBBS3'), 1);
      expect(levelWrites(), isEmpty);
    });

    testWidgets('and off again before the read lands copies nothing', (
      tester,
    ) async {
      await pumpPair(tester);
      aAnswers();
      fake.hold('QVX:EBBS3');
      await relink(tester);
      await tap(tester, find.text('Linked with B Left'));
      fake.release();
      await settle(tester);

      expect(levelWrites(), isEmpty);
    });
  });

  testWidgets('with every level read the tab sends what it always did', (
    tester,
  ) async {
    for (final slot in LevelSlot.values) {
      fake.rawResponses[slot.query] = slot.query.startsWith('QVX:')
          ? '${slot.query.substring(4)}=000,010,010,010'
          : '000,010,010,010';
    }
    await pump(tester);

    await arrow(tester, Icons.arrow_drop_up);
    await type(tester, '30');
    await tap(tester, upperCheck());
    await clickAreaSlider(tester, 0.5);

    expect(sent(), [
      'VXX:EBBS0=000,011,010,010',
      'VXX:EBBS0=000,030,010,010',
      'VXX:EBII3=+00001',
      'VXX:EBBS0=030,030,030,030',
      'VJI:000,128,010,010',
    ]);
  });
}
