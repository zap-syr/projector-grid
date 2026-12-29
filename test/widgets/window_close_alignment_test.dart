import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/slow_release.dart';
import '../helpers/test_config_dir.dart';

const _ip1 = '10.0.0.1';
const _ip2 = '10.0.0.2';
const _ip3 = '10.0.0.3';

/// Holds single commands and remembers what went out after the window was
/// destroyed.
class _Fake extends FakeProtocolService {
  final hold = <(String, String), Completer<void>>{};

  /// Commands that throw as they do when the protocol worker dies under them,
  /// each entry once.
  final crashes = <(String, String)>[];
  bool Function() destroyed = () => false;
  final sentAfterDestroy = <(String, String)>[];

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (destroyed()) sentAfterDestroy.add((ip, cmd));
    final ok = await super.sendCommand(ip, port, login, password, cmd);
    if (crashes.remove((ip, cmd))) throw StateError('Protocol worker exited');
    await hold[(ip, cmd)]?.future;
    return ok;
  }
}

/// Closing the app while Alignment mode is on, being entered or being left:
/// the projectors are put back before the window goes, within limits.
void main() {
  useTempConfigDir();

  late _Fake fake;
  late List<String> windowCalls;
  late ProviderContainer c;

  setUp(() {
    fake = _Fake()
      ..rawResponses.addAll({
        'QSH': '0',
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
  });

  List<String> sentTo(String ip) => [
    for (final (i, cmd) in fake.sentCommands)
      if (i == ip) cmd,
  ];

  bool destroyed() => windowCalls.contains('destroy');

  /// The app with three projectors in a row.
  Future<void> pump(WidgetTester tester) async {
    windowCalls = await pumpApp(tester, fake);
    fake.destroyed = destroyed;
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      node('1', x: 40),
      node('2', x: 180),
      node('3', x: 320),
    ]);
    await tester.pumpAndSettle();
  }

  /// Frames for [milliseconds]. Not pumpAndSettle: a spinner runs while the
  /// mode is busy.
  Future<void> run(WidgetTester tester, [int milliseconds = 500]) async {
    for (var t = 0; t < milliseconds; t += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  AlignmentNotifier mode() => c.read(alignmentProvider.notifier);

  Future<void> discard(WidgetTester tester) async {
    expect(find.text('Discard'), findsOneWidget);
    await passPressGuard(tester);
    await tester.tap(find.text('Discard'), kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  /// The window's close, answering the unsaved changes question with Discard.
  Future<void> closeWindow(WidgetTester tester) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      windowManagerChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onEvent', {'eventName': 'close'}),
      ),
      (_) {},
    );
    await run(tester);
    await discard(tester);
  }

  void fades() => fake.rawResponses.addAll({
    'QVX:SEFS1': 'SEFS1=2.0',
    'QVX:SEFS2': 'SEFS2=1.5',
  });

  testWidgets('closing while the fades are being written puts them back before '
      'the window goes, and sends no shutter or pattern command', (
    tester,
  ) async {
    fades();
    await pump(tester);
    final held = fake.hold[(_ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
    unawaited(mode().enter());
    await run(tester);

    await closeWindow(tester);
    await run(tester);
    expect(destroyed(), isFalse, reason: 'a fade write is still out');

    held.complete();
    await run(tester);
    expect(destroyed(), isTrue);
    expect(sentTo(_ip1), ['VXX:SEFS1=0.0', 'VXX:SEFS1=2.0', 'VXX:SEFS2=1.5']);
    expect(sentTo(_ip2), [
      'VXX:SEFS1=0.0',
      'VXX:SEFS2=0.0',
      'VXX:SEFS1=2.0',
      'VXX:SEFS2=1.5',
    ]);
    expect(fake.sentAfterDestroy, isEmpty);
    expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);
    expect(c.read(alignmentProvider).active, isFalse);
  });

  testWidgets('closing while the projectors are still being read writes '
      'nothing to them', (tester) async {
    fades();
    await pump(tester);
    final held = fake.holdRaw[_ip1] = Completer<void>();
    unawaited(mode().enter());
    await run(tester);

    await closeWindow(tester);
    await run(tester);
    expect(destroyed(), isTrue, reason: 'nothing to put back, no wait');

    fake.holdRaw.remove(_ip1);
    held.complete();
    await run(tester);
    expect(fake.sentCommands, isEmpty);
  });

  testWidgets('the mode turned on while the close waits is left again before '
      'the window goes', (tester) async {
    // The shutter of the second projector is closed beforehand.
    fake.rawResponsesByIp[_ip2] = {'QSH': '1'};
    await pump(tester);
    final slow = SlowRelease();
    c.read(warpWindowCloseGuardProvider).register(slow);

    await closeWindow(tester);
    expect(slow.waits, isTrue);
    unawaited(mode().enter());
    await run(tester);
    expect(c.read(alignmentProvider).active, isTrue);

    slow.gate.complete();
    await run(tester);
    expect(destroyed(), isTrue);
    expect(sentTo(_ip1), ['OTS:07', 'OTS:00']);
    expect(sentTo(_ip2), isEmpty, reason: 'closed before: never opened');
    expect(sentTo(_ip3), ['OSH:1', 'OSH:0']);
    expect(fake.sentAfterDestroy, isEmpty);
  });

  testWidgets('closing while the mode is being left waits for it', (
    tester,
  ) async {
    await pump(tester);
    unawaited(mode().enter());
    await run(tester);
    final held = fake.hold[(_ip2, 'OSH:0')] = Completer<void>();
    unawaited(mode().exit());
    await run(tester);

    await closeWindow(tester);
    await run(tester);
    expect(destroyed(), isFalse);

    held.complete();
    await run(tester);
    expect(destroyed(), isTrue);
    expect(sentTo(_ip2), ['OSH:1', 'OSH:0']);
  });

  testWidgets('a command that throws while the close puts the mode back is '
      'sent again before the window goes', (tester) async {
    await pump(tester);
    unawaited(mode().enter());
    await run(tester);
    fake.sentCommands.clear();
    fake.crashes.add((_ip2, 'OSH:0'));

    await closeWindow(tester);
    await run(tester);

    expect(destroyed(), isTrue);
    expect(sentTo(_ip2), ['OSH:0', 'OSH:0']);
    expect(c.read(alignmentProvider).busy, isFalse);
    expect(fake.sentAfterDestroy, isEmpty);
  });

  testWidgets('a command still out to one projector does not keep the others '
      'from being put back before the window goes', (tester) async {
    await pump(tester);
    unawaited(mode().enter());
    await run(tester);
    fake.hold[(_ip2, 'OSH:0')] = Completer<void>();
    mode().next();
    await run(tester);
    fake.sentCommands.clear();

    await closeWindow(tester);
    await run(tester, 5500);

    expect(destroyed(), isTrue);
    expect(sentTo(_ip1), ['OTS:00', 'OSH:0']);
    expect(sentTo(_ip3), ['OSH:0']);
    expect(sentTo(_ip2), isEmpty);
  });

  testWidgets('a projector that stopped answering holds the window for one '
      'limit, not for two', (tester) async {
    await pump(tester);
    unawaited(mode().enter());
    await run(tester);
    fake.hold[(_ip2, 'OSH:0')] = Completer<void>();

    await closeWindow(tester);
    await run(tester, 4500);
    expect(destroyed(), isFalse);
    await run(tester, 1000);
    expect(destroyed(), isTrue);
  });

  testWidgets('a projector whose close got no answer and that hangs since: the '
      'others are open right away and the window goes at the limit', (
    tester,
  ) async {
    await pump(tester);
    fake.commandSucceeds[_ip2] = false;
    unawaited(mode().enter());
    await run(tester);
    fake.commandSucceeds.clear();
    fake.hold[(_ip2, 'OSH:0')] = Completer<void>();
    fake.sentCommands.clear();

    await closeWindow(tester);
    expect(sentTo(_ip1), ['OTS:00']);
    expect(sentTo(_ip3), ['OSH:0']);
    expect(sentTo(_ip2), ['OSH:0']);
    await run(tester, 4000);
    expect(destroyed(), isFalse);
    await run(tester, 1500);
    expect(destroyed(), isTrue);
  });

  testWidgets('a second round of the close does not wait for that projector '
      'again', (tester) async {
    await pump(tester);
    unawaited(mode().enter());
    await run(tester);
    fake.hold[(_ip2, 'OSH:0')] = Completer<void>();

    await closeWindow(tester);
    // Changed while the projectors are put back: the question comes again.
    c
        .read(workspaceProvider.notifier)
        .addGroup(const ProjectorGroup(id: 'g', name: 'g', color: 0));
    await run(tester, 5500);
    expect(destroyed(), isFalse);

    await discard(tester);
    await run(tester);
    expect(destroyed(), isTrue);
  });

  testWidgets('a fade write that never ends holds the window for one limit, '
      'and the fade stays to be put back', (tester) async {
    fades();
    await pump(tester);
    fake.hold[(_ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
    unawaited(mode().enter());
    await run(tester);

    await closeWindow(tester);
    await run(tester, 4500);
    expect(destroyed(), isFalse);
    await run(tester, 1000);
    expect(destroyed(), isTrue);
    expect(
      c.read(appSettingsProvider).pendingFadeRestores.keys,
      contains(_ip1),
    );
  });
}
