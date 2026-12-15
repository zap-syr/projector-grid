import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_diagnostics_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/warp_diagnostics_notice.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _ip = '10.0.0.1';

// An RQ25K: 3840 x 2400, movable range 1200, 3-byte tables.
final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

const _node = ProjectorNode(
  id: '1',
  name: 'PT-RQ25K',
  ipAddress: _ip,
  x: 0,
  y: 0,
);

/// Backups in memory: real file reads never finish under a widget test's
/// fake clock.
class _MemoryBackups extends WarpBackupStore {
  _MemoryBackups() : super(Directory('unused'));

  final Map<(String, WarpSlot), WarpBackup> saved = {};

  @override
  Future<WarpBackup?> load(String projectorKey, WarpSlot slot) async =>
      saved[(projectorKey, slot)];

  @override
  Future<void> save(WarpBackup backup) async =>
      saved[(backup.projectorKey, backup.slot)] = backup;

  @override
  Future<void> delete(String projectorKey, WarpSlot slot) async =>
      saved.remove((projectorKey, slot));
}

WarpTable _gridTable({int columns = 3, int rows = 3}) {
  final grid = setControlPosition(
    WarpControlGrid.identity(
      columns: columns,
      rows: rows,
      panelWidth: _caps.panelWidth,
      panelHeight: _caps.panelHeight,
    ),
    {(columns * rows) ~/ 2},
    x: _caps.panelWidth / 2,
    rangeX: _caps.movableRangeX,
    rangeY: _caps.movableRangeY,
  );
  return tableFromControlGrid(grid, _caps.geometry);
}

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('Free Grid', () {
    late FakeProtocolService fake;
    late ProviderContainer container;

    setUp(() {
      fake = FakeProtocolService();
      fake.rawResponses['QID'] = 'PT-RQ25K';
      fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0028:00:26';
    });

    /// A widget test that ends with the app gone: the workspace's poll timer
    /// belongs to the container.
    void gridTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        await body(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        container.dispose();
      }, variant: windows);
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Future<void> openFreeGrid(WidgetTester tester) async {
      final encoded = encodeTable(
        _gridTable(),
        WarpEncoding.triple,
        _caps.bits,
      );
      fake
          .warpFor(_ip)
          .setBlock(
            warpTypeCode(_caps.fullBase, WarpSlot.pc1),
            Uint8List.fromList([...encoded.head, ...encoded.points]),
          );
      fake.warpFor(_ip).mode = 3;
      container = ProviderContainer(
        overrides: [
          protocolServiceProvider.overrideWithValue(fake),
          warpBackupStoreProvider.overrideWithValue(_MemoryBackups()),
        ],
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
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) =>
                          const GeometryCorrectionDialog(node: _node),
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
      await settle(tester);
    }

    gridTest('1/2 and 2x are 24 px pills in the size row', (tester) async {
      await openFreeGrid(tester);
      for (final k in ['free-grid-half', 'free-grid-double']) {
        await expectRingedButton(
          tester,
          _key(k),
          radius: 12,
          height: 24,
          stationary: false,
        );
      }
    });

    gridTest('Store to PC-1 wears the pill ring once something is edited', (
      tester,
    ) async {
      await openFreeGrid(tester);
      await tester.tap(_key('free-grid-double'));
      await settle(tester);
      await expectRingedButton(
        tester,
        _key('free-grid-store'),
        radius: RingFocus.buttonRadius,
        height: 32,
        stationary: false,
      );
    });

    gridTest('Try again after a failed read wears the pill ring', (
      tester,
    ) async {
      fake.warpFor(_ip).failFrame(0, 0x8C);
      await openFreeGrid(tester);
      expect(_key('free-grid-try-again'), findsOneWidget);
      await expectRingedButton(
        tester,
        _key('free-grid-try-again'),
        radius: RingFocus.buttonRadius,
        height: 32,
        stationary: false,
      );
    });
  });

  group('the diagnostics strip', () {
    testWidgets('Save diagnostics wears the pill ring, hugging the strip end', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 640,
                child: WarpDiagnosticsStrip(
                  state: const WarpDiagnosticsIdle(),
                  onSave: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await expectRingedButton(
        tester,
        find.byType(TextButton),
        radius: 12,
        height: 24,
      );
    }, variant: windows);

    testWidgets('a reading strip has no focusable button', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 640,
                child: WarpDiagnosticsStrip(
                  state: const WarpDiagnosticsReading(),
                  onSave: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNull,
      );
      expect(await tabOnto(tester, find.byType(TextButton), limit: 3), isFalse);
      expect(shownRingCount(tester), 0);
    }, variant: windows);
  });
}
