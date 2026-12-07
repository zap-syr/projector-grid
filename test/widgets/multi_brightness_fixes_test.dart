// QA round 1 of multi-select Brightness Control (QA-124 to QA-131): each test
// failed on `3f7ec63` and holds now. A simulated projector keeps a Light
// output per mode and a Max per User mode, as NTCONTROL does.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/skeleton.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _normal = '+00000';
const _eco = '+00001';
const _user1 = '+00101';
const _user2 = '+00102';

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
  int inFlight = 0;
  int maxInFlight = 0;
  final List<(String, String)> sent = [];

  /// ip -> reply to every write (null: no reply).
  final Map<String, String?> writeFault = {};

  /// ip -> queries that get no reply (empty set: all of them).
  final Map<String, Set<String>> readFail = {};

  /// Queries that get a refusal code.
  final Map<String, String> readCode = {};

  /// Every call to these ips throws / writes only.
  final Set<String> throwOn = {};
  final Set<String> throwOnWrite = {};

  Future<String?> _wire(String ip, String cmd, {required bool keep}) async {
    sent.add((ip, cmd));
    inFlight++;
    maxInFlight = math.max(maxInFlight, inFlight);
    try {
      if (latency > Duration.zero) await Future<void>.delayed(latency);
      final write = cmd.startsWith('VXX:');
      if (throwOn.contains(ip) || (write && throwOnWrite.contains(ip))) {
        throw StateError('Worker isolate exited unexpectedly');
      }
      if (write && writeFault.containsKey(ip)) {
        final r = writeFault[ip];
        if (r == null) return null;
        return keep ? r : null;
      }
      final fail = readFail[ip];
      if (!write && fail != null && (fail.isEmpty || fail.contains(cmd))) {
        return null;
      }
      if (!write && readCode.containsKey(ip)) {
        return keep ? readCode[ip] : null;
      }
      final sim = sims[ip];
      if (sim == null) return null;
      final reply = sim.reply(cmd);
      final isError = RegExp(r'^ER(R[0-9A-Z]|\d+)$').hasMatch(reply);
      return isError && !keep ? null : reply;
    } finally {
      inFlight--;
    }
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

String ip(int n) => '192.168.0.$n';

ProjectorNode pn(
  int n, {
  ConnectionStatus connection = ConnectionStatus.connected,
  PowerStatus power = PowerStatus.on,
}) => ProjectorNode(
  id: 'n$n',
  name: 'RZ34K',
  ipAddress: ip(n),
  x: 0,
  y: 0,
  connectionStatus: connection,
  powerStatus: power,
);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late _SimFake fake;
  late ProviderContainer container;

  setUp(() {
    fake = _SimFake();
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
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

  Future<void> openMulti(
    WidgetTester tester,
    List<ProjectorNode> nodes, {
    int wait = 600,
  }) async {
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
    await pumpFor(tester, wait);
  }

  List<String> writesTo(int n) => [
    for (final (i, cmd) in fake.sent)
      if (i == ip(n) && cmd.startsWith('VXX:')) cmd,
  ];

  Finder stepButton(int i) => find.byType(StepButton).at(i);

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  Future<void> pressTrack(
    WidgetTester tester,
    double fraction, {
    int slider = 0,
  }) async {
    final r = tester.getRect(find.byType(Slider).at(slider));
    await tester.tapAt(
      Offset(r.left + 16 + (r.width - 32) * fraction, r.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  String footer(WidgetTester tester) =>
      tester.widget<SentRightAwayNote>(find.byType(SentRightAwayNote)).text!;

  bool retryVisible(WidgetTester tester) => tester
      .widget<Visibility>(
        find
            .ancestor(
              of: find.text('Retry failed', skipOffstage: false),
              matching: find.byType(Visibility),
            )
            .first,
      )
      .visible;

  group('QA-124 a press right after a mode pick applies to the new mode', () {
    for (final (ms, what) in [
      (100, 'levels back before the debounce'),
      (300, 'levels back after the debounce'),
    ]) {
      testWidgets('- press, $what', (tester) async {
        fake.latency = Duration(milliseconds: ms);
        seed(1, light: {_normal: 700, _eco: 500});
        seed(2, light: {_normal: 720, _eco: 520});
        await openMulti(tester, [pn(1), pn(2)], wait: 2000);
        await tapMouse(tester, find.text('Eco'));
        await tester.pump(const Duration(milliseconds: 20));
        await tapMouse(tester, stepButton(0));
        await pumpFor(tester, 3000);
        expect([sim(1).currentLight, sim(2).currentLight], [499, 519]);
        expect(find.text('49.9 to 51.9%'), findsOneWidget);
        expect(container.read(eventLogProvider), isEmpty);
      });
    }

    testWidgets(
      'a slider click is clamped by the new mode\'s Max, not refused',
      (tester) async {
        fake.latency = const Duration(milliseconds: 200);
        for (final n in [1, 2]) {
          seed(
            n,
            mode: _user1,
            light: {_user1: 900, _user2: 500},
            max: {_user1: 950, _user2: 700},
          );
        }
        await openMulti(tester, [pn(1), pn(2)], wait: 2000);
        await tapMouse(tester, find.text('User 2'));
        await tester.pump(const Duration(milliseconds: 20));
        await pressTrack(tester, 0.95);
        await pumpFor(tester, 3000);
        expect(sim(1).mode, _user2);
        expect(sim(1).currentLight, 700, reason: 'held at User 2\'s Max');
        expect(container.read(eventLogProvider), isEmpty, reason: 'no ER402');
      },
    );

    testWidgets('presses while waiting add up, each unit from its own level', (
      tester,
    ) async {
      fake.latency = const Duration(milliseconds: 150);
      seed(1, light: {_normal: 700, _eco: 500});
      seed(2, light: {_normal: 720, _eco: 530});
      await openMulti(tester, [pn(1), pn(2)], wait: 2000);
      await tapMouse(tester, find.text('Eco'));
      for (var i = 0; i < 3; i++) {
        await tapMouse(tester, stepButton(1)); // + 0.1
      }
      await pumpFor(tester, 3000);
      expect([sim(1).currentLight, sim(2).currentLight], [503, 533]);
      // One write per unit for the three presses, after the mode.
      expect(writesTo(1), ['VXX:OPEI1=$_eco', 'VXX:LOPI2=+00503']);
    });
  });

  group('QA-125 a mode switch whose levels cannot be read', () {
    testWidgets('is reported, Retry failed reads it again, nothing is sent '
        'from the old mode\'s level', (tester) async {
      seed(1, light: {_normal: 700, _eco: 500});
      seed(2, light: {_normal: 700, _eco: 500});
      await openMulti(tester, [pn(1), pn(2)]);
      fake.readFail[ip(2)] = {'QVX:LOPI2'};
      await tapMouse(tester, find.text('Eco'));
      await pumpFor(tester, 600);
      expect(footer(tester), 'Sent to 1 of 2, 1 failed');
      expect(retryVisible(tester), isTrue);
      expect(container.read(eventLogProvider), hasLength(1));

      // The unit is out of the controls until it is read again.
      fake.readFail.clear();
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 600);
      expect(writesTo(2), ['VXX:OPEI1=$_eco']);
      expect(writesTo(1), ['VXX:OPEI1=$_eco', 'VXX:LOPI2=+00499']);

      await tapMouse(tester, find.text('Retry failed'));
      await pumpFor(tester, 600);
      expect(retryVisible(tester), isFalse);
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 600);
      expect(writesTo(2), ['VXX:OPEI1=$_eco', 'VXX:LOPI2=+00499']);
    });
  });

  group('QA-126 Max goes out before Light output', () {
    void userUnits() {
      for (final n in [1, 2]) {
        seed(n, mode: _user1, light: {_user1: 800}, max: {_user1: 800});
      }
    }

    testWidgets('a slider click after Max + is not refused', (tester) async {
      userUnits();
      await openMulti(tester, [pn(1), pn(2)]);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(3));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await pressTrack(tester, 0.95);
      await pumpFor(tester, 1000);
      expect(writesTo(1), ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(sim(1).currentLight, 805);
      expect(container.read(eventLogProvider), isEmpty);
    });

    testWidgets('closing with Max + and Light + pending sends Max first', (
      tester,
    ) async {
      userUnits();
      await openMulti(tester, [pn(1), pn(2)]);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(3));
      }
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(1));
      }
      await tapMouse(tester, find.byIcon(Icons.close));
      await pumpFor(tester, 800);
      expect(writesTo(1), ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(sim(1).currentLight, 805);
      expect(container.read(eventLogProvider), isEmpty);
    });

    testWidgets(
      'a mode pick with both pending sends Max, Light, then the mode',
      (tester) async {
        userUnits();
        await openMulti(tester, [pn(1), pn(2)]);
        for (var i = 0; i < 5; i++) {
          await tapMouse(tester, stepButton(3));
        }
        for (var i = 0; i < 5; i++) {
          await tapMouse(tester, stepButton(1));
        }
        await tapMouse(tester, find.text('User 2'));
        await pumpFor(tester, 1000);
        expect(writesTo(1), [
          'VXX:LOPI3=+00805',
          'VXX:LOPI2=+00805',
          'VXX:OPEI1=$_user2',
        ]);
        expect(container.read(eventLogProvider), isEmpty);
      },
    );

    testWidgets('a Light + made while Max + still waits goes out after it', (
      tester,
    ) async {
      userUnits();
      await openMulti(tester, [pn(1), pn(2)]);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(3));
      }
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(1));
      }
      await pumpFor(tester, 800);
      expect(writesTo(1), ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(container.read(eventLogProvider), isEmpty);
    });

    testWidgets('a lowered Max still pulls Light down with one LOPI3', (
      tester,
    ) async {
      userUnits();
      await openMulti(tester, [pn(1), pn(2)]);
      for (var i = 0; i < 5; i++) {
        await tapMouse(tester, stepButton(2)); // Max - 0.1
      }
      await pumpFor(tester, 800);
      expect(writesTo(1), ['VXX:LOPI3=+00795']);
      expect(sim(1).currentLight, 795);
    });
  });

  group('QA-127 a call that throws never leaves the dialog stuck', () {
    testWidgets('a read that throws ends the loading as a failed read', (
      tester,
    ) async {
      seed(1);
      seed(2);
      fake.throwOn.add(ip(2));
      await openMulti(tester, [pn(1), pn(2)], wait: 2000);
      expect(find.byType(Skeleton), findsNothing);
      expect(footer(tester), 'Read 1 of 2, 1 failed');
      expect(retryVisible(tester), isTrue);
      expect(container.read(eventLogProvider), hasLength(1));
      expect(
        container.read(eventLogProvider).single.message,
        contains('StateError'),
      );
      // Retry works once the call goes through again.
      fake.throwOn.clear();
      await tapMouse(tester, find.text('Retry failed'));
      await pumpFor(tester, 600);
      expect(footer(tester), 'Changes are sent to the projectors right away');
    });

    testWidgets('a write that throws ends the run with Retry failed', (
      tester,
    ) async {
      seed(1);
      seed(2);
      await openMulti(tester, [pn(1), pn(2)]);
      fake.throwOnWrite.add(ip(2));
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 3000);
      expect(footer(tester), 'Sent to 1 of 2, 1 failed');
      expect(retryVisible(tester), isTrue);
      expect(container.read(eventLogProvider), hasLength(1));
      fake.throwOnWrite.clear();
      await tapMouse(tester, find.text('Retry failed'));
      await pumpFor(tester, 600);
      expect(footer(tester), 'Sent to 1 projector');
      expect(sim(2).currentLight, sim(1).currentLight);
    });
  });

  group('QA-128 the read summary counts every projector', () {
    testWidgets('after Retry failed re-reads', (tester) async {
      for (var i = 1; i <= 3; i++) {
        seed(i);
      }
      fake.readFail[ip(2)] = {};
      fake.readFail[ip(3)] = {};
      await openMulti(tester, [pn(1), pn(2), pn(3)]);
      expect(footer(tester), 'Read 1 of 3, 2 failed');
      fake.readFail.remove(ip(2));
      await tapMouse(tester, find.text('Retry failed'));
      await pumpFor(tester, 600);
      expect(footer(tester), 'Read 2 of 3, 1 failed');
    });
  });

  group('QA-129 the reason of a failure is kept', () {
    testWidgets(
      'a Wrong login projector reads Wrong login and is not retried',
      (tester) async {
        seed(1);
        seed(2);
        fake.readFail[ip(2)] = {};
        await openMulti(tester, [
          pn(1),
          pn(2, connection: ConnectionStatus.unauthorized),
        ]);
        expect(footer(tester), 'Read 1 of 2, 1 failed');
        expect(
          retryVisible(tester),
          isFalse,
          reason: 'same login, same answer',
        );
        await tapMouse(tester, find.byTooltip('Show the projector list'));
        await tester.pump();
        expect(find.text('Wrong login'), findsOneWidget);
        expect(find.text('Failed, no reply'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is CustomTooltip &&
                w.message.contains('edit the projector to set it'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('an ERRA reply to a write is a wrong login too', (
      tester,
    ) async {
      seed(1);
      seed(2);
      await openMulti(tester, [pn(1), pn(2)]);
      fake.writeFault[ip(2)] = 'ERRA';
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 300);
      expect(footer(tester), 'Sent to 1 of 2, 1 failed');
      expect(retryVisible(tester), isFalse);
      final log = container.read(eventLogProvider).single.message;
      expect(log, contains('wrong login'));
    });

    testWidgets('the log says why a write was refused, with its code', (
      tester,
    ) async {
      for (var i = 1; i <= 3; i++) {
        seed(i);
      }
      await openMulti(tester, [pn(1), pn(2), pn(3)]);
      fake.writeFault[ip(2)] = 'ERR3';
      fake.writeFault[ip(3)] = 'ER402';
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 300);
      final messages = [
        for (final e in container.read(eventLogProvider)) e.message,
      ];
      expect(
        messages.any((m) => m.contains('busy (ERR3)')),
        isTrue,
        reason: '$messages',
      );
      expect(
        messages.any((m) => m.endsWith('not sent: busy (ERR3)')),
        isTrue,
        reason: '$messages',
      );
      expect(
        messages.any((m) => m.endsWith('not sent: value out of range (ER402)')),
        isTrue,
        reason: '$messages',
      );
      // In the list: the words, never the code.
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await tester.pump();
      expect(find.textContaining('ERR3'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is CustomTooltip &&
              w.message == 'The projector refused the value: busy',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is CustomTooltip &&
              w.message ==
                  "The value is out of range for the projector's current "
                      'mode or limit',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a read answered with a refusal is a refused read', (
      tester,
    ) async {
      seed(1);
      seed(2);
      fake.readCode[ip(2)] = 'ERR4';
      await openMulti(tester, [pn(1), pn(2)]);
      expect(footer(tester), 'Read 1 of 2, 1 failed');
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await tester.pump();
      expect(find.text('Failed, refused'), findsOneWidget);
      expect(
        container.read(eventLogProvider).single.message,
        contains('not available now (ERR4)'),
      );
    });
  });

  group('QA-130 a held key on the list chevron', () {
    for (final key in [LogicalKeyboardKey.space, LogicalKeyboardKey.enter]) {
      testWidgets('${key.keyLabel} toggles the list once', (tester) async {
        seed(1);
        seed(2);
        await openMulti(tester, [pn(1), pn(2)]);
        Focus.of(tester.element(find.byIcon(Icons.expand_more))).requestFocus();
        await tester.pump();
        bool open() => find.text('Projector').evaluate().isNotEmpty;
        var toggles = 0;
        var was = open();
        await tester.sendKeyDownEvent(key);
        await tester.pump(const Duration(milliseconds: 50));
        if (open() != was) {
          toggles++;
          was = !was;
        }
        for (var i = 0; i < 30; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 50));
          if (open() != was) {
            toggles++;
            was = !was;
          }
        }
        await tester.sendKeyUpEvent(key);
        await tester.pump();
        expect(toggles, 1);
      });
    }
  });

  group('QA-131 no projector can be set', () {
    testWidgets('the mode tiles are built disabled', (tester) async {
      seed(1);
      seed(2);
      await openMulti(tester, [
        pn(1, connection: ConnectionStatus.offline),
        pn(2, power: PowerStatus.standby),
      ]);
      expect(find.text('No projector can be set'), findsNWidgets(3));
      final live = tester
          .widgetList<ModeTile>(find.byType(ModeTile))
          .where((t) => t.onTap != null)
          .map((t) => t.label)
          .toList();
      expect(live, isEmpty);
      expect(tester.widgetList<ModeTile>(find.byType(ModeTile)), hasLength(6));
    });

    testWidgets('and when every read failed', (tester) async {
      seed(1);
      seed(2);
      fake.readFail[ip(1)] = {};
      fake.readFail[ip(2)] = {};
      await openMulti(tester, [pn(1), pn(2)]);
      final live = tester
          .widgetList<ModeTile>(find.byType(ModeTile))
          .where((t) => t.onTap != null);
      expect(live, isEmpty);
    });
  });
}
