import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_edit_state.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_view.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_session_state.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/free_grid_edit_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/fake_warp_projector.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/warp_tables.dart';

const _id = '1';
const _ip = '10.0.0.1';

const _node = ProjectorNode(
  id: _id,
  name: 'PT-RZ770',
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
}

/// A 3 x 3 grid table: the centre point [dx] px right of its place.
WarpTable _gridTable(WarpModelCaps caps, {double dx = 0}) =>
    tableFromControlGrid(
      setControlPosition(
        WarpControlGrid.identity(
          columns: 3,
          rows: 3,
          panelWidth: caps.panelWidth,
          panelHeight: caps.panelHeight,
        ),
        {4},
        x: caps.panelWidth / 2 + dx,
        rangeX: caps.movableRangeX,
        rangeY: caps.movableRangeY,
      ),
      caps.geometry,
    );

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  final older = lookupWarpModelCaps('6e_00_26')!;
  final newer = lookupWarpModelCaps('001c_00_26')!;

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() => fake = FakeProtocolService());

  FakeWarpProjector projector() => fake.warpFor(_ip);

  void seed(WarpModelCaps caps, WarpSlot slot, WarpTable table) {
    final e = encodeTable(table, WarpEncoding.triple, caps.bits);
    projector().setBlock(
      warpTypeCode(caps.fullBase, slot),
      Uint8List.fromList([...e.head, ...e.points]),
    );
  }

  void beOlder() {
    fake.rawResponses['QID'] = 'PT-RZ770';
    fake.rawResponses['QVX:MIDS1'] = null;
    projector()
      ..tableBases = olderModelTableBases[older.id]
      ..keepsStoredValues = false;
  }

  void beNewer() {
    fake.rawResponses['QID'] = 'PT-RQ25K';
    fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0028:00:26';
  }

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      // What the editor sent last goes out before the app is gone.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      container.dispose();
    });
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// Opens the dialog of a projector that is in PC-1.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
  }) async {
    projector().mode = 3;
    container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        warpBackupStoreProvider.overrideWithValue(_MemoryBackups()),
      ],
    );
    container.read(workspaceProvider.notifier).setNodes([_node]);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const GeometryCorrectionDialog(node: _node),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Future<void> fromMenu(WidgetTester tester, String entry) async {
    await tester.tap(find.byKey(const ValueKey('free-grid-memory-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('free-grid-menu-$entry')));
    await tester.pumpAndSettle();
  }

  Future<void> reset(WidgetTester tester) async {
    await fromMenu(tester, 'reset');
    await tester.tap(find.text('Reset PC-1'));
    await settle(tester);
  }

  group('the stored time it does not keep', () {
    dialogTest('the caption goes by the table', (tester) async {
      beOlder();
      seed(older, WarpSlot.pc1, _gridTable(older, dx: 40));
      await open(tester);
      expect(find.text('Stored'), findsOneWidget);
      expect(find.text('Not stored yet'), findsNothing);
      await tester.tap(find.text('PC-2'));
      await settle(tester);
      expect(find.text('Not stored yet'), findsOneWidget);
      expect(find.text('Stored'), findsNothing);
    });

    dialogTest('an empty memory is stored after a write', (tester) async {
      beOlder();
      await open(tester);
      expect(find.text('Not stored yet'), findsOneWidget);
      await reset(tester);
      expect(projector().saves, [0xE1]);
      expect(find.text('Stored'), findsOneWidget);
      // And the footer has nothing to report.
      expect(find.textContaining('did not keep'), findsNothing);
      expect(
        find.text('Edits show on the projector live, Store keeps them in PC-1'),
        findsOneWidget,
      );
      expect(
        container.read(eventLogProvider).first.severity,
        LogSeverity.success,
      );
    });

    dialogTest('on a newer model a memory without a time is as ever', (
      tester,
    ) async {
      beNewer();
      seed(newer, WarpSlot.pc1, _gridTable(newer, dx: 40));
      projector().keepsStoredValues = false;
      await open(tester);
      expect(find.text('Not stored yet'), findsOneWidget);
      await reset(tester);
      expect(find.text('Not stored yet'), findsOneWidget);
      expect(
        find.text(
          'PC-1 is stored, but the projector did not keep its stored time or '
          'grid size. Reload to check.',
        ),
        findsOneWidget,
      );
    });
  });

  group('the grid size it does not keep', () {
    final link = find.byKey(const ValueKey('free-grid-edit-closest'));

    WarpSessionState session() => container.read(warpEditSessionProvider(_id));
    FreeGridEditState edit() => container.read(freeGridEditProvider(_id));
    FreeGridEdit editor() => container.read(freeGridEditProvider(_id).notifier);

    List<Uint8List> writes() => [
      for (final f in projector().frames)
        if (f.length > 9 && f[2] == 0xA9 && f[3] == 0xC0) f,
    ];

    dialogTest('the editor opens with the size the table has', (tester) async {
      beOlder();
      seed(
        older,
        WarpSlot.pc1,
        tableFromControlGrid(shakenGrid(older, 9, 7), older.geometry),
      );
      await open(tester);
      expect(edit().current!.columns, 9);
      expect(edit().current!.rows, 7);
      expect(session().readOnly, isFalse);
      expect(link, findsNothing);
    });

    dialogTest('no size fits: the closest grid is edited only when agreed to', (
      tester,
    ) async {
      beOlder();
      seed(older, WarpSlot.pc1, bentTable(older));
      await open(tester);
      final stored = projector().blockOf(0x42);

      // The stored shape is shown, there is nothing to edit.
      expect(
        find.textContaining(
          'No grid size fits the stored shape.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(edit().hasGrid, isFalse);
      editor()
        ..resize(columns: 5, rows: 5)
        ..selectAll()
        ..nudge(10, 0);
      await settle(tester);
      expect(edit().hasGrid, isFalse);

      // Cancel changes nothing.
      final closest = freeGridClosest(session());
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('Edit the closest grid of PC-1?'), findsOneWidget);
      expect(
        find.textContaining(
          'The canvas shows a grid of ${closest.size} points, up to '
          '${closest.difference} off the stored shape',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'The live preview shows this grid',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Store replaces the shape in PC-1',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(session().readOnlyReason, WarpReadOnlyReason.closestGrid);

      // Agreed: the grid is there, still nothing is sent.
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit this grid'));
      await settle(tester);
      expect(edit().hasGrid, isTrue);
      expect(edit().unstored, isFalse);
      expect(link, findsNothing);
      expect(
        find.textContaining(
          'Closest grid, up to ${closest.difference} off. Store replaces the '
          'shape.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(writes(), isEmpty);

      // The first edit goes to the live preview, the memory stays.
      editor()
        ..clickPoint(0, add: false)
        ..nudge(5, 5);
      await settle(tester);
      expect(writes(), isNotEmpty);
      expect(projector().saves, isEmpty);
      expect(projector().blockOf(0x42), stored);
      editor().discardChanges();
      await settle(tester);
    });

    dialogTest('the footer says the shape is only shown, until agreed to', (
      tester,
    ) async {
      final shown = find.text('PC-1 is shown as it is stored');
      final live = find.text(
        'Edits show on the projector live, Store keeps them in PC-1',
      );
      beOlder();
      seed(older, WarpSlot.pc1, bentTable(older));
      await open(tester);
      expect(shown, findsOneWidget);
      expect(live, findsNothing);
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit this grid'));
      await settle(tester);
      expect(shown, findsNothing);
      expect(live, findsOneWidget);
    });

    dialogTest('a compact window has the link in its footer', (tester) async {
      beOlder();
      seed(older, WarpSlot.pc1, bentTable(older));
      await open(tester, size: const Size(800, 590));
      final warning = find.byKey(const ValueKey('free-grid-footer-warning'));
      final text = find.descendant(of: warning, matching: find.byType(Text));
      expect(
        tester.widget<Text>(text.first).data,
        'No grid size fits the stored shape.',
      );
      expect(
        tester.renderObject<RenderParagraph>(text.first).didExceedMaxLines,
        isFalse,
      );
      final footer = tester.getRect(warning);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Edit this grid'));
      await settle(tester);
      expect(edit().hasGrid, isTrue);
      expect(
        tester.widget<Text>(text.first).data,
        startsWith('Closest grid, up to '),
      );
      expect(
        tester.renderObject<RenderParagraph>(text.first).didExceedMaxLines,
        isFalse,
      );
      expect(tester.getRect(warning).height, footer.height);
    });

    dialogTest('a newer model keeps its note and its 3 x 3 grid', (
      tester,
    ) async {
      beNewer();
      seed(newer, WarpSlot.pc1, bentTable(newer));
      projector().keepsStoredValues = false;
      await open(tester);
      expect(edit().current!.columns, 3);
      expect(link, findsNothing);
      expect(
        find.textContaining(
          'A 3 x 3 grid cannot hold this detail, editing replaces it.',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });
  });

  group('the Restore question', () {
    for (final (what, dx, none) in [
      ('a neutral table goes back to no correction', 0.0, true),
      ('a correction is stored as it was', 40.0, false),
    ]) {
      dialogTest(what, (tester) async {
        beOlder();
        seed(older, WarpSlot.pc1, _gridTable(older, dx: dx));
        await open(tester);
        await reset(tester);
        await fromMenu(tester, 'restore');
        expect(
          find.textContaining('PC-1 goes back to no correction'),
          none ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('PC-1 is stored as it was on'),
          none ? findsNothing : findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      });
    }
  });
}
