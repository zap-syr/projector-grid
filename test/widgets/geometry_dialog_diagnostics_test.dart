import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_diagnostics_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/warp_diagnostics_notice.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _ip = '10.0.0.1';
const _reason = 'Free Grid is not available for this model yet';

const _node = ProjectorNode(
  id: '1',
  name: 'PT-RZ34K',
  ipAddress: _ip,
  x: 0,
  y: 0,
);

/// The diagnostics strip of the Geometry Correction dialog: only for a model
/// whose row is in the table but whose free grid format the app does not
/// understand, in every mode, without moving the tiles or the footer.
void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() {
    fake = FakeProtocolService()..rawResponses['QID'] = 'PT-RZ34K';
  });

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      container.dispose();
    });
  }

  Future<void> open(
    WidgetTester tester, {
    String? mids,
    int mode = 0,
    bool settleAll = true,
  }) async {
    fake.rawResponses['QVX:MIDS1'] = mids;
    fake.rawResponses['QVX:GMMI0'] = 'GMMI0=+0000$mode';
    container = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    container.read(workspaceProvider.notifier).setNodes([_node]);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: GeometryCorrectionDialog(node: _node)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    if (settleAll) await tester.pumpAndSettle();
  }

  final tilesKey = find.byKey(const ValueKey('geometry-mode-tiles'));
  final strip = find.byType(WarpDiagnosticsStrip);

  Finder tileOf(String label) => find.byWidgetPredicate(
    (w) => w is ModeTile && w.label == label,
    description: 'tile $label',
  );

  List<String> tileLabels(WidgetTester tester) => [
    for (final t in tester.widgetList<ModeTile>(find.byType(ModeTile))) t.label,
  ];

  group('which models get the strip', () {
    dialogTest('diagnostics strip shows only for an unsupported-format model', (
      tester,
    ) async {
      // A row in the table whose neutral table the format cannot hold.
      await open(tester, mids: 'MIDS1=0024:00:30');
      expect(strip, findsOneWidget);
      expect(find.text(_reason), findsOneWidget);
      expect(tileLabels(tester), isNot(contains('Free Grid')));
      expect(
        tester.getSize(strip).height,
        warpDiagnosticsNoticeHeight,
        reason: '36 px',
      );
      expect(find.text('Save diagnostics...'), findsWidgets);
    });

    dialogTest('a supported row: the Free Grid tile, no strip', (tester) async {
      await open(tester, mids: 'MIDS1=0028:00:26');
      expect(strip, findsNothing);
      expect(tileLabels(tester), contains('Free Grid'));
    });

    dialogTest('no MIDS1 reply: no strip and no tile', (tester) async {
      await open(tester, mids: null);
      expect(strip, findsNothing);
      expect(tileLabels(tester), isNot(contains('Free Grid')));
    });

    dialogTest('a model that is not in the table: no strip, no tile', (
      tester,
    ) async {
      await open(tester, mids: 'MIDS1=0027:00:26');
      expect(strip, findsNothing);
      expect(tileLabels(tester), isNot(contains('Free Grid')));
    });

    dialogTest('an older model without a MIDS1 reply: the Free Grid tile', (
      tester,
    ) async {
      fake.rawResponses['QID'] = 'PT-RZ770';
      await open(tester, mids: null);
      expect(strip, findsNothing);
      expect(tileLabels(tester), contains('Free Grid'));
      expect(fake.sentBinary, isEmpty);
      expect(fake.sentCommands, isEmpty);
    });

    dialogTest('an RW730 without a MIDS1 reply: no tile, no strip', (
      tester,
    ) async {
      fake.rawResponses['QID'] = 'PT-RW730';
      await open(tester, mids: null);
      expect(strip, findsNothing);
      expect(tileLabels(tester), isNot(contains('Free Grid')));
    });

    dialogTest('a model with no memories (FF 8B): no strip', (tester) async {
      // 0010 has a supported format; its first read answers "not available".
      fake.warpFor(_ip);
      await open(tester, mids: 'MIDS1=0010:00:26');
      expect(strip, findsNothing);
      await tester.tap(tileOf('Free Grid'));
      await tester.pumpAndSettle();
      expect(strip, findsNothing);
      expect(tileLabels(tester), isNot(contains('Free Grid')));
    });

    dialogTest('nothing is sent to the projector until the button is pressed', (
      tester,
    ) async {
      await open(tester, mids: 'MIDS1=0024:00:30');
      expect(fake.sentBinary, isEmpty);
      expect(fake.sentCommands, isEmpty);
    });
  });

  group('layout', () {
    dialogTest('tile row and footer keep their place across modes with the '
        'strip', (tester) async {
      await open(tester, mids: 'MIDS1=0024:00:30');
      Rect rect(Finder f) => tester.getRect(f);
      final tiles = rect(tilesKey);
      final footer = rect(find.byType(DialogFooter));
      final notice = rect(strip);
      expect(
        notice.top - tiles.bottom,
        8,
        reason: '8 px between the tiles and the strip',
      );
      expect(notice.left, tiles.left, reason: 'the tile row\'s insets');
      expect(notice.right, tiles.right);

      for (final label in [
        'Keystone',
        'Curved Correction',
        'Corner Correction',
        'Off',
      ]) {
        await tester.tap(tileOf(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(rect(tilesKey), tiles, reason: label);
        expect(rect(find.byType(DialogFooter)), footer, reason: label);
        expect(rect(strip), notice, reason: label);
        expect(strip, findsOneWidget);
        expect(tester.takeException(), isNull, reason: label);
      }
    });

    dialogTest('strip appears without moving the tiles when MIDS1 arrives '
        'late', (tester) async {
      fake.holdRaw[_ip] = Completer<void>();
      await open(tester, mids: 'MIDS1=0024:00:30', settleAll: false);
      await tester.pump(const Duration(milliseconds: 100));
      // Still the skeleton: no strip yet.
      expect(strip, findsNothing);
      final tiles = tester.getRect(tilesKey);
      final footer = tester.getRect(find.byType(DialogFooter));

      fake.holdRaw[_ip]!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(strip, findsOneWidget);
      expect(tester.getRect(tilesKey), tiles);
      expect(tester.getRect(find.byType(DialogFooter)), footer);
    });

    dialogTest('the strip and the tiles appear in the same frame', (
      tester,
    ) async {
      fake.holdRaw[_ip] = Completer<void>();
      await open(tester, mids: 'MIDS1=0024:00:30', settleAll: false);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(ModeTile), findsNothing);
      expect(strip, findsNothing);
      fake.holdRaw[_ip]!.complete();
      // One frame after the replies: both are there, or neither.
      var frames = 0;
      while (frames < 20) {
        await tester.pump(const Duration(milliseconds: 16));
        frames++;
        final tiles = find.byType(ModeTile).evaluate().isNotEmpty;
        final stripShown = strip.evaluate().isNotEmpty;
        expect(stripShown, tiles, reason: 'frame $frames');
        if (tiles) break;
      }
      expect(strip, findsOneWidget);
    });

    dialogTest('a supported model keeps the old gap and has no strip in any '
        'mode', (tester) async {
      await open(tester, mids: 'MIDS1=0028:00:26');
      final tiles = tester.getRect(tilesKey);
      await tester.tap(tileOf('Keystone'));
      await tester.pumpAndSettle();
      expect(strip, findsNothing);
      expect(tester.getRect(tilesKey), tiles);
    });
  });

  group('the notice (UI-R-21)', () {
    Widget host(WarpDiagnosticsState state) => MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: SizedBox(
          width: 900,
          child: WarpDiagnosticsStrip(state: state, onSave: () {}),
        ),
      ),
    );

    String shown(WidgetTester tester) => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((s) => s.startsWith('Free Grid'));

    testWidgets('notice keeps the reason after a save and after a failure', (
      tester,
    ) async {
      await tester.pumpWidget(host(const WarpDiagnosticsIdle()));
      expect(shown(tester), _reason);
      final width = tester.getSize(find.byType(TextButton)).width;

      await tester.pumpWidget(
        host(const WarpDiagnosticsSaved(r'C:\logs\warp-diagnostics-RZ34K.txt')),
      );
      expect(
        shown(tester),
        '$_reason, diagnostics saved to warp-diagnostics-RZ34K.txt',
      );
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);

      await tester.pumpWidget(
        host(const WarpDiagnosticsFailed('Projector busy, try again')),
      );
      final failed = shown(tester);
      expect(
        failed,
        '$_reason, could not save diagnostics: Projector busy, try again',
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      final colour = tester.widget<Text>(find.text(failed)).style!.color;
      expect(
        colour,
        Theme.of(tester.element(find.text(failed))).colorScheme.error,
      );

      // Never a full stop at the end, and the button keeps its label and its
      // width in every state that is not reading.
      for (final state in <WarpDiagnosticsState>[
        const WarpDiagnosticsIdle(),
        const WarpDiagnosticsSaved('a.txt'),
        const WarpDiagnosticsFailed('Projector busy, try again'),
      ]) {
        await tester.pumpWidget(host(state));
        expect(shown(tester), isNot(endsWith('.')));
        expect(find.text('Save diagnostics...'), findsWidgets);
        expect(tester.getSize(find.byType(TextButton)).width, width);
        expect(tester.getSize(find.byType(WarpDiagnosticsStrip)).height, 36);
      }
    });

    testWidgets('a line that does not fit is cut and has the whole text in a '
        'tooltip; one that fits has none', (tester) async {
      await tester.pumpWidget(host(const WarpDiagnosticsIdle()));
      expect(find.byType(CustomTooltip), findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: WarpDiagnosticsStrip(
                state: const WarpDiagnosticsFailed(
                  'a reason that is long enough to cut the line short',
                ),
                onSave: () {},
              ),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(
        find.textContaining('could not save diagnostics'),
      );
      expect(text.overflow, TextOverflow.ellipsis);
      expect(
        tester.widget<CustomTooltip>(find.byType(CustomTooltip)).message,
        text.data,
      );
    });
  });
}
