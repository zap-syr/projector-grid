import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// Writes (`VXX:`) answer as scripted, but only once [hold] is completed: a
/// resend that is still on the wire.
class _HoldFake extends FakeProtocolService {
  Completer<void>? hold;

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final reply = await super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    );
    final h = hold;
    if (cmd.startsWith('VXX:') && h != null) await h.future;
    return reply;
  }
}

/// UI-R-154 to UI-R-156: Retry says it is sending and keeps the keyboard
/// focus off the controls that write; a failure line explains itself; a mode
/// switch that failed puts the card back.
void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  late _HoldFake fake;

  setUp(() => fake = _HoldFake());

  const pastDebounce = Duration(milliseconds: 600);
  const normal = 'Changes are sent to the projector right away';
  const light501 = 'VXX:LOPI2=+00501';
  const eco = 'VXX:OPEI1=+00001';
  const dialogFocusKey = ValueKey('brightness-dialog-focus');

  Future<void> pumpSingle(
    WidgetTester tester, {
    ThemeData? theme,
    String mode = '+00000',
    Size size = const Size(1280, 900),
    ConnectionStatus status = ConnectionStatus.connected,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    fake.rawResponses.addAll({
      'QVX:OPEI1': 'OPEI1=$mode',
      'QVX:LOPI2': 'LOPI2=+00500',
      'QVX:LOPI3': 'LOPI3=+00800',
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: BrightnessControlDialog(
              node: ProjectorNode(
                id: '1',
                name: 'P',
                ipAddress: '10.0.0.1',
                x: 0,
                y: 0,
                connectionStatus: status,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder stepButton(int i) => find.byType(StepButton).at(i);

  Future<void> mouseTap(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  Future<void> pressLight(WidgetTester tester) async {
    await mouseTap(tester, stepButton(1));
    await tester.pump(pastDebounce);
  }

  List<String> writes() => [
    for (final (_, cmd) in fake.sentRaw)
      if (cmd.startsWith('VXX:')) cmd,
  ];

  Finder retry(String label) => find.widgetWithText(TextButton, label);

  bool retryShown(WidgetTester tester, String label) => tester
      .widgetList<Visibility>(
        find.ancestor(of: retry(label), matching: find.byType(Visibility)),
      )
      .first
      .visible;

  Future<void> tabToRetry(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      if (FocusManager.instance.primaryFocus?.debugLabel == 'Retry') return;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    fail('Tab never reached Retry');
  }

  void expectFocusOnRetry() => expect(
    FocusManager.instance.primaryFocus?.debugLabel,
    'Retry',
    reason: 'the focus stays on Retry',
  );

  void expectFocusOnDialog() {
    final f = FocusManager.instance.primaryFocus;
    expect(f, isNotNull);
    expect(f!.context!.widget.key, dialogFocusKey);
  }

  Future<void> hover(WidgetTester tester, Finder f) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    // The mouse is already known to the binding from the taps before.
    await mouse.moveTo(tester.getCenter(f));
    await tester.pump();
  }

  group('one projector: Retry while sending (UI-R-154, UI-R-155)', () {
    testWidgets('the line says Sending again, Retry stays enabled and focused', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      await tabToRetry(tester);

      fake.hold = Completer<void>();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes(), [light501, light501]);
      expect(find.text('Sending again'), findsOneWidget);
      expect(find.text('Not sent: no reply'), findsNothing);
      // The spinner of the working tone is in the footer.
      expect(
        find.descendant(
          of: find.byType(DialogFooter),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      // Retry is neither grey nor gone, and still has the focus.
      expect(retryShown(tester, 'Retry'), isTrue);
      expect(tester.widget<TextButton>(retry('Retry')).onPressed, isNotNull);
      expectFocusOnRetry();

      // Enter during the send sends nothing more.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(pastDebounce);
      expect(writes(), [light501, light501]);

      // The outcome: failed again, the line is back and Retry keeps the focus.
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(find.text('Sending again'), findsNothing);
      expectFocusOnRetry();

      // So Enter retries again; this time it goes through.
      fake.rawResponses.remove(light501);
      fake.hold = Completer<void>();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes(), [light501, light501, light501]);
      expectFocusOnRetry();
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 100));

      // Sent: Retry goes, and the focus is on the dialog, not on a control.
      expect(find.text(normal), findsOneWidget);
      expect(retryShown(tester, 'Retry'), isFalse);
      expectFocusOnDialog();

      // A further Enter or Space sends nothing.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(pastDebounce);
      expect(writes(), [light501, light501, light501]);
    });

    testWidgets('a mouse click on Retry hides it during the send (UI-R-158)', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      expect(retryShown(tester, 'Retry'), isTrue);
      final slot = tester.getRect(retry('Retry'));

      fake.hold = Completer<void>();
      await mouseTap(tester, retry('Retry'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Sending again'), findsOneWidget);
      expect(retryShown(tester, 'Retry'), isFalse);
      // Its place is kept, so nothing beside it moves.
      expect(tester.getRect(retry('Retry')), slot);

      // Failed again: Retry is back.
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(retryShown(tester, 'Retry'), isTrue);

      // A click while it goes through: hidden, then gone for good.
      fake.rawResponses.remove(light501);
      fake.hold = Completer<void>();
      // Past the press lock of a double click.
      await tester.pump(const Duration(milliseconds: 600));
      await mouseTap(tester, retry('Retry'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(retryShown(tester, 'Retry'), isFalse);
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(normal), findsOneWidget);
      expect(retryShown(tester, 'Retry'), isFalse);
    });

    testWidgets('the footer keeps its rect while sending', (tester) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      final footer = tester.getRect(find.byType(DialogFooter));
      final button = tester.getRect(retry('Retry'));
      fake.hold = Completer<void>();
      await mouseTap(tester, retry('Retry'));
      expect(find.text('Sending again'), findsOneWidget);
      expect(tester.getRect(find.byType(DialogFooter)), footer);
      expect(tester.getRect(retry('Retry')), button);
      fake.hold!.complete();
      await tester.pump(pastDebounce);
    });
  });

  group('one projector: the failure line explains itself (UI-R-156)', () {
    testWidgets('the tooltip of a Light output failure says what and why', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      await hover(tester, find.text('Not sent: no reply'));
      expect(find.text('Light output 50.1% not sent'), findsOneWidget);
      expect(find.text('The projector did not answer'), findsOneWidget);
    });

    testWidgets('the bubble is anchored on the text, not the empty footer', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      final text = tester.getRect(find.text('Not sent: no reply'));
      final button = tester.getRect(retry('Retry'));

      // The empty footer between the text and Retry shows nothing.
      final gap = Offset((text.right + button.left) / 2, text.center.dy);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(gap);
      await tester.pump();
      expect(find.text('Light output 50.1% not sent'), findsNothing);

      // Over the text: title and detail, the arrow on the text.
      await mouse.moveTo(text.center);
      await tester.pump();
      final title = find.text('Light output 50.1% not sent');
      expect(title, findsOneWidget);
      expect(find.text('The projector did not answer'), findsOneWidget);
      final bubble = tester.getRect(title);
      expect(bubble.bottom, lessThan(text.top));
      expect((bubble.center.dx - text.center.dx).abs(), lessThan(120));
      expect(bubble.left, lessThan(text.right));
    });

    testWidgets('the tooltip of a refused value uses the range wording', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[light501] = 'ER402';
      await pressLight(tester);
      await hover(tester, find.text('Not sent: value out of range (ER402)'));
      expect(find.text('Light output 50.1% not sent'), findsOneWidget);
      expect(
        find.text(
          "The value is out of range for the projector's current mode or limit",
        ),
        findsOneWidget,
      );
    });

    testWidgets('the tooltip of a mode failure names the mode', (tester) async {
      await pumpSingle(tester);
      fake.rawResponses[eco] = null;
      await mouseTap(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 300));
      await hover(tester, find.text('Not sent: no reply'));
      expect(find.text('Operating mode Eco not sent'), findsOneWidget);
      expect(find.text('The projector did not answer'), findsOneWidget);
    });

    testWidgets('a failed mode switch puts back the mode the projector '
        'reports and its cap', (tester) async {
      await pumpSingle(tester);
      expect(find.text('Sent when you release the slider'), findsOneWidget);
      fake.rawResponses[eco] = null;
      await mouseTap(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Not sent: no reply'), findsOneWidget);
      // Still Normal: no Eco cap, no hatched Max 80%.
      expect(find.text('Limited to 80% in Eco mode'), findsNothing);
      expect(find.text('Max 80%'), findsNothing);
      expect(find.text('Sent when you release the slider'), findsOneWidget);
      expect(find.text('Only in User 1, 2 or 3 mode'), findsOneWidget);
    });

    testWidgets('a mode the projector reports other than the one asked wins', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[eco] = null;
      // It did take another mode meanwhile: User 1, with its own Max.
      fake.rawResponses['QVX:OPEI1'] = 'OPEI1=+00101';
      await mouseTap(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ceiling for Light output in this User mode'), findsOne);
      expect(find.text('Limited to 80% in Eco mode'), findsNothing);
    });

    testWidgets('when the mode cannot be read either, it stays as it was', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[eco] = null;
      fake.rawResponses['QVX:OPEI1'] = null;
      await mouseTap(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(find.text('Limited to 80% in Eco mode'), findsNothing);
      expect(find.text('Sent when you release the slider'), findsOneWidget);
    });

    testWidgets('a press kept during a failed switch is dropped, not sent', (
      tester,
    ) async {
      await pumpSingle(tester);
      fake.rawResponses[eco] = null;
      fake.hold = Completer<void>();
      await mouseTap(tester, find.text('Eco'));
      // While the switch is on the wire: Light + is kept for the new levels.
      await mouseTap(tester, stepButton(1));
      await tester.pump(pastDebounce);
      fake.hold!.complete();
      fake.hold = null;
      await tester.pump(const Duration(milliseconds: 300));
      expect(writes(), [eco]);
      expect(find.text('50.0%', findRichText: true), findsWidgets);
      expect(find.text('50.1%', findRichText: true), findsNothing);
    });
  });

  group('the failure line tooltip stays inside the dialog (UI-R-161)', () {
    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      for (final size in const [Size(800, 600), Size(1280, 900)]) {
        for (final status in [
          ConnectionStatus.connected,
          ConnectionStatus.unauthorized,
        ]) {
          testWidgets(
            'failure line tooltip stays inside the dialog: '
            '${theme.brightness.name}, ${size.width.toInt()}, ${status.name}',
            (tester) async {
              await pumpSingle(
                tester,
                theme: theme,
                size: size,
                status: status,
              );
              fake.rawResponses[light501] = null;
              await pressLight(tester);
              final line = status == ConnectionStatus.unauthorized
                  ? 'Not sent: wrong login'
                  : 'Not sent: no reply';
              await hover(tester, find.text(line));
              expect(find.byType(TooltipBubble), findsOneWidget);
              final surface = tester.getRect(
                find
                    .descendant(
                      of: find.byType(Dialog),
                      matching: find.byType(PhysicalShape),
                    )
                    .first,
              );
              final bubble = tester.getRect(find.byType(TooltipBubble));
              // The 8 px inset the step buttons' bubbles keep.
              expect(bubble.left, greaterThanOrEqualTo(surface.left + 8));
              expect(bubble.right, lessThanOrEqualTo(surface.right - 8));
            },
          );
        }
      }
    }
  });

  group('the light theme', () {
    testWidgets('the failure and working tones render with the theme', (
      tester,
    ) async {
      await pumpSingle(tester, theme: AppTheme.lightTheme);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      expect(find.text('Not sent: no reply'), findsOneWidget);
      final icon = tester.widget<Icon>(find.byIcon(Icons.error_outline));
      final scheme = Theme.of(tester.element(find.byType(DialogFooter)))
          .colorScheme;
      expect(icon.color, scheme.error);

      fake.hold = Completer<void>();
      await mouseTap(tester, retry('Retry'));
      expect(find.text('Sending again'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      fake.hold!.complete();
      await tester.pump(pastDebounce);
      expect(tester.takeException(), isNull);
    });
  });

  group('several projectors: Retry failed and the focus (UI-R-155)', () {
    ProjectorNode pn(int n) => ProjectorNode(
      id: 'n$n',
      name: 'RZ34K',
      ipAddress: '192.168.0.$n',
      x: 0,
      y: 0,
      connectionStatus: ConnectionStatus.connected,
      powerStatus: PowerStatus.on,
    );

    testWidgets('a mouse click on Retry failed hides it during the send, '
        'it is gone after success (UI-R-158)', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final n in [1, 2]) {
        fake.rawResponsesByIp['192.168.0.$n'] = {
          'QVX:OPEI1': 'OPEI1=+00000',
          'QVX:LOPI2': 'LOPI2=+00500',
          'QVX:LOPI3': 'LOPI3=+01000',
        };
      }
      fake.rawResponsesByIp['192.168.0.2']![light501] = null;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        MultiBrightnessDialog(nodes: [pn(1), pn(2)]),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      for (var t = 0; t < 600; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await mouseTap(tester, stepButton(1));
      await tester.pump(pastDebounce);
      await tester.pump(const Duration(milliseconds: 300));
      expect(retryShown(tester, 'Retry failed'), isTrue);

      fake.hold = Completer<void>();
      await mouseTap(tester, retry('Retry failed'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Sending to 1 projector, 0 done'), findsOneWidget);
      expect(retryShown(tester, 'Retry failed'), isFalse);

      // Failed again: it comes back.
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 300));
      expect(retryShown(tester, 'Retry failed'), isTrue);

      // Goes through: hidden while sending, gone after.
      fake.rawResponsesByIp['192.168.0.2']!.remove(light501);
      fake.hold = Completer<void>();
      // Past the press lock of a double click.
      await tester.pump(const Duration(milliseconds: 600));
      await mouseTap(tester, retry('Retry failed'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(retryShown(tester, 'Retry failed'), isFalse);
      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 300));
      expect(retryShown(tester, 'Retry failed'), isFalse);
    });

    testWidgets('the button stays during the send, and the focus ends on the '
        'dialog, not on a control', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final n in [1, 2]) {
        fake.rawResponsesByIp['192.168.0.$n'] = {
          'QVX:OPEI1': 'OPEI1=+00000',
          'QVX:LOPI2': 'LOPI2=+00500',
          'QVX:LOPI3': 'LOPI3=+01000',
        };
      }
      fake.rawResponsesByIp['192.168.0.2']![light501] = null;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        MultiBrightnessDialog(nodes: [pn(1), pn(2)]),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      for (var t = 0; t < 600; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Light + on both; the second projector does not answer.
      await mouseTap(tester, stepButton(1));
      await tester.pump(pastDebounce);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sent to 1 of 2, 1 failed'), findsOneWidget);
      expect(retryShown(tester, 'Retry failed'), isTrue);
      final sent = writes().length;

      await tabToRetry(tester);
      fake.rawResponsesByIp['192.168.0.2']!.remove(light501);
      fake.hold = Completer<void>();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes().length, sent + 1);
      // During the send the button is still there and still focused.
      expect(find.text('Sending to 1 projector, 0 done'), findsOneWidget);
      expect(retryShown(tester, 'Retry failed'), isTrue);
      expectFocusOnRetry();

      // Enter during the send sends nothing more.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(pastDebounce);
      expect(writes().length, sent + 1);

      fake.hold!.complete();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Sent to 1 projector'), findsOneWidget);
      expect(retryShown(tester, 'Retry failed'), isFalse);
      expectFocusOnDialog();

      // A further Enter or Space sends nothing.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(pastDebounce);
      expect(writes().length, sent + 1);
    });
  });
}
