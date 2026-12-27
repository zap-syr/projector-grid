import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/labeled_slider_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/throw_ratio_field.dart';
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

/// What a projector holds in every register of Keystone and Curved.
const _values = {
  'QVX:GMKS0': 'GMKS0=+02.4',
  'QVX:GMKI4': 'GMKI4=+00010',
  'QVX:GMKI7': 'GMKI7=+00005',
  'QVX:GMKS8': 'GMKS8=+10.0',
  'QVX:GMKS9': 'GMKS9=+2.0',
  'QVX:GMCS0': 'GMCS0=+03.0',
  'QVX:GMCI2': 'GMCI2=+00010',
  'QVX:GMCI3': 'GMCI3=+00020',
  'QVX:GMCI6': 'GMCI6=+00005',
  'QVX:GMCI7': 'GMCI7=-00010',
  'QVX:GMCS8': 'GMCS8=+4.0',
  'QVX:GMCS9': 'GMCS9=-2.0',
  'QVX:GMCIA': 'GMCIA=+00000',
};

const _keystone = '+00001';
const _curved = '+00002';
const _corner = '+00010';

/// Keystone and Curved Correction with a number the projector did not report:
/// it shows a default, and the first try to change it only asks for it. Also
/// what Geometry does when the model is not reported.
void main() {
  useTempConfigDir();

  late _HoldingFake fake;

  setUp(() {
    fake = _HoldingFake();
    fake.rawResponses.addAll({
      ..._values,
      'QID': 'PT-RQ25K',
      for (final i in [1, 2, 3, 4, 6, 7, 8, 9]) 'QVX:GMFI$i': 'GMFI$i=+00000',
    });
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 20));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  Future<void> pump(
    WidgetTester tester, {
    String mode = _keystone,
    String name = 'P',
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    fake.rawResponses['QVX:GMMI0'] = 'GMMI0=$mode';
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
                    builder: (_) => GeometryCorrectionDialog(
                      node: ProjectorNode(
                        id: '1',
                        name: name,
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
    await tap(tester, find.text('open'));
    fake.sentRaw.clear();
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentRaw) cmd];

  List<String> writes() => [
    for (final cmd in sent())
      if (cmd.startsWith('VXX:')) cmd,
  ];

  int asked(String query) => sent().where((cmd) => cmd == query).length;

  /// The [key] register is not reported while loading.
  void unread(String key) => fake.rawResponses.remove('QVX:$key');

  /// And is from now on.
  void answers(String key) =>
      fake.rawResponses['QVX:$key'] = _values['QVX:$key'];

  /// The slider rows of the controls card, from the top.
  Finder row(int i) => find.byType(LabeledSliderRow).at(i);

  Finder slider(int i) =>
      find.descendant(of: row(i), matching: find.byType(Slider));

  double shown(WidgetTester tester, int i) =>
      tester.widget<Slider>(slider(i)).value;

  Future<void> stepUp(WidgetTester tester, int i) => tap(
    tester,
    find.descendant(of: row(i), matching: find.byIcon(Icons.arrow_drop_up)),
  );

  final ratio = find.descendant(
    of: find.byType(ThrowRatioField),
    matching: find.byType(TextField),
  );

  String ratioText(WidgetTester tester) =>
      tester.widget<TextField>(ratio).controller!.text;

  Future<void> typeRatio(WidgetTester tester, String text) async {
    await tester.tap(ratio, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.enterText(ratio, text);
    await tester.pump();
  }

  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    FocusManager.instance.primaryFocus!.unfocus();
    await settle(tester);
  }

  // Register, mode, slider row, shown when unread, after the read, after a
  // step up, the write of that step.
  for (final (key, mode, at, blank, read, next, write) in [
    ('GMKS8', _keystone, 0, 0.0, 10.0, 10.2, 'VXX:GMKS8=+10.2'),
    ('GMKS9', _keystone, 1, 0.0, 2.0, 2.2, 'VXX:GMKS9=+2.2'),
    ('GMKI4', _keystone, 2, 0.0, 10.0, 11.0, 'VXX:GMKI4=+00011'),
    ('GMKI7', _keystone, 3, 0.0, 5.0, 6.0, 'VXX:GMKI7=+00006'),
    ('GMCI3', _curved, 0, 0.0, 20.0, 21.0, 'VXX:GMCI3=+00021'),
    ('GMCI7', _curved, 1, 0.0, -10.0, -9.0, 'VXX:GMCI7=-00009'),
    ('GMCS8', _curved, 2, 0.0, 4.0, 4.2, 'VXX:GMCS8=+4.2'),
    ('GMCS9', _curved, 3, 0.0, -2.0, -1.8, 'VXX:GMCS9=-1.8'),
    ('GMCI2', _curved, 4, 0.0, 10.0, 11.0, 'VXX:GMCI2=+00011'),
    ('GMCI6', _curved, 5, 0.0, 5.0, 6.0, 'VXX:GMCI6=+00006'),
  ]) {
    testWidgets('an unread $key: the first step only shows the real number', (
      tester,
    ) async {
      unread(key);
      await pump(tester, mode: mode);
      expect(shown(tester, at), blank);
      answers(key);
      await stepUp(tester, at);

      expect(writes(), isEmpty);
      expect(asked('QVX:$key'), 1);
      expect(shown(tester, at), read);

      await stepUp(tester, at);
      expect(shown(tester, at), closeTo(next, 1e-9));
      expect(writes(), [write]);
    });
  }

  testWidgets('a slider drag begun on an unread number stands still, also when '
      'the read lands meanwhile', (tester) async {
    unread('GMKS8');
    await pump(tester);
    answers('GMKS8');
    fake.hold('QVX:GMKS8');
    final r = tester.getRect(slider(0));
    // Asked for by the first try.
    await tester.tapAt(r.center, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    final drag = await tester.startGesture(
      r.center,
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(Offset(r.width * 0.2, 0));
    fake.release();
    await tester.pump(const Duration(milliseconds: 20));
    await drag.moveBy(Offset(r.width * 0.1, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await drag.up();
    await settle(tester);

    expect(writes(), isEmpty);
    expect(shown(tester, 0), 10);
  });

  testWidgets('no reply to the ask: a notice and nothing sent', (tester) async {
    unread('GMKS8');
    await pump(tester);
    await stepUp(tester, 0);

    expect(writes(), isEmpty);
    expect(find.text('Failed to send: QVX:GMKS8'), findsOneWidget);
  });

  for (final (mode, key, write) in [
    (_keystone, 'GMKS8', 'VXX:GMKS8=+0.0'),
    (_keystone, 'GMKI4', 'VXX:GMKI4=+00000'),
    (_curved, 'GMCI3', 'VXX:GMCI3=+00000'),
    (_curved, 'GMCS9', 'VXX:GMCS9=+0.0'),
  ]) {
    testWidgets('Reset writes an unread $key, and its read landing late does '
        'not undo it', (tester) async {
      unread(key);
      await pump(tester, mode: mode);
      answers(key);
      fake.hold('QVX:$key');
      final at = switch (key) {
        'GMKS8' || 'GMCI3' => 0,
        'GMKI4' => 2,
        _ => 3,
      };
      await tester.tap(
        find.descendant(
          of: row(at),
          matching: find.byIcon(Icons.arrow_drop_up),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.tap(find.text('Reset'), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 20));
      fake.release();
      await settle(tester);

      expect(writes(), contains(write));
      expect(shown(tester, at), 0);
      // What Reset wrote is known.
      fake.sentRaw.clear();
      await stepUp(tester, at);
      expect(writes(), hasLength(1));
    });
  }

  for (final (mode, key, real) in [
    (_keystone, 'GMKS0', '2.4'),
    (_curved, 'GMCS0', '3.0'),
  ]) {
    group('an unread throw ratio ($key)', () {
      testWidgets('Enter on a new number only shows the real one', (
        tester,
      ) async {
        unread(key);
        await pump(tester, mode: mode);
        expect(ratioText(tester), '1.5');
        answers(key);
        await typeRatio(tester, '2');
        await enter(tester);

        expect(writes(), isEmpty);
        expect(asked('QVX:$key'), 1);
        expect(ratioText(tester), real);

        await typeRatio(tester, '2');
        await enter(tester);
        expect(writes().toSet(), {'VXX:$key=+02.0'});
      });

      testWidgets('leaving it changed only shows the real one', (tester) async {
        unread(key);
        await pump(tester, mode: mode);
        answers(key);
        await typeRatio(tester, '2');
        await leave(tester);

        expect(writes(), isEmpty);
        expect(ratioText(tester), real);
      });

      testWidgets('passing through it asks nothing', (tester) async {
        unread(key);
        await pump(tester, mode: mode);
        answers(key);
        await tap(tester, ratio);
        await leave(tester);

        expect(sent(), isEmpty);
      });

      testWidgets('a read landing in the focused field replaces the default, '
          'and leaving it sends nothing', (tester) async {
        unread(key);
        await pump(tester, mode: mode);
        answers(key);
        fake.hold('QVX:$key');
        await typeRatio(tester, '2');
        await enter(tester);
        await tester.tap(ratio, kind: PointerDeviceKind.mouse);
        await tester.pump();
        fake.release();
        await settle(tester);
        expect(ratioText(tester), real);
        await leave(tester);

        expect(writes(), isEmpty);
      });
    });
  }

  testWidgets('with every value read Keystone sends what it always did', (
    tester,
  ) async {
    await pump(tester);
    await stepUp(tester, 0);
    await typeRatio(tester, '2');
    await enter(tester);

    expect(asked('QVX:GMKS8') + asked('QVX:GMKS0'), 0);
    expect(writes().toSet(), {'VXX:GMKS8=+10.2', 'VXX:GMKS0=+02.0'});
  });

  group('the model is not reported', () {
    setUp(() => fake.rawResponses.remove('QID'));

    Finder key(String k) => find.byKey(ValueKey(k));

    Future<void> chooseCorner(WidgetTester tester) => tap(
      tester,
      find.descendant(
        of: key('geometry-mode-tiles'),
        matching: find.text('Corner Correction'),
      ),
    );

    testWidgets('the model polling read sets the tier', (tester) async {
      fake.rawResponses['QVX:GMFI6'] = 'GMFI6=+00700';
      await pump(tester, mode: '+00000', name: 'PT-RQ25K');
      await chooseCorner(tester);

      expect(writes(), ['VXX:QPDI1=+00001', 'VXX:GMMI0=$_corner']);
      expect(find.text('Extended inward range'), findsOneWidget);
      fake.sentRaw.clear();
      await tap(
        tester,
        find.descendant(
          of: key('corner-h-ul'),
          matching: find.byIcon(Icons.arrow_drop_up),
        ),
      );
      expect(writes().first, 'VXX:GMFI6=+00701');
    });

    group('by anything, a corner past the narrow range', () {
      setUp(() {
        fake.rawResponses['QVX:GMFI6'] = 'GMFI6=+00700';
      });

      Finder arrow(IconData icon) =>
          find.descendant(of: key('corner-h-ul'), matching: find.byIcon(icon));

      testWidgets('is not pulled in by its stepper', (tester) async {
        await pump(tester, mode: _corner);
        await tap(tester, arrow(Icons.arrow_drop_up));
        expect(writes(), isEmpty);
        await tap(tester, arrow(Icons.arrow_drop_down));
        expect(writes().first, 'VXX:GMFI6=+00699');
      });

      testWidgets('is not pulled in by an arrow key', (tester) async {
        await pump(tester, mode: _corner);
        await tap(tester, key('corner-handle-ul'));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await settle(tester);
        expect(writes(), ['VXX:GMFI6=+00700', 'VXX:GMFI1=+00001']);
        fake.sentRaw.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(tester);
        expect(writes().first, 'VXX:GMFI6=+00699');
      });

      testWidgets('is not pulled in by a drag', (tester) async {
        await pump(tester, mode: _corner);
        final scale = tester.getSize(key('corner-canvas')).width / 480;
        final drag = await tester.startGesture(
          tester.getCenter(key('corner-handle-ul')),
          kind: PointerDeviceKind.mouse,
        );
        // Past the slop first: the drag starts from there.
        await drag.moveBy(const Offset(0, 40));
        await drag.moveBy(Offset(0, 10 * scale));
        await drag.up();
        await settle(tester);

        expect(writes().first, 'VXX:GMFI6=+00700');
      });
    });
  });

  testWidgets('a reported model keeps the narrow range', (tester) async {
    fake.rawResponses['QID'] = 'PT-RZ34KE';
    fake.rawResponses['QVX:GMFI6'] = 'GMFI6=+00700';
    await pump(tester, mode: _corner);
    await tap(tester, find.byKey(const ValueKey('corner-handle-ul')));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);

    expect(writes(), ['VXX:GMFI6=+00480', 'VXX:GMFI1=+00001']);
  });
}
