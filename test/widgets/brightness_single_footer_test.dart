import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// The footer of the dialog for one projector tells a failed send inline (with
/// Retry), never in a SnackBar.
void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  late FakeProtocolService fake;

  setUp(() => fake = FakeProtocolService());

  const pastDebounce = Duration(milliseconds: 600);
  const normal = 'Changes are sent to the projector right away';

  // Light output + presses 50.0 -> 50.1; Max + presses 80.0 -> 80.1.
  const light501 = 'VXX:LOPI2=+00501';
  const max801 = 'VXX:LOPI3=+00801';

  Future<void> pumpDialog(
    WidgetTester tester, {
    String mode = '+00000',
    int lopi2 = 500,
    int lopi3 = 800,
    ConnectionStatus status = ConnectionStatus.connected,
    bool awaitLoad = true,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    fake.rawResponses.addAll({
      'QVX:OPEI1': 'OPEI1=$mode',
      'QVX:LOPI2': 'LOPI2=+${lopi2.toString().padLeft(5, '0')}',
      'QVX:LOPI3': 'LOPI3=+${lopi3.toString().padLeft(5, '0')}',
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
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
    if (awaitLoad) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Finder stepButton(int i) => find.byType(StepButton).at(i);

  Future<void> mouseTap(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  /// A + press on Light output, sent after the debounce.
  Future<void> pressLight(WidgetTester tester) async {
    await mouseTap(tester, stepButton(1));
    await tester.pump(pastDebounce);
  }

  Future<void> pressMax(WidgetTester tester) async {
    await mouseTap(tester, stepButton(3));
    await tester.pump(pastDebounce);
  }

  List<String> writes() => [
    for (final (_, cmd) in fake.sentRaw)
      if (cmd.startsWith('VXX:')) cmd,
  ];

  Finder retry() => find.widgetWithText(TextButton, 'Retry');

  bool retryShown(WidgetTester tester) {
    final v = tester.widgetList<Visibility>(
      find.ancestor(of: retry(), matching: find.byType(Visibility)),
    );
    return v.first.visible;
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(BrightnessControlDialog)),
      );

  group('a failed send is told in the footer', () {
    testWidgets('a failed Light output send shows Not sent, no reply', (
      tester,
    ) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(find.text(normal), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(retryShown(tester), isTrue);
    });

    testWidgets('a refused Light output send shows the ER402 reason', (
      tester,
    ) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = 'ER402';
      await pressLight(tester);
      expect(find.text('Not sent: value out of range (ER402)'), findsOneWidget);
      expect(retryShown(tester), isTrue);
    });

    testWidgets('a wrong login shows Not sent, wrong login, without Retry', (
      tester,
    ) async {
      await pumpDialog(tester, status: ConnectionStatus.unauthorized);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      expect(find.text('Not sent: wrong login'), findsOneWidget);
      // Sending again with the same login cannot help.
      expect(retryShown(tester), isFalse);
    });

    testWidgets('a failed Max light output send is told too', (tester) async {
      await pumpDialog(tester, mode: '+00101');
      fake.rawResponses[max801] = 'ER402';
      await pressMax(tester);
      expect(find.text('Not sent: value out of range (ER402)'), findsOneWidget);
    });

    testWidgets('no SnackBar on a send failure', (tester) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('Failed to send'), findsNothing);
    });

    testWidgets('a failed mode switch is told, without Retry', (tester) async {
      await pumpDialog(tester);
      fake.rawResponses['VXX:OPEI1=+00001'] = null;
      await mouseTap(tester, find.text('Eco'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(retryShown(tester), isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('Retry', () {
    testWidgets('resends the last requested value and the footer recovers', (
      tester,
    ) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      expect(writes(), [light501]);

      fake.rawResponses.remove(light501);
      await mouseTap(tester, retry());
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes(), [light501, light501]);
      expect(find.text(normal), findsOneWidget);
      expect(find.text('Not sent: no reply'), findsNothing);
      expect(retryShown(tester), isFalse);
    });

    testWidgets('sends the value shown now, not an older one', (tester) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      // A newer press still waiting in the debounce is what Retry sends.
      await mouseTap(tester, stepButton(1));
      fake.rawResponses.remove(light501);
      await mouseTap(tester, retry());
      await tester.pump(pastDebounce);
      expect(writes(), [light501, 'VXX:LOPI2=+00502']);
    });

    testWidgets('with both Max and Light failed sends Max first', (
      tester,
    ) async {
      await pumpDialog(tester, mode: '+00101');
      fake.rawResponses[light501] = null;
      fake.rawResponses[max801] = null;
      await pressLight(tester);
      await pressMax(tester);
      expect(writes(), [light501, max801]);

      fake.rawResponses.remove(light501);
      fake.rawResponses.remove(max801);
      fake.sentRaw.clear();
      await mouseTap(tester, retry());
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes(), [max801, light501]);
      expect(find.text(normal), findsOneWidget);
    });

    testWidgets('a double click on Retry sends once', (tester) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      fake.sentRaw.clear();

      // The send fails again, so Retry is still under the pointer for the
      // second click, 400 ms later: inside the 500 ms double click of Windows.
      await mouseTap(tester, retry());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(retry(), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      expect(writes(), [light501]);

      // A click after the interval goes through.
      await tester.pump(const Duration(milliseconds: 200));
      await mouseTap(tester, retry());
      await tester.pump(const Duration(milliseconds: 50));
      expect(writes(), [light501, light501]);
    });

    testWidgets('a Retry that fails again keeps the line and Retry', (
      tester,
    ) async {
      await pumpDialog(tester);
      fake.rawResponses[light501] = null;
      await pressLight(tester);
      await mouseTap(tester, retry());
      await tester.pump(const Duration(milliseconds: 100));
      expect(writes(), [light501, light501]);
      expect(find.text('Not sent: no reply'), findsOneWidget);
      expect(retryShown(tester), isTrue);
      // Free to be pressed again once the lock of the double click is over.
      await tester.pump(pastDebounce);
      final button = tester.widget<TextButton>(retry());
      expect(button.onPressed, isNotNull);
    });
  });

  testWidgets('the next successful send clears the failure line', (
    tester,
  ) async {
    await pumpDialog(tester);
    fake.rawResponses[light501] = null;
    await pressLight(tester);
    expect(find.text('Not sent: no reply'), findsOneWidget);

    // 50.2 goes through.
    await pressLight(tester);
    expect(find.text('Not sent: no reply'), findsNothing);
    expect(find.text(normal), findsOneWidget);
    expect(retryShown(tester), isFalse);
  });

  testWidgets('a Light success after a Max failure keeps the line and Retry '
      'for Max', (tester) async {
    await pumpDialog(tester, mode: '+00101');
    fake.rawResponses[max801] = null;
    await pressMax(tester);
    expect(find.text('Not sent: no reply'), findsOneWidget);

    // Light output 50.1 goes through, Max never reached the projector.
    await pressLight(tester);
    expect(find.text('Not sent: no reply'), findsOneWidget);
    expect(find.text(normal), findsNothing);
    expect(retryShown(tester), isTrue);

    // Retry sends only Max.
    fake.rawResponses.remove(max801);
    fake.sentRaw.clear();
    await mouseTap(tester, retry());
    await tester.pump(const Duration(milliseconds: 100));
    expect(writes(), [max801]);
    expect(find.text(normal), findsOneWidget);
    expect(retryShown(tester), isFalse);
  });

  testWidgets('a mode switch clears the failure line', (tester) async {
    await pumpDialog(tester);
    fake.rawResponses[light501] = null;
    await pressLight(tester);
    expect(find.text('Not sent: no reply'), findsOneWidget);

    await mouseTap(tester, find.text('Eco'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Not sent: no reply'), findsNothing);
    expect(find.text(normal), findsOneWidget);
    expect(retryShown(tester), isFalse);
  });

  testWidgets('the newest failure replaces the older line', (tester) async {
    await pumpDialog(tester, mode: '+00101');
    fake.rawResponses[light501] = null;
    fake.rawResponses[max801] = 'ER402';
    await pressLight(tester);
    expect(find.text('Not sent: no reply'), findsOneWidget);
    await pressMax(tester);
    expect(find.text('Not sent: no reply'), findsNothing);
    expect(find.text('Not sent: value out of range (ER402)'), findsOneWidget);
  });

  testWidgets('the footer keeps its height in normal, loading and failure', (
    tester,
  ) async {
    await pumpDialog(tester, awaitLoad: false);
    Size footerSize() => tester.getSize(find.byType(DialogFooter));
    Offset footerTop() => tester.getTopLeft(find.byType(DialogFooter));

    // First frame: still loading.
    expect(find.text('Reading current values from the projector'), findsOne);
    final loading = footerSize();

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(normal), findsOneWidget);
    final normalSize = footerSize();
    final normalTop = footerTop();

    fake.rawResponses[light501] = 'ER402';
    await pressLight(tester);
    expect(find.text('Not sent: value out of range (ER402)'), findsOne);
    expect(retryShown(tester), isTrue);

    expect(loading.height, normalSize.height);
    expect(footerSize(), normalSize);
    expect(footerTop(), normalTop);
    // The message is cut, never wrapped: one line in every state.
    final text = tester.renderObject<RenderParagraph>(
      find.text('Not sent: value out of range (ER402)'),
    );
    expect(text.didExceedMaxLines, isFalse);
  });

  testWidgets('the Retry button keeps one place whether shown or not', (
    tester,
  ) async {
    await pumpDialog(tester);
    final before = tester.getRect(retry());
    fake.rawResponses[light501] = null;
    await pressLight(tester);
    expect(tester.getRect(retry()), before);
  });

  testWidgets('the failure is still written to the event log', (tester) async {
    await pumpDialog(tester);
    fake.rawResponses[light501] = 'ER402';
    await pressLight(tester);
    final log = containerOf(tester).read(eventLogProvider);
    expect(log, hasLength(1));
    expect(log.single.projectorIp, '10.0.0.1');
    expect(log.single.message, contains('Light output 50.1%'));
    expect(log.single.message, contains('value out of range (ER402)'));
  });

  testWidgets('a failure after the dialog is closed is logged too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    fake.rawResponses.addAll({
      'QVX:OPEI1': 'OPEI1=+00000',
      'QVX:LOPI2': 'LOPI2=+00500',
      'QVX:LOPI3': 'LOPI3=+00800',
      light501: null,
    });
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
                  builder: (_) => const BrightnessControlDialog(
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
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final container = containerOf(tester);
    await mouseTap(tester, stepButton(1));
    // The cross sends the press that is still waiting, and the dialog is gone
    // before the answer comes.
    await mouseTap(tester, find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BrightnessControlDialog), findsNothing);
    expect(container.read(eventLogProvider), hasLength(1));
  });
}
