import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dashed_border.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/skeleton.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/status_pill.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// Counts the commands on the wire at once, answers after [latency], and can
/// be told which projectors do not answer or refuse a write.
class _WireFake extends FakeProtocolService {
  Duration latency = Duration.zero;
  int inFlight = 0;
  int maxInFlight = 0;

  /// IPs whose writes get no answer / an ER402.
  final Set<String> noReply = {};
  final Set<String> refuse = {};

  Future<String?> _wire(
    String ip,
    String cmd,
    Future<String?> Function() f,
  ) async {
    inFlight++;
    maxInFlight = math.max(maxInFlight, inFlight);
    try {
      if (latency > Duration.zero) await Future<void>.delayed(latency);
      if (cmd.startsWith('VXX:') &&
          (noReply.contains(ip) || refuse.contains(ip))) {
        sentRaw.add((ip, cmd));
        return noReply.contains(ip) ? null : 'ER402';
      }
      return await f();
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
  ) => _wire(
    ip,
    cmd,
    () => super.sendRawCommand(ip, port, login, password, cmd),
  );

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) => _wire(
    ip,
    cmd,
    () => super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    ),
  );
}

ProjectorNode pn(
  int n, {
  ConnectionStatus connection = ConnectionStatus.connected,
  PowerStatus power = PowerStatus.on,
}) => ProjectorNode(
  id: 'n$n',
  name: 'RZ34K',
  ipAddress: '192.168.0.$n',
  x: 0,
  y: 0,
  connectionStatus: connection,
  powerStatus: power,
);

String ip(int n) => '192.168.0.$n';

String lopi(int tenths) => '+${tenths.toString().padLeft(5, '0')}';

/// The - / + buttons show their text in the app's CustomTooltip, which
/// `find.byTooltip` (Material Tooltip) does not see.
Finder stepTooltip(String message) =>
    find.byWidgetPredicate((w) => w is CustomTooltip && w.message == message);

