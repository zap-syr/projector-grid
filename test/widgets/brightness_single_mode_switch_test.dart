// The Brightness Control dialog for one projector: a press right after a mode
// pick (QA-124), Max light output before Light output (QA-126), and the colour
// correction card heading keeping its height between loading and loaded.
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/card_heading.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _normal = '+00000';
const _eco = '+00001';
const _user1 = '+00101';
const _user2 = '+00102';

/// One projector as NTCONTROL behaves for Brightness: a Light output per
/// mode, a Max per User mode, Max fixed at 80% in Eco and Quiet, ER402 for a
/// Light output above the Max, ER401 for LOPI3 outside a User mode.
class _Sim {
  _Sim(this.mode, {Map<String, int>? light, Map<String, int>? max})
    : light = {...?light},
      max = {...?max};

  String mode;
  final Map<String, int> light;
  final Map<String, int> max;

  static bool isUser(String m) => m.startsWith('+001');

  int maxOf(String m) => isUser(m)
      ? max[m] ?? 1000
      : (m == _eco || m == '+00021')
      ? 800
      : 1000;

  int get currentLight => light[mode] ?? 1000;

  static String lopi(int tenths) => '+${tenths.toString().padLeft(5, '0')}';

  static int parse(String v) => int.parse(v.replaceAll('+', ''));

  String reply(String cmd) {
    if (cmd == 'QVX:OPEI1') return 'OPEI1=$mode';
    if (cmd == 'QVX:LOPI2') return 'LOPI2=${lopi(currentLight)}';
    if (cmd == 'QVX:LOPI3') {
      return isUser(mode) ? 'LOPI3=${lopi(maxOf(mode))}' : 'ER401';
    }
    if (cmd.startsWith('VXX:OPEI1=')) {
      mode = cmd.substring(10);
      return cmd.substring(4);
    }
    if (cmd.startsWith('VXX:LOPI2=')) {
      final v = parse(cmd.substring(10));
      if (v > maxOf(mode)) return 'ER402';
      light[mode] = v;
      return cmd.substring(4);
    }
    if (cmd.startsWith('VXX:LOPI3=')) {
      if (!isUser(mode)) return 'ER401';
      final v = parse(cmd.substring(10));
      max[mode] = v;
      if (currentLight > v) light[mode] = v;
      return cmd.substring(4);
    }
    return 'ERR1';
  }
}

class _SimFake extends FakeProtocolService {
  final Map<String, _Sim> sims = {};
  Duration latency = Duration.zero;
  final List<(String, String)> sent = [];

  /// Light output queries throw (the worker isolate died).
  bool throwOnLightRead = false;

  Future<String?> _wire(String ip, String cmd, {required bool keep}) async {
    sent.add((ip, cmd));
    if (throwOnLightRead && cmd == 'QVX:LOPI2') {
      throw StateError('Worker isolate exited unexpectedly');
    }
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final sim = sims[ip];
    if (sim == null) return null;
    final reply = sim.reply(cmd);
    final isError = RegExp(r'^ER(R[0-9A-Z]|\d+)$').hasMatch(reply);
    return isError && !keep ? null : reply;
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) => _wire(ip, cmd, keep: false);

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) => _wire(ip, cmd, keep: true);
}

ProjectorNode pn(int n) => ProjectorNode(
  id: 'n$n',
  name: 'RZ34K',
  ipAddress: ip(n),
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  powerStatus: PowerStatus.on,
);

