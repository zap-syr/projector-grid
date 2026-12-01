import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_edit_state.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_editing.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/free_grid_edit_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _id = '1';
const _ip = '10.0.0.1';
const _mids = 'MIDS1=0028:00:26';

// A 4K model: 3840 x 2400, movable range 1200.
final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

WarpControlGrid _identity() => WarpControlGrid.identity(
  columns: 3,
  rows: 3,
  panelWidth: _caps.panelWidth,
  panelHeight: _caps.panelHeight,
);

Uint8List _blockOf(WarpTable table) {
  final e = encodeTable(table, WarpEncoding.triple, _caps.bits);
  return Uint8List.fromList([...e.head, ...e.points]);
}

void expectOffset(WarpControlGrid g, int i, double dx, double dy) {
  expect(g.offsetAt(i).dx, closeTo(dx, 1e-6));
  expect(g.offsetAt(i).dy, closeTo(dy, 1e-6));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer c;

  setUp(() {
    fake = FakeProtocolService()..rawResponses['QVX:MIDS1'] = _mids;
    fake.warpFor(_ip).mode = 3;
    fake
        .warpFor(_ip)
        .setBlock(
          warpTypeCode(_caps.fullBase, WarpSlot.pc1),
          _blockOf(tableFromControlGrid(_identity(), _caps.geometry)),
        );
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        warpBackupStoreProvider.overrideWithValue(
          WarpBackupStore(
            Directory(
              '${configDir().path}${Platform.pathSeparator}warp_backups',
            ),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.read(workspaceProvider.notifier).setNodes([node(_id)]);
  });

  WarpEditSession session() => c.read(warpEditSessionProvider(_id).notifier);
  FreeGridEdit edit() => c.read(freeGridEditProvider(_id).notifier);
  FreeGridEditState state() => c.read(freeGridEditProvider(_id));

  Future<void> opened() async {
    c.listen(warpEditSessionProvider(_id), (_, _) {});
    c.listen(freeGridEditProvider(_id), (_, _) {});
    await session().open();
  }

  /// A drag of point [point] by ([dx], [dy]) panel px, in one move.
  void drag(int point, double dx, double dy, {bool end = true}) {
    edit().beginDrag(point, add: false);
    edit().dragTo(dx, dy);
    if (end) edit().endDrag();
  }

  test('starts from the grid the session read', () async {
    await opened();
    final s = state();
    expect(s.hasGrid, isTrue);
    expect(s.current, same(s.base));
    expect(s.unstored, isFalse);
    expect(s.selection.isEmpty, isTrue);
    expect(s.canUndo, isFalse);
  });

  test('a drag is one history step and moves every selected point', () async {
    await opened();
    edit().clickPoint(0, add: false);
    edit().clickPoint(4, add: true);
    drag(4, 30, 10);

    final s = state();
    expect(s.unstored, isTrue);
    expect(s.history.undoStack.length, 1);
    expect(s.drag, isNull);
    expectOffset(s.current!, 0, 30, 10);
    expectOffset(s.current!, 4, 30, 10);
    expect(s.selection.points, {0, 4});
    expect(s.selection.last, 4);

    edit().undo();
    expect(state().unstored, isFalse);
    expect(state().selection.points, {0, 4}, reason: 'selection is kept');
    edit().redo();
    expect(state().unstored, isTrue);
  });

  test('dragging an unselected point selects it first', () async {
    await opened();
    edit().clickPoint(0, add: false);
    drag(5, 8, 0);
    expect(state().selection.points, {5});
    expectOffset(state().current!, 0, 0, 0);
    expectOffset(state().current!, 5, 8, 0);
  });

  test(
    'the shared delta stops at the movable range of the first point',
    () async {
      await opened();
      edit().clickPoint(0, add: false);
      edit().clickPoint(1, add: true);
      // Point 0 is at x 0: it may go 1200 px left, and so may point 1.
      drag(0, -5000, 0, end: false);
      expect(state().drag!.dx, closeTo(-1200, 1e-6));
      expect(state().current!.xAt(0), closeTo(-1200, 1e-6));
      expect(
        state().current!.xAt(1),
        closeTo(_caps.panelWidth / 2 - 1200, 1e-6),
      );
      edit().endDrag();
    },
  );

  test('cancelling a drag puts the points back with no history step', () async {
    await opened();
    drag(4, 50, 50, end: false);
    expect(state().unstored, isTrue);
    edit().cancelDrag();
    expect(state().unstored, isFalse);
    expect(state().drag, isNull);
    expect(state().history.canUndo, isFalse);
  });

  test('a drag that moves nothing adds no step', () async {
    await opened();
    drag(4, 0, 0);
    expect(state().history.canUndo, isFalse);
  });

  test('nudges, typed values and reset positions are one step each', () async {
    await opened();
    edit().nudge(1, 0);
    expect(state().history.undoStack.length, 0, reason: 'no selection');
    edit().selectPoint(4);
    edit().nudge(1, 0);
    edit().nudge(10, 0);
    expect(state().current!.offsetAt(4).dx, closeTo(11, 1e-6));
    expect(state().history.undoStack.length, 2);

    edit().applyField(FreeGridField.offsetY, -7);
    expect(state().current!.offsetAt(4).dy, closeTo(-7, 1e-6));
    // Same value again: nothing changes, no step.
    edit().applyField(FreeGridField.offsetY, -7);
    expect(state().history.undoStack.length, 3);

    edit().resetSelected();
    expect(state().unstored, isFalse);
    expect(state().history.undoStack.length, 4);
    for (var i = 0; i < 4; i++) {
      edit().undo();
    }
    expect(state().unstored, isFalse);
    expect(state().history.canUndo, isFalse);
  });

  test('mirror adds the partners to the selection', () async {
    await opened();
    // Horizontal: the corner's partner is the other corner of its row.
    edit().selectPoint(0);
    edit().nudge(10, 0);
    final steps = state().history.undoStack.length;
    edit().mirror(horizontal: true);
    expect(state().selection.points, {0, 2});
    expect(state().selection.last, 0);
    expect(state().history.undoStack.length, steps + 1);
    expectOffset(state().current!, 2, -10, 0);

    // The next nudge moves both sides together.
    edit().nudge(0, 5);
    expectOffset(state().current!, 0, 10, 5);
    expectOffset(state().current!, 2, -10, 5);

    // Vertical: the partner is in the last row.
    edit().selectPoint(0);
    edit().mirror(horizontal: false);
    expect(state().selection.points, {0, 6});
    expectOffset(state().current!, 6, 10, -5);

    // A partner that is selected already stays one selected point.
    edit().clickPoint(0, add: false);
    edit().clickPoint(2, add: true);
    edit().mirror(horizontal: true);
    expect(state().selection.points, {0, 2});

    // A point on the axis is its own partner and adds nothing.
    edit().selectPoint(3);
    edit().nudge(4, 0);
    final before = state().history.undoStack.length;
    edit().mirror(horizontal: false);
    expect(state().selection.points, {3});
    expect(state().history.undoStack.length, before);
    edit().clickPoint(1, add: true);
    edit().mirror(horizontal: false);
    expect(state().selection.points, {3, 1, 7});
  });

  test('mirror takes the most recently selected point as the source', () async {
    await opened();
    edit().selectPoint(5);
    edit().nudge(10, 0);
    // 3 is selected first and 5 last: 3 is copied from 5 (the lower index
    // used to win).
    edit().clickPoint(3, add: false);
    edit().clickPoint(5, add: true);
    edit().mirror(horizontal: true);
    expectOffset(state().current!, 5, 10, 0);
    expectOffset(state().current!, 3, -10, 0);

    // The other way round: 3 last, 5 is copied from 3.
    edit().selectPoint(3);
    edit().nudge(-4, 0);
    edit().clickPoint(5, add: false);
    edit().clickPoint(3, add: true);
    expect(state().selection.last, 3);
    edit().mirror(horizontal: true);
    expectOffset(state().current!, 3, -14, 0);
    expectOffset(state().current!, 5, 14, 0);

    // Vertical, with the higher index last: 0 is copied from 6.
    edit().selectPoint(6);
    edit().nudge(0, -8);
    edit().clickPoint(0, add: false);
    edit().clickPoint(6, add: true);
    edit().mirror(horizontal: false);
    expectOffset(state().current!, 0, 0, 8);
  });

  test('discard goes back to the grid as read, and can be undone', () async {
    await opened();
    drag(4, 40, 0);
    edit().discardChanges();
    expect(state().unstored, isFalse);
    expect(state().history.undoStack.length, 2);
    edit().undo();
    expect(state().unstored, isTrue);
    expect(state().current!.offsetAt(4).dx, closeTo(40, 1e-6));
  });

  test('a read of the memory clears edits, selection and history', () async {
    await opened();
    drag(4, 40, 0);
    await session().reload();
    final s = state();
    expect(s.unstored, isFalse);
    expect(s.selection.isEmpty, isTrue);
    expect(s.history.canUndo, isFalse);
  });

  test(
    'a store keeps the history and makes the edits the stored grid',
    () async {
      await opened();
      drag(4, 40, 0);
      final grid = state().current!;
      await session().store(
        tableFromControlGrid(grid, _caps.geometry),
        gridColumns: 3,
        gridRows: 3,
        grid: grid,
      );
      final s = state();
      expect(s.unstored, isFalse);
      expect(s.base, same(grid));
      expect(s.history.canUndo, isTrue);
      expect(s.selection.points, {4});
      // Undo after a store is an edit against the stored grid again.
      edit().undo();
      expect(state().unstored, isTrue);
    },
  );

  test('QA-022 a drag that goes on while a Store runs is not lost', () async {
    await opened();
    edit().beginDrag(4, add: false);
    edit().dragTo(100, 0);
    final stored = state().current!;

    // Store pressed while the mouse still holds the drag.
    fake.holdBinary[_ip] = Completer<void>();
    final store = session().store(
      tableFromControlGrid(stored, _caps.geometry),
      gridColumns: 3,
      gridRows: 3,
      grid: stored,
    );
    await Future<void>.delayed(Duration.zero);
    // The moves after it are refused, as every edit is while it writes; what
    // was moved before stays, as one history step.
    edit().dragTo(300, 0);
    expect(state().current, same(stored));
    edit().endDrag();
    expect(state().drag, isNull);
    expect(state().history.undoStack, hasLength(1));
    fake.holdBinary.remove(_ip)!.complete();
    await store;

    final s = state();
    expect(s.current, same(stored));
    expect(s.base, same(stored));
    expect(s.unstored, isFalse);
    expect(s.history.canUndo, isTrue);
  });

  test('edits are refused while the session writes', () async {
    await opened();
    final grid = state().current!;
    final writing = session().store(
      tableFromControlGrid(grid, _caps.geometry),
      gridColumns: 3,
      gridRows: 3,
    );
    edit().selectPoint(4);
    edit().nudge(1, 0);
    expect(state().unstored, isFalse);
    expect(state().selection.isEmpty, isTrue);
    await writing;
  });

  test('the window close puts the stored table back and logs it', () async {
    await opened();
    drag(4, 40, 0);
    await c.read(warpWindowCloseGuardProvider).settle();
    final rows = c
        .read(eventLogProvider)
        .where((e) => e.severity == LogSeverity.warning)
        .toList();
    expect(rows, hasLength(1));
    expect(
      rows.single.message,
      'Proj 1 (10.0.0.1): changes to PC-1 were not stored and were '
      'discarded',
    );
    expect(fake.warpFor(_ip).saves, isEmpty);
  });

  test('the window close does nothing without unstored edits', () async {
    await opened();
    expect(edit().needsCloseSettle(), isFalse);
    drag(4, 40, 0);
    expect(edit().needsCloseSettle(), isTrue);
    edit().undo();
    expect(edit().needsCloseSettle(), isFalse);
  });
}