void main() {
  useTempConfigDir();
  // Real widths and heights: the frame's one height depends on them.
  setUpAll(loadAppFonts);

  late _WireFake fake;
  late ProviderContainer container;

  setUp(() {
    fake = _WireFake();
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(container.dispose);
  });

  /// What projector [n] reports: mode as OPEI1, levels in tenths of a percent.
  void seed(int n, {String mode = '+00000', int light = 500, int max = 1000}) {
    fake.rawResponsesByIp[ip(n)] = {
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

  Future<void> pumpHost(
    WidgetTester tester,
    Widget dialog, {
    Size size = const Size(1280, 900),
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => dialog,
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
  }

  /// Opens the dialog for [nodes] and waits for the reads.
  Future<void> openMulti(
    WidgetTester tester,
    List<ProjectorNode> nodes, {
    Size size = const Size(1280, 900),
    ThemeData? theme,
    bool wait = true,
  }) async {
    await pumpHost(
      tester,
      MultiBrightnessDialog(nodes: nodes),
      size: size,
      theme: theme,
    );
    // Past the double-click interval that guards the first clicks.
    if (wait) await pumpFor(tester, 600);
  }

  List<(String, String)> writes() => [
    for (final (ip, cmd) in fake.sentRaw)
      if (cmd.startsWith('VXX:')) (ip, cmd),
  ];

  List<String> writesTo(int n) => [
    for (final (i, cmd) in writes())
      if (i == ip(n)) cmd,
  ];

  Finder stepButton(int i) => find.byType(StepButton).at(i);

  Finder valueSlot(int card) => find.byKey(ValueKey('value-slot-$card'));

  Rect dialogRect(WidgetTester tester) => tester.getRect(
    find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first,
  );

  Finder dashedTiles() => find.byWidgetPredicate(
    (w) => w is CustomPaint && w.foregroundPainter is DashedRRectPainter,
  );

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  /// A press on the Light output track at [fraction] of its length.
  Future<void> pressTrack(WidgetTester tester, double fraction) async {
    final r = tester.getRect(find.byType(Slider).first);
    await tester.tapAt(
      Offset(r.left + 16 + (r.width - 32) * fraction, r.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  group('opening', () {
    testWidgets(
      'from the card menu with several selected, one dialog for all',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        for (var i = 1; i <= 3; i++) {
          seed(i);
          fake.pollResults[ip(i)] = (ProbeResult.online, telemetry());
        }
        // Its own scope: the workspace's polling timers end with the tree.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [protocolServiceProvider.overrideWithValue(fake)],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const Scaffold(body: ProjectorWorkspace()),
            ),
          ),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProjectorWorkspace)),
        );
        container.read(workspaceProvider.notifier).setNodes([
          for (var i = 1; i <= 3; i++)
            ProjectorNode(
              id: 'n$i',
              name: 'Proj $i',
              ipAddress: ip(i),
              x: 40.0 + 300 * (i - 1),
              y: 40,
              connectionStatus: ConnectionStatus.connected,
              powerStatus: PowerStatus.on,
            ),
        ]);
        await tester.pumpAndSettle();
        container.read(selectionProvider.notifier).set({'n1', 'n2'});
        await tester.pumpAndSettle();

        // A card in the selection: the whole selection.
        await tester.tap(
          find.text('Proj 1'),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Brightness Control'),
          kind: PointerDeviceKind.mouse,
        );
        await pumpFor(tester, 500);
        expect(find.byType(MultiBrightnessDialog), findsOneWidget);
        expect(find.byType(BrightnessControlDialog), findsNothing);
        expect(find.text('2 projectors'), findsOneWidget);
        await tester.tap(
          find.byIcon(Icons.close),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();

        // A card outside the selection: that card alone, today's dialog.
        await tester.tap(
          find.text('Proj 3'),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Brightness Control'),
          kind: PointerDeviceKind.mouse,
        );
        await pumpFor(tester, 500);
        expect(find.byType(BrightnessControlDialog), findsOneWidget);
        expect(find.byType(MultiBrightnessDialog), findsNothing);
      },
    );

    testWidgets('title bar names the projectors, no group pill, no badge', (
      tester,
    ) async {
      for (var i = 1; i <= 3; i++) {
        seed(i);
      }
      await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
      expect(find.text('Brightness Control'), findsOneWidget);
      expect(find.text('3 projectors'), findsOneWidget);
      expect(find.text('Online'), findsNothing);
      expect(find.byType(GroupPill), findsNothing);
    });

    testWidgets('loads behind a skeleton with real progress in the footer', (
      tester,
    ) async {
      fake.latency = const Duration(milliseconds: 100);
      for (var i = 1; i <= 3; i++) {
        seed(i);
      }
      await openMulti(tester, [
        for (var i = 1; i <= 3; i++) pn(i),
      ], wait: false);
      expect(find.byType(Skeleton), findsWidgets);
      expect(find.text('Reading current values, 0 of 3 projectors'), findsOne);
      expect(find.text('Light output'), findsOneWidget);
      expect(find.text('Max light output'), findsOneWidget);
      await pumpFor(tester, 1000);
      expect(find.byType(Skeleton), findsNothing);
      expect(
        find.text('Changes are sent to the projectors right away'),
        findsOneWidget,
      );
      expect(writes(), isEmpty, reason: 'no writes on open');
    });

    testWidgets('offline and standby units are neither read nor written', (
      tester,
    ) async {
      seed(1);
      seed(2);
      seed(3);
      seed(4);
      await openMulti(tester, [
        pn(1),
        pn(2),
        pn(3, connection: ConnectionStatus.offline),
        pn(4, power: PowerStatus.standby),
      ]);
      expect(
        find.text('4 projectors, 2 skipped (1 offline, 1 in standby)'),
        findsOneWidget,
      );
      expect(
        fake.sentRaw.where((c) => c.$1 == ip(3) || c.$1 == ip(4)),
        isEmpty,
      );

      await pressTrack(tester, 0.9);
      await pumpFor(tester, 200);
      expect(writesTo(1), hasLength(1));
      expect(writesTo(2), hasLength(1));
      expect(writesTo(3), isEmpty);
      expect(writesTo(4), isEmpty);

      // Listed last, as skipped.
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      expect(find.text('Skipped (offline)'), findsOneWidget);
      expect(find.text('Skipped (in standby)'), findsOneWidget);
    });

    testWidgets(
      'a unit whose read fails is Failed, listed first, not skipped',
      (tester) async {
        seed(1);
        seed(2);
        // No reply from 3: nothing seeded.
        await openMulti(tester, [pn(1), pn(2), pn(3)]);
        expect(find.text('3 projectors'), findsOneWidget);
        expect(find.text('Read 2 of 3, 1 failed'), findsOneWidget);
        expect(find.text('Retry failed'), findsOneWidget);
        await tapMouse(tester, find.byTooltip('Show the projector list'));
        await tester.pump();
        expect(find.text('Failed, no reply'), findsOneWidget);
        expect(find.text('1 failed, listed first'), findsOneWidget);
      },
    );
  });

  group('values', () {
    testWidgets('equal values read as for one projector', (tester) async {
      for (var i = 1; i <= 3; i++) {
        seed(i, light: 850);
      }
      await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
      expect(find.text('85.0%', findRichText: true), findsOneWidget);
      expect(find.text('Mixed'), findsNothing);
      expect(find.text('Sent when you release the slider'), findsOneWidget);
      expect(find.text('All 3 in Normal at 85.0%'), findsOneWidget);
      expect(stepTooltip('Decrease by 0.1%'), findsWidgets);
    });

    testWidgets('different values read Mixed with the range under it', (
      tester,
    ) async {
      seed(1, light: 620);
      seed(2, light: 785);
      seed(3, light: 700);
      await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
      expect(find.text('Mixed'), findsOneWidget);
      expect(find.text('62.0 to 78.5%'), findsOneWidget);
      expect(
        find.text('Slider sets one value, - / + shift each'),
        findsOneWidget,
      );
      expect(stepTooltip('Decrease each by 0.1%'), findsOneWidget);
      expect(stepTooltip('Increase each by 0.1%'), findsOneWidget);
      expect(find.text('3 different values'), findsOneWidget);
    });

    testWidgets(
      'mixed modes: dashed tiles with counts, a tooltip, no selection',
      (tester) async {
        seed(1);
        seed(2);
        seed(3, mode: '+00101');
        await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
        expect(find.text('Mixed modes, a pick sets it on all'), findsOneWidget);
        expect(dashedTiles(), findsNWidgets(2));
        expect(find.text('2'), findsOneWidget);
        expect(find.text('1'), findsOneWidget);
        for (final mode in ['Normal', 'Eco', 'User 1']) {
          expect(
            find.byWidgetPredicate(
              (w) => w is CustomTooltip && w.message == 'Set $mode on 3',
            ),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets('all in one mode: that tile is selected, no tooltip on it', (
      tester,
    ) async {
      for (var i = 1; i <= 2; i++) {
        seed(i, mode: '+00001', light: 800);
      }
      await openMulti(tester, [pn(1), pn(2)]);
      expect(dashedTiles(), findsNothing);
      expect(find.text('User modes unlock Max light output'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomTooltip && w.message == 'Set Eco on 2',
        ),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomTooltip && w.message == 'Set Normal on 2',
        ),
        findsOneWidget,
      );
      expect(find.text('Limited on 2 projectors (80% in Eco mode)'), findsOne);
      expect(find.text('Fixed at 80% in Eco mode'), findsOneWidget);
    });
  });

  group('writes', () {
    testWidgets('a mode pick sets it on all at once, no confirmation', (
      tester,
    ) async {
      seed(1);
      seed(2, mode: '+00101', light: 300, max: 600);
      await openMulti(tester, [pn(1), pn(2)]);
      expect(dashedTiles(), findsNWidgets(2));

      // What the projectors report once they are in Eco.
      seed(1, mode: '+00001', light: 750);
      seed(2, mode: '+00001', light: 750);
      fake.sentRaw.clear();
      await tapMouse(tester, find.text('Eco'));
      await pumpFor(tester, 300);
      expect(find.byType(Dialog), findsOneWidget, reason: 'nothing to confirm');
      expect(writes(), [
        (ip(1), 'VXX:OPEI1=+00001'),
        (ip(2), 'VXX:OPEI1=+00001'),
      ]);
      // Then each unit's levels for the new mode are read again.
      expect(
        fake.sentRaw.where((c) => c.$2 == 'QVX:LOPI2').map((c) => c.$1),
        unorderedEquals([ip(1), ip(2)]),
      );
      // The solid selected tile, no dashes or counts.
      expect(dashedTiles(), findsNothing);
      expect(find.text('Mixed modes, a pick sets it on all'), findsNothing);
      expect(find.text('75.0%', findRichText: true), findsOneWidget);
    });

    testWidgets('a click on the selected tile does nothing', (tester) async {
      seed(1);
      seed(2);
      await openMulti(tester, [pn(1), pn(2)]);
      fake.sentRaw.clear();
      await tapMouse(tester, find.text('Normal'));
      await pumpFor(tester, 200);
      expect(fake.sentRaw, isEmpty);
    });

    testWidgets('the slider sets one value on all, clamped per unit', (
      tester,
    ) async {
      seed(1, light: 620);
      seed(2, light: 785);
      seed(3, mode: '+00001', light: 700);
      await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
      await pressTrack(tester, 0.95);
      await pumpFor(tester, 200);
      final w1 = writesTo(1);
      expect(w1, hasLength(1));
      expect(writesTo(2), w1, reason: 'one absolute value on every unit');
      expect(w1.single, startsWith('VXX:LOPI2=+009'));
      expect(writesTo(3), ['VXX:LOPI2=+00800'], reason: 'Eco holds at 80%');
      // The Eco unit stopped at 80%, so the card still reads Mixed, from 80%
      // to the value that was set on the others.
      expect(find.text('Mixed'), findsOneWidget);
      expect(find.textContaining('80.0 to 9'), findsOneWidget);
    });

    testWidgets('+ shifts each unit from its own value, one write per unit', (
      tester,
    ) async {
      seed(1, light: 620);
      seed(2, light: 785);
      await openMulti(tester, [pn(1), pn(2)]);
      for (var i = 0; i < 3; i++) {
        await tapMouse(tester, stepButton(1));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(writes(), isEmpty, reason: 'inside the debounce');
      expect(find.text('62.3 to 78.8%'), findsOneWidget);
      await pumpFor(tester, 600);
      expect(writesTo(1), ['VXX:LOPI2=+00623']);
      expect(writesTo(2), ['VXX:LOPI2=+00788']);
    });

    testWidgets('- shifts down the same way', (tester) async {
      seed(1, light: 620);
      seed(2, light: 785);
      await openMulti(tester, [pn(1), pn(2)]);
      await tapMouse(tester, stepButton(0));
      await pumpFor(tester, 600);
      expect(writesTo(1), ['VXX:LOPI2=+00619']);
      expect(writesTo(2), ['VXX:LOPI2=+00784']);
    });

    testWidgets('a pending press goes out before a mode pick', (tester) async {
      seed(1, light: 500);
      seed(2, light: 500);
      await openMulti(tester, [pn(1), pn(2)]);
      await tapMouse(tester, stepButton(1));
      await tapMouse(tester, find.text('Eco'));
      await pumpFor(tester, 600);
      expect(writesTo(1), ['VXX:LOPI2=+00501', 'VXX:OPEI1=+00001']);
      expect(writesTo(2), ['VXX:LOPI2=+00501', 'VXX:OPEI1=+00001']);
    });

    testWidgets(
      'Max light output is locked until every unit is in a User mode',
      (tester) async {
        seed(1);
        seed(2);
        seed(3, mode: '+00101', max: 900);
        await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
        expect(
          find.text('Only when all are in a User mode (1 of 3 are)'),
          findsOneWidget,
        );
        expect(find.text('User modes'), findsOneWidget);
        final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
        expect(sliders[1].onChanged, isNull);

        // A pick into a User mode on all unlocks it.
        for (var i = 1; i <= 3; i++) {
          seed(i, mode: '+00102', light: 500, max: 900);
        }
        await tapMouse(tester, find.text('User 2'));
        await pumpFor(tester, 300);
        expect(find.text('User modes'), findsNothing);
        expect(
          find.text('Ceiling for Light output in this User mode'),
          findsOneWidget,
        );
        expect(
          tester.widgetList<Slider>(find.byType(Slider)).last.onChanged,
          isNotNull,
        );
      },
    );

    testWidgets(
      'Max light output: each unit its own value, one ceiling by the slider',
      (tester) async {
        seed(1, mode: '+00101', light: 700, max: 900);
        seed(2, mode: '+00102', light: 600, max: 850);
        await openMulti(tester, [pn(1), pn(2)]);
        expect(find.text('85.0 to 90.0%'), findsOneWidget);
        expect(
          find.text("Saved in each projector's current mode"),
          findsWidgets,
        );
        await tapMouse(tester, stepButton(3));
        await pumpFor(tester, 600);
        expect(writesTo(1), ['VXX:LOPI3=+00901']);
        expect(writesTo(2), ['VXX:LOPI3=+00851']);
      },
    );

    testWidgets('lowering Max brings the Light output above it down', (
      tester,
    ) async {
      seed(1, mode: '+00101', light: 800, max: 900);
      seed(2, mode: '+00101', light: 500, max: 900);
      await openMulti(tester, [pn(1), pn(2)]);
      await tester.drag(find.byType(Slider).at(1), const Offset(-600, 0));
      await pumpFor(tester, 300);
      expect(writesTo(1), hasLength(1));
      expect(writesTo(1).single, startsWith('VXX:LOPI3='));
      expect(writesTo(2).single, writesTo(1).single);
      // Both Light outputs are now at or under the new ceiling.
      expect(find.textContaining('Limited on'), findsOneWidget);
    });
  });

  group('results', () {
    testWidgets(
      'a failure is one footer summary and Retry failed, no SnackBar',
      (tester) async {
        for (var i = 1; i <= 3; i++) {
          seed(i, light: 600 + i);
        }
        fake.noReply.add(ip(2));
        await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
        await pressTrack(tester, 0.9);
        await pumpFor(tester, 300);
        expect(find.text('Sent to 2 of 3, 1 failed'), findsOneWidget);
        expect(find.text('Retry failed'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('Failed to send: VXX:LOPI2'), findsNothing);
      },
    );

    testWidgets(
      'Retry failed resends the same value to the failed units only',
      (tester) async {
        for (var i = 1; i <= 3; i++) {
          seed(i, light: 600 + 10 * i);
        }
        fake.noReply.add(ip(2));
        await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
        await tapMouse(tester, stepButton(1)); // + shifts each by 0.1
        await pumpFor(tester, 600);
        expect(writesTo(2), ['VXX:LOPI2=+00621']);

        fake.noReply.clear();
        fake.sentRaw.clear();
        await tapMouse(tester, find.text('Retry failed'));
        await pumpFor(tester, 300);
        expect(writes(), [(ip(2), 'VXX:LOPI2=+00621')]);
        expect(find.text('Sent to 1 projector'), findsOneWidget);
        expect(
          find.text('Changes are sent to the projectors right away'),
          findsNothing,
        );
        // The line goes back to the standing note after a few seconds.
        await pumpFor(tester, 4500);
        expect(
          find.text('Changes are sent to the projectors right away'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a refused value reads as refused, in the list and the log', (
      tester,
    ) async {
      seed(1);
      seed(2);
      fake.refuse.add(ip(2));
      await openMulti(tester, [pn(1), pn(2)]);
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 300);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      expect(find.text('Failed, refused'), findsOneWidget);
      final log = container.read(eventLogProvider);
      expect(log, hasLength(1));
      expect(log.single.projectorIp, ip(2));
      expect(log.single.message, contains('Light output'));
      expect(log.single.message, contains('value out of range (ER402)'));
      expect(log.single.message, isNot(contains('panasonic')));
    });

    testWidgets('the list opens collapsed, failed first, skipped last', (
      tester,
    ) async {
      for (var i = 1; i <= 4; i++) {
        seed(i, light: 600);
      }
      fake.noReply.add(ip(3));
      await openMulti(tester, [
        pn(1),
        pn(2),
        pn(3),
        pn(4),
        pn(5, connection: ConnectionStatus.offline),
      ]);
      expect(find.text('Projector'), findsNothing, reason: 'collapsed');
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 300);
      expect(find.text('Projector'), findsNothing, reason: 'not by itself');
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await tester.pump();
      final ys = [
        for (final n in [3, 1, 2, 4, 5])
          tester.getTopLeft(find.textContaining(ip(n), findRichText: true)).dy,
      ];
      expect([...ys]..sort(), ys, reason: 'failed, rest by address, skipped');
      expect(find.text('Failed, no reply'), findsOneWidget);
      expect(find.text('Sent'), findsNWidgets(3));
      expect(find.text('Skipped (offline)'), findsOneWidget);
      expect(find.text('RZ34K '), findsNothing);
    });
  });

  group('wire', () {
    testWidgets('at most 8 commands are on the wire at once', (tester) async {
      fake.latency = const Duration(milliseconds: 80);
      const count = 20;
      for (var i = 1; i <= count; i++) {
        seed(i, light: 500 + i);
      }
      await openMulti(tester, [
        for (var i = 1; i <= count; i++) pn(i),
      ], wait: false);
      await pumpFor(tester, 2500);
      expect(fake.maxInFlight, 8);
      expect(find.byType(Skeleton), findsNothing);

      fake.maxInFlight = 0;
      await pressTrack(tester, 0.9);
      await pumpFor(tester, 2500);
      expect(writes(), hasLength(count));
      expect(fake.maxInFlight, 8);
      expect(
        find.text('Sent to $count projectors'),
        findsOneWidget,
        reason: 'the run finished',
      );
    });

    testWidgets('the footer counts the writes done while sending', (
      tester,
    ) async {
      fake.latency = const Duration(milliseconds: 100);
      for (var i = 1; i <= 12; i++) {
        seed(i);
      }
      await openMulti(tester, [
        for (var i = 1; i <= 12; i++) pn(i),
      ], wait: false);
      await pumpFor(tester, 1500);
      await pressTrack(tester, 0.7);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('Sending to 12 projectors, '), findsOneWidget);
      await pumpFor(tester, 1500);
      expect(find.text('Sent to 12 projectors'), findsOneWidget);
    });

    testWidgets(
      'Escape closes at once and the queue finishes in the background',
      (tester) async {
        fake.latency = const Duration(milliseconds: 100);
        for (var i = 1; i <= 3; i++) {
          seed(i, light: 600);
        }
        fake.noReply.add(ip(3));
        await openMulti(tester, [
          for (var i = 1; i <= 3; i++) pn(i),
        ], wait: false);
        await pumpFor(tester, 1500);
        await pressTrack(tester, 0.8);
        await tester.pump(const Duration(milliseconds: 20));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(MultiBrightnessDialog), findsNothing);

        await pumpFor(tester, 1000);
        expect(tester.takeException(), isNull);
        expect(
          writes().map((w) => w.$1),
          unorderedEquals([ip(1), ip(2), ip(3)]),
        );
        expect(find.byType(SnackBar), findsNothing);
        // The failure is told in the event log, which is where it went.
        final log = container.read(eventLogProvider);
        expect(log, hasLength(1));
        expect(log.single.projectorIp, ip(3));
        expect(log.single.severity, LogSeverity.warning);
        expect(log.single.groupKind?.key, 'brightness-failed');
      },
    );

    testWidgets('a pending press is flushed when the dialog is closed', (
      tester,
    ) async {
      seed(1, light: 500);
      seed(2, light: 500);
      await openMulti(tester, [pn(1), pn(2)]);
      await tapMouse(tester, stepButton(1));
      await tapMouse(tester, find.byIcon(Icons.close));
      await pumpFor(tester, 400);
      expect(writesTo(1), ['VXX:LOPI2=+00501']);
      expect(writesTo(2), ['VXX:LOPI2=+00501']);
    });
  });

  group('clicks', () {
    testWidgets(
      'the second click of a double click on the list toggle does nothing',
      (tester) async {
        seed(1);
        seed(2);
        await openMulti(tester, [pn(1), pn(2)]);
        await tapMouse(tester, find.byTooltip('Show the projector list'));
        await tester.pump(const Duration(milliseconds: 150));
        await tapMouse(tester, find.byTooltip('Hide the projector list'));
        await tester.pump();
        expect(find.text('Projector'), findsOneWidget, reason: 'still open');
        await pumpFor(tester, 600);
        await tapMouse(tester, find.byTooltip('Hide the projector list'));
        await tester.pump();
        expect(find.text('Projector'), findsNothing);
      },
    );

    testWidgets('a click on a tile just after opening picks nothing', (
      tester,
    ) async {
      seed(1);
      seed(2);
      await openMulti(tester, [pn(1), pn(2)], wait: false);
      await pumpFor(tester, 100);
      await tapMouse(tester, find.text('Eco'));
      await pumpFor(tester, 100);
      expect(writes(), isEmpty);
      await pumpFor(tester, 600);
      await tapMouse(tester, find.text('Eco'));
      await pumpFor(tester, 100);
      expect(writes(), hasLength(2));
    });
  });

  group('layout', () {
    testWidgets('the value slot keeps its size between a value and Mixed', (
      tester,
    ) async {
      seed(1, light: 620);
      seed(2, light: 785);
      await openMulti(tester, [pn(1), pn(2)]);
      expect(find.text('Mixed'), findsOneWidget);
      final mixed = tester.getRect(valueSlot(0));
      final mixedHeading = tester.getRect(find.text('Light output'));
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 200);
      expect(find.text('Mixed'), findsNothing);
      expect(tester.getRect(valueSlot(0)), mixed);
      expect(tester.getRect(find.text('Light output')), mixedHeading);
      expect(mixed.width, 100);
    });

    testWidgets('Retry failed appears without moving anything', (tester) async {
      seed(1);
      seed(2);
      fake.noReply.add(ip(2));
      await openMulti(tester, [pn(1), pn(2)]);
      final button = find.text('Retry failed', skipOffstage: false);
      final before = tester.getRect(button);
      final footerBefore = tester.getRect(
        find.text('Changes are sent to the projectors right away'),
      );
      await pressTrack(tester, 0.5);
      await pumpFor(tester, 300);
      expect(find.text('Sent to 1 of 2, 1 failed'), findsOneWidget);
      expect(tester.getRect(button), before);
      expect(
        tester.getTopLeft(find.text('Sent to 1 of 2, 1 failed')),
        footerBefore.topLeft,
      );
    });

    testWidgets('one height while loading, filled and with the list open', (
      tester,
    ) async {
      fake.latency = const Duration(milliseconds: 100);
      for (var i = 1; i <= 12; i++) {
        seed(i, light: 500 + 7 * i);
      }
      await openMulti(tester, [
        for (var i = 1; i <= 12; i++) pn(i),
      ], wait: false);
      final loading = dialogRect(tester);
      await pumpFor(tester, 1500);
      expect(dialogRect(tester), loading);
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await tester.pump();
      expect(dialogRect(tester), loading);
      expect(loading.width, 560);
      expect(loading.height, 690);

      // Opening it scrolls the body so the card's header is at the top.
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scroll.position.pixels, greaterThan(0));
      expect(find.text('Light output'), findsWidgets);
    });

    testWidgets('the cards fit the frame without scrolling while closed', (
      tester,
    ) async {
      for (var i = 1; i <= 3; i++) {
        seed(i, light: 500 + 100 * i);
      }
      await openMulti(tester, [for (var i = 1; i <= 3; i++) pn(i)]);
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scroll.position.maxScrollExtent, 0);
    });

    testWidgets('fits 800 x 600, the body scrolls', (tester) async {
      for (var i = 1; i <= 12; i++) {
        seed(i, light: 500 + 9 * i);
      }
      await openMulti(tester, [
        for (var i = 1; i <= 12; i++) pn(i),
      ], size: const Size(800, 600));
      expect(tester.takeException(), isNull);
      final r = dialogRect(tester);
      expect(r.width, lessThanOrEqualTo(560));
      expect(r.height, lessThanOrEqualTo(600));
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tapMouse(tester, find.byTooltip('Show the projector list'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(dialogRect(tester), r);
    });

    testWidgets('the light theme builds', (tester) async {
      seed(1, light: 620);
      seed(2, light: 785, mode: '+00101');
      await openMulti(tester, [pn(1), pn(2)], theme: AppTheme.lightTheme);
      expect(tester.takeException(), isNull);
      expect(find.text('Mixed'), findsOneWidget);
      expect(dashedTiles(), findsNWidgets(2));
    });
  });
}