String ip(int n) => '192.168.0.$n';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late _SimFake fake;
  late ProviderContainer container;
  var disposed = false;

  setUp(() {
    fake = _SimFake();
    disposed = false;
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(() {
      if (!disposed) container.dispose();
    });
  });

  _Sim sim(int n) => fake.sims[ip(n)]!;

  void seed(
    int n, {
    String mode = _normal,
    Map<String, int>? light,
    Map<String, int>? max,
  }) => fake.sims[ip(n)] = _Sim(mode, light: light, max: max);

  Future<void> pumpFor(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openSingle(WidgetTester tester, {int wait = 600}) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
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
                    builder: (_) => BrightnessControlDialog(node: pn(1)),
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
    await pumpFor(tester, wait);
  }

  // The title bar starts the workspace's poll timer: end it with the test.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    disposed = true;
  }

  List<String> writes() => [
    for (final (_, cmd) in fake.sent)
      if (cmd.startsWith('VXX:') && !cmd.startsWith('VXX:OPEI1')) cmd,
  ];

  // 0 Light -, 1 Light +, 2 Max -, 3 Max +.
  Finder stepButton(int i) => find.byType(StepButton).at(i);

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  Future<void> pressTrack(WidgetTester tester, double fraction) async {
    final r = tester.getRect(find.byType(Slider).first);
    await tester.tapAt(
      Offset(r.left + 16 + (r.width - 32) * fraction, r.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  Finder shown(String text) => find.textContaining(text, findRichText: true);

  group('QA-126 single: Max goes out before Light output', () {
    testWidgets('closing with Max + and Light + pending sends Max first', (
      tester,
    ) async {
      seed(1, mode: _user1, light: {_user1: 800}, max: {_user1: 800});
      await openSingle(tester);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(3));
      }
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(1));
      }
      await tapMouse(tester, find.byIcon(Icons.close));
      await pumpFor(tester, 800);
      expect(writes(), ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(sim(1).currentLight, 805);
      expect(sim(1).maxOf(_user1), 805);
      await finish(tester);
    });

    testWidgets('a Light commit with a Max raise pending is not refused', (
      tester,
    ) async {
      seed(1, mode: _user1, light: {_user1: 800}, max: {_user1: 800});
      await openSingle(tester);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(3));
      }
      await pressTrack(tester, 0.95);
      await pumpFor(tester, 1500);
      expect(writes(), ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(sim(1).currentLight, 805);
      expect(shown('80.5'), findsWidgets);
      await finish(tester);
    });
  });

  group('QA-124 single: a press right after a mode pick', () {
    for (final ms in [100, 300]) {
      testWidgets('a - press shifts from the new mode level (commands of '
          '$ms ms)', (tester) async {
        fake.latency = Duration(milliseconds: ms);
        seed(1, light: {_normal: 700, _eco: 500});
        await openSingle(tester, wait: 2000);
        await tapMouse(tester, find.text('Eco'));
        await tester.pump(const Duration(milliseconds: 20));
        await tapMouse(tester, stepButton(0));
        await pumpFor(tester, 3000);
        expect(writes(), ['VXX:LOPI2=+00499']);
        expect(sim(1).currentLight, 499);
        expect(shown('49.9'), findsOneWidget);
        await finish(tester);
      });
    }

    testWidgets('the re-read does not overwrite a newer press', (tester) async {
      fake.latency = const Duration(milliseconds: 100);
      seed(1, light: {_normal: 700, _eco: 500});
      await openSingle(tester, wait: 2000);
      await tapMouse(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 20));
      await tapMouse(tester, stepButton(0));
      // The levels of Eco are in by now: this press is an ordinary one.
      await pumpFor(tester, 600);
      expect(shown('49.9'), findsOneWidget);
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 3000);
      expect(shown('49.8'), findsOneWidget);
      expect(sim(1).currentLight, 498);
      await finish(tester);
    });

    testWidgets('a level read that throws ends the wait, a later press is '
        'sent', (tester) async {
      fake.latency = const Duration(milliseconds: 100);
      seed(1, light: {_normal: 700, _eco: 500});
      await openSingle(tester, wait: 2000);
      fake.throwOnLightRead = true;
      await tapMouse(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 20));
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 1500);
      // The throw is reported, not swallowed.
      expect(
        tester.takeException(),
        isA<ParallelWaitError<Object?, Object?>>(),
      );
      fake.throwOnLightRead = false;
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 2000);
      // The kept press went out on the values shown, and so did the later one.
      expect(writes().last, 'VXX:LOPI2=+00698');
      await finish(tester);
    });

    testWidgets('after User 1 to User 2 the slider is clamped by the Max of '
        'User 2', (tester) async {
      fake.latency = const Duration(milliseconds: 100);
      seed(
        1,
        mode: _user1,
        light: {_user1: 900, _user2: 500},
        max: {_user1: 900, _user2: 600},
      );
      await openSingle(tester, wait: 2000);
      await tapMouse(tester, find.text('User 2'));
      await tester.pump(const Duration(milliseconds: 20));
      await pressTrack(tester, 0.95);
      await pumpFor(tester, 3000);
      expect(writes(), ['VXX:LOPI2=+00600']);
      expect(sim(1).currentLight, 600);
      expect(shown('60.0'), findsWidgets);
      await finish(tester);
    });
  });

  testWidgets('color correction heading keeps its height between loading and '
      'loaded', (tester) async {
    Future<Rect> rectOf(String? subtitle) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: ColorCardHeading(
                  key: ValueKey(subtitle),
                  title: 'Color',
                  subtitle: subtitle,
                  icon: Icons.palette_outlined,
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getRect(find.byType(ColorCardHeading));
    }

    final loading = await rectOf(null);
    final loaded = await rectOf('Adjust the color');
    expect(loaded, loading);
    await tester.pumpWidget(const SizedBox());
  });
}
