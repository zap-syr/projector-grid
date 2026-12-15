import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _a = ProjectorNode(
  id: 'a',
  name: 'PRJ-01',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);
const _b = ProjectorNode(
  id: 'b',
  name: 'PRJ-02',
  ipAddress: '10.0.0.2',
  x: 200,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);

Finder _key(String k) => find.byKey(ValueKey(k));

/// The icon button inside the toggle or button with key [k].
Finder _iconIn(String k) =>
    find.descendant(of: _key(k), matching: find.byType(IconButton));

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:EDBI0': 'EDBI0=+00001',
      'QID': 'PT-RQ35K',
      'QGL': '1',
      'QGR': '1',
      'QVX:ELWI0': 'ELWI0=+00192',
      'QVX:ERWI0': 'ERWI0=+00192',
      'QJI': '000,000,000,000',
    });
  });

  Future<void> pump(
    WidgetTester tester, {
    bool pair = false,
    Size size = const Size(1920, 1080),
  }) async {
    tester.view.physicalSize = size;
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
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('the canvas card header', () {
    testWidgets('the Markers and Auto test pattern toggles are 34 px squares', (
      tester,
    ) async {
      await pump(tester);
      for (final k in ['edge-blend-markers', 'edge-blend-auto-pattern']) {
        await expectRingedButton(
          tester,
          _iconIn(k),
          radius: 8,
          face: const Size(34, 34),
        );
      }
    }, variant: windows);

    testWidgets('Reset all edges is a circle', (tester) async {
      await pump(tester);
      final reset = _key('edge-blend-reset');
      expect(reset, findsOneWidget);
      await expectRingedButton(
        tester,
        reset,
        radius: 20,
        face: const Size(40, 40),
      );
    }, variant: windows);

    testWidgets('Swap projectors is a circle in pair mode', (tester) async {
      await pump(tester, pair: true);
      final swap = find.ancestor(
        of: find.byIcon(Icons.swap_horiz),
        matching: find.byType(IconButton),
      );
      expect(swap, findsOneWidget);
      await expectRingedButton(
        tester,
        swap,
        radius: 20,
        face: const Size(40, 40),
      );
    }, variant: windows);

    testWidgets('the arrangement button of a narrow card wears the ring', (
      tester,
    ) async {
      await pump(tester, pair: true, size: const Size(800, 600));
      final arrangement = _key('edge-blend-arrangement');
      expect(arrangement, findsOneWidget);
      expect(find.byType(IconButton), findsWidgets);
      final button = find.descendant(
        of: arrangement,
        matching: find.byType(IconButton),
      );
      final target = button.evaluate().isEmpty ? arrangement : button;
      expect(target.evaluate().first.widget, isA<IconButton>());
      await expectRingedButton(
        tester,
        target,
        radius: 20,
        face: const Size(40, 40),
        stationary: false,
      );
    }, variant: windows);
  });

  group('Retry of a projector that does not reply', () {
    setUp(
      () => fake.rawResponsesByIp[_b.ipAddress] = {
        for (final q in edgeBlendQueries()) q: null,
      },
    );

    testWidgets('1280 x 800: a labelled pill on one line, its ring uncut', (
      tester,
    ) async {
      await pump(tester, pair: true, size: const Size(1280, 800));
      final retry = find.widgetWithText(FilledButton, 'Retry');
      expect(retry, findsOneWidget);
      await expectRingedButton(
        tester,
        retry,
        radius: RingFocus.buttonRadius,
        height: 32,
        stationary: false,
      );
      expect(tester.getSize(find.text('Retry')).height, lessThan(24));
    }, variant: windows);

    testWidgets('800 x 600: the box is too narrow for the label, the icon '
        'alone stands in, its ring uncut', (tester) async {
      await pump(tester, pair: true, size: const Size(800, 600));
      expect(find.widgetWithText(FilledButton, 'Retry'), findsNothing);
      expect(find.text('Retr'), findsNothing);
      final retry = find.ancestor(
        of: find.byIcon(Icons.refresh),
        matching: find.byType(IconButton),
      );
      expect(retry, findsOneWidget);
      expect(tester.widget<IconButton>(retry).tooltip, 'Retry');
      await expectRingedButton(
        tester,
        retry,
        radius: 20,
        face: const Size(40, 40),
        stationary: false,
      );
    }, variant: windows);
  });
}
