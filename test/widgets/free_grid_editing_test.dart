import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/services/warp_transfer.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_edit_state.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_editing.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/free_grid_edit_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_controls_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_painter.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/fake_warp_projector.dart';
import '../helpers/test_config_dir.dart';

const _id = '1';
const _ip = '10.0.0.1';
const _mids = 'MIDS1=0028:00:26';

// An RQ25K: 3840 x 2400, movable range 1200, 3-byte tables.
final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

const _node = ProjectorNode(
  id: _id,
  name: 'PT-RQ25K',
  ipAddress: _ip,
  x: 0,
  y: 0,
);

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

/// What the workspace behind the dialog does with Ctrl+Z.
class _WorkspaceUndo extends Intent {
  const _WorkspaceUndo();
}

/// And its Ctrl+A (Cmd+A on a Mac), which selects every card.
class _WorkspaceSelectAll extends Intent {
  const _WorkspaceSelectAll();
}

/// A 3 x 3 grid table: the centre point [dx] px right of its place.
WarpTable _gridTable({double dx = 0}) {
  final grid = setControlPosition(
    WarpControlGrid.identity(
      columns: 3,
      rows: 3,
      panelWidth: _caps.panelWidth,
      panelHeight: _caps.panelHeight,
    ),
    {4},
    x: _caps.panelWidth / 2 + dx,
    rangeX: _caps.movableRangeX,
    rangeY: _caps.movableRangeY,
  );
  return tableFromControlGrid(grid, _caps.geometry);
}

void _seed(FakeProtocolService fake, WarpSlot slot, WarpTable table) {
  final e = encodeTable(table, WarpEncoding.triple, _caps.bits);
  fake
      .warpFor(_ip)
      .setBlock(
        warpTypeCode(_caps.fullBase, slot),
        Uint8List.fromList([...e.head, ...e.points]),
      );
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;
  var workspaceUndos = 0;

  setUp(() {
    fake = FakeProtocolService();
    fake.rawResponses['QID'] = 'PT-RQ25K';
    fake.rawResponses['QVX:MIDS1'] = _mids;
    workspaceUndos = 0;
  });

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      // What the editor sent last (a cursor waiting for the projector, a
      // throttled preview) goes out before the app is gone.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      debugDefaultTargetPlatformOverride = null;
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

  /// Opens the dialog on a 3 x 3 memory PC-1 (a flat one unless [table]),
  /// the projector in it. The page behind has an undo shortcut of its own.
  Future<void> open(
    WidgetTester tester, {
    WarpTable? table,
    Size size = const Size(1920, 1080),
  }) async {
    if (fake.warpFor(_ip).tableBases == null) {
      _seed(fake, WarpSlot.pc1, table ?? _gridTable());
    }
    fake.warpFor(_ip).mode = 3;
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
          home: Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.keyZ, control: true):
                  _WorkspaceUndo(),
              SingleActivator(LogicalKeyboardKey.keyA, control: true):
                  _WorkspaceSelectAll(),
              SingleActivator(LogicalKeyboardKey.keyA, meta: true):
                  _WorkspaceSelectAll(),
            },
            child: Actions(
              actions: {
                _WorkspaceUndo: CallbackAction<_WorkspaceUndo>(
                  onInvoke: (_) {
                    workspaceUndos++;
                    return null;
                  },
                ),
                _WorkspaceSelectAll: CallbackAction<_WorkspaceSelectAll>(
                  onInvoke: (_) {
                    container.read(workspaceProvider.notifier).selectAll();
                    return null;
                  },
                ),
              },
              child: Focus(
                autofocus: true,
                child: Builder(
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
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  /// The projector is an older model, PT-[name], with empty memories.
  void beOlderModel(String name, String id) {
    fake.rawResponses['QID'] = 'PT-$name';
    fake.rawResponses['QVX:MIDS1'] = null;
    fake.warpFor(_ip)
      ..blocks.clear()
      ..keepsStoredValues = false
      ..tableBases = olderModelTableBases[id];
  }

  // ---------------------------------------------------------------- finders

  final paintFinder = find.byKey(const ValueKey('free-grid-paint'));
  final storeButton = find.byKey(const ValueKey('free-grid-store'));
  final dialog = find.byType(GeometryCorrectionDialog);

  FreeGridPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(paintFinder).painter! as FreeGridPainter;

  FreeGridEditState editState() => container.read(freeGridEditProvider(_id));

  WarpControlGrid grid(WidgetTester tester) => painter(tester).grid!;

  /// Where control point [i] is on screen.
  Offset pointAt(WidgetTester tester, int i) {
    final p = painter(tester);
    final g = p.grid!;
    return tester.getTopLeft(paintFinder) +
        p.view.toScreen(Offset(g.xAt(i), g.yAt(i)));
  }

  Finder field(String key) => find.byKey(ValueKey('free-grid-field-$key'));

  TextField textFieldOf(WidgetTester tester, String key) =>
      tester.widget<TextField>(
        find.descendant(of: field(key), matching: find.byType(TextField)),
      );

  Future<void> click(
    WidgetTester tester,
    Offset at, {
    bool shift = false,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    await g.up();
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  Future<void> clickPoint(WidgetTester tester, int i, {bool shift = false}) =>
      click(tester, pointAt(tester, i), shift: shift);

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    bool shift = false,
    bool control = false,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(k);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  /// Lets a throttled preview go out. The session's 120 ms gap is measured
  /// with the real clock, so real time has to pass as well as fake time; the
  /// wait stays (it lets the throttle elapse on purpose).
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 130)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  List<Uint8List> frames() => [for (final (_, f) in fake.sentBinary) f];

  int previewSets() => frames()
      .where((f) => f.length > 9 && f[6] == 0x80 && (f[8] == 1 || f[8] == 3))
      .length;

  List<Uint8List> cursorFrames() => [
    for (final f in frames())
      if (f.length > 4 && f[2] == 0xAC && f[3] == 0x07) f,
  ];

  List<Uint8List> markFrames() => [
    for (final f in frames())
      if (f.length > 9 && f[2] == 0xA9 && f[6] == 0x90) f,
  ];

  Uint8List? ram() => fake.warpFor(_ip).blockOf(0x80);

  Future<void> openMemoryMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('free-grid-memory-more')));
    await tester.pumpAndSettle();
  }

  bool markerOn(WidgetTester tester, WarpSlot slot) => tester
      .widget<SegmentedTabs<WarpSlot?>>(find.byType(SegmentedTabs<WarpSlot?>))
      .tabs
      .firstWhere((t) => t.value == slot)
      .marker!;

  // ------------------------------------------------------------------ tests

  dialogTest('drag moves the selection with one shared clamped delta', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 0);
    await clickPoint(tester, 4, shift: true);
    expect(editState().selection.points, {0, 4});

    final start = pointAt(tester, 4);
    final g = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(0, 20));
    await tester.pump();
    final zoom = painter(tester).view.zoom;
    expect(editState().drag, isNotNull);
    expect(editState().drag!.dx, closeTo(30 / zoom, 1e-6));
    expect(editState().drag!.dy, closeTo(20 / zoom, 1e-6));
    // The chip shows the applied offset, signed.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('free-grid-drag-chip')),
        matching: find.text(freeGridDragChip(30 / zoom, 20 / zoom)),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Moving 2 points, they stop at the range edge.'),
      findsOneWidget,
    );
    expect(find.text('2 selected'), findsOneWidget);

    // Far past the range: one delta for both, clamped by the first point.
    await g.moveBy(const Offset(-5000, 0));
    await tester.pump();
    final moved = grid(tester);
    expect(moved.xAt(0), closeTo(-1200, 1e-6));
    expect(moved.xAt(4), closeTo(_caps.panelWidth / 2 - 1200, 1e-6));
    expect(moved.yAt(0), closeTo(20 / zoom, 1e-6));
    expect(moved.yAt(4), closeTo(_caps.panelHeight / 2 + 20 / zoom, 1e-6));
    await g.up();
    await tester.pump();
    expect(editState().drag, isNull);
    expect(editState().history.undoStack, hasLength(1));
    expect(find.byKey(const ValueKey('free-grid-drag-chip')), findsNothing);
  });

  dialogTest('esc cancels a drag and adds no history step', (tester) async {
    await open(tester);
    final g = await tester.startGesture(
      pointAt(tester, 4),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 40));
    await tester.pump();
    expect(editState().unstored, isTrue);

    await key(tester, LogicalKeyboardKey.escape);
    expect(editState().drag, isNull);
    expect(editState().unstored, isFalse);
    expect(grid(tester).xAt(4), closeTo(_caps.panelWidth / 2, 1e-6));
    expect(dialog, findsOneWidget, reason: 'Esc cancels the drag only');

    // The rest of the press does nothing.
    await g.moveBy(const Offset(40, 40));
    await g.up();
    await tester.pump();
    expect(editState().unstored, isFalse);
    expect(editState().history.canUndo, isFalse);
    // The point that was pressed is the selection.
    expect(editState().selection.points, {4});
  });

  dialogTest('arrows nudge 1 and shift arrows 10 px', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(grid(tester).offsetAt(4).dx, closeTo(1, 1e-6));
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(grid(tester).offsetAt(4).dx, closeTo(11, 1e-6));
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowUp, shift: true);
    expect(grid(tester).offsetAt(4).dy, closeTo(-9, 1e-6));
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(grid(tester).offsetAt(4).dx, closeTo(10, 1e-6));
    // One undo step per press.
    expect(editState().history.undoStack, hasLength(5));
  });

  dialogTest('esc clears the selection without closing the dialog', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    expect(editState().selection.points, {4});
    await key(tester, LogicalKeyboardKey.escape);
    expect(editState().selection.isEmpty, isTrue);
    expect(dialog, findsOneWidget);
    // With no selection it goes on and closes the dialog, as before.
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });

  dialogTest('click on empty space clears the selection', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await click(tester, pointAt(tester, 4) + const Offset(40, 40));
    expect(editState().selection.isEmpty, isTrue);
    // A modifier click on empty space keeps what was selected.
    await clickPoint(tester, 4);
    await click(tester, pointAt(tester, 4) + const Offset(40, 40), shift: true);
    expect(editState().selection.points, {4});
  });

  dialogTest('Ctrl+A on the canvas selects every point and no card', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    expect(editState().selection.points, {4});
    final marks = markFrames().length;

    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.points, {for (var i = 0; i < 9; i++) i});
    expect(find.text('9 selected'), findsOneWidget);
    // The workspace behind the dialog did not select its cards.
    expect(container.read(selectionProvider), isEmpty);
    // The cursor and the marks follow like for any selection.
    await flush(tester);
    expect(markFrames().length, greaterThan(marks));

    // One undo step is not taken: a selection is no edit.
    expect(editState().unstored, isFalse);
    // Pressed again, nothing changes.
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.length, 9);
    expect(container.read(selectionProvider), isEmpty);

    // Closed, the workspace's own shortcut selects its card again.
    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(container.read(selectionProvider), {_id});
  });

  dialogTest('Cmd+A on a Mac does the same', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await open(tester);
    await clickPoint(tester, 4);
    // Ctrl+A is not the shortcut there.
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.points, {4});
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(editState().selection.length, 9);
    expect(container.read(selectionProvider), isEmpty);
  });

  dialogTest('Ctrl+A in a Position field selects its text, not the points', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    final input = find.descendant(
      of: field('position-x'),
      matching: find.byType(TextField),
    );
    await tester.tap(input);
    await tester.pump();
    final controller = textFieldOf(tester, 'position-x').controller!;
    expect(controller.text, isNotEmpty);

    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.points, {4});
    expect(container.read(selectionProvider), isEmpty);
    expect(
      controller.selection,
      TextSelection(baseOffset: 0, extentOffset: controller.text.length),
    );
  });

  dialogTest('after a Position field had focus, a click on a point gives the '
      'keys back to the canvas', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    final input = find.descendant(
      of: field('position-x'),
      matching: find.byType(TextField),
    );
    await tester.tap(input);
    await tester.pump();
    expect(
      find.descendant(
        of: field('position-x'),
        matching: find.byType(EditableText),
      ),
      findsOneWidget,
    );

    // Another point: the click arrives, and the canvas has the keys.
    await clickPoint(tester, 0);
    expect(editState().selection.points, {0});
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'free grid canvas',
      reason: 'the field blurs on the click and leaves no focus behind',
    );
    final x = grid(tester).xAt(0);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(grid(tester).xAt(0), closeTo(x + 10, 1e-6), reason: 'Shift+Right');
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.length, 9, reason: 'Ctrl+A');
    expect(container.read(selectionProvider), isEmpty);

    // The same from the Offset field, and with a typed value.
    await tester.tap(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
    );
    await tester.pump();
    await tester.enterText(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
      '5',
    );
    await clickPoint(tester, 4);
    expect(editState().selection.points, {4});
    await key(tester, LogicalKeyboardKey.keyA, control: true);
    expect(editState().selection.length, 9);
  });

  dialogTest('undo keys stay inside the dialog', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(editState().unstored, isTrue);

    await key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(editState().unstored, isFalse, reason: 'the grid is undone');
    expect(workspaceUndos, 0);
    await key(tester, LogicalKeyboardKey.keyY, control: true);
    expect(editState().unstored, isTrue);
    await key(tester, LogicalKeyboardKey.keyZ, control: true, shift: true);
    // Ctrl+Shift+Z is redo: nothing left to redo, the grid stays.
    expect(editState().unstored, isTrue);
    expect(workspaceUndos, 0);
    // The header buttons do the same.
    await tester.tap(find.byKey(const ValueKey('free-grid-undo')));
    await tester.pump();
    expect(editState().unstored, isFalse);
    expect(editState().history.canRedo, isTrue);

    // Closed, the workspace's own shortcut works again.
    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await key(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(workspaceUndos, 1);
  });

  dialogTest('tab steps through the points, and leaves with no selection', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.tab);
    expect(editState().selection.points, {5});
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    await key(tester, LogicalKeyboardKey.tab, shift: true);
    expect(editState().selection.points, {3});
    await clickPoint(tester, 8);
    await key(tester, LogicalKeyboardKey.tab);
    expect(editState().selection.points, {0}, reason: 'wraps to the first');
    await key(tester, LogicalKeyboardKey.escape);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'free grid canvas');
    await key(tester, LogicalKeyboardKey.tab);
    expect(editState().selection.isEmpty, isTrue);
    // Focus left the canvas for the next widget: no keyboard trap.
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      isNot('free grid canvas'),
    );
  });

  dialogTest('r resets the positions of the selection', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.keyR);
    expect(editState().unstored, isFalse);
    expect(editState().history.undoStack, hasLength(2));
    // The header button too.
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await tester.tap(find.byKey(const ValueKey('free-grid-reset-positions')));
    await tester.pump();
    expect(editState().unstored, isFalse);
  });

  dialogTest('fields show mixed and apply typed values', (tester) async {
    await open(tester);
    // The left column: same x, different y.
    await clickPoint(tester, 0);
    await clickPoint(tester, 3, shift: true);
    await clickPoint(tester, 6, shift: true);
    expect(find.text('3 points, column 1'), findsOneWidget);
    expect(textFieldOf(tester, 'position-x').controller!.text, '0');
    expect(textFieldOf(tester, 'position-y').controller!.text, '');
    expect(find.text('Mixed'), findsOneWidget);
    expect(textFieldOf(tester, 'offset-y').controller!.text, '0');

    // A typed Y aligns the three points on it.
    await tester.enterText(
      find.descendant(
        of: field('position-y'),
        matching: find.byType(TextField),
      ),
      '600',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    final g = grid(tester);
    for (final i in [0, 3, 6]) {
      expect(g.yAt(i), closeTo(600, 1e-6));
    }
    // Y is one value now; the offsets from three different places differ.
    expect(textFieldOf(tester, 'position-y').controller!.text, '600');
    expect(textFieldOf(tester, 'offset-y').controller!.text, '');
    expect(find.text('Mixed'), findsOneWidget);
    expect(editState().history.undoStack, hasLength(1));

    // A typed offset X gives them the same offset, held in the range.
    await tester.enterText(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
      '-5000',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    for (final i in [0, 3, 6]) {
      expect(grid(tester).xAt(i), closeTo(-1200, 1e-6));
    }
    expect(textFieldOf(tester, 'offset-x').controller!.text, '-1200');
    expect(editState().history.undoStack, hasLength(2));

    // Not a number: the text comes back, nothing changes.
    await tester.enterText(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
      'abc',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(textFieldOf(tester, 'offset-x').controller!.text, '-1200');
    expect(editState().history.undoStack, hasLength(2));

    // Esc in a field puts the text back and does not close the dialog.
    await tester.tap(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
    );
    await tester.pump();
    await tester.enterText(
      find.descendant(of: field('offset-x'), matching: find.byType(TextField)),
      '77',
    );
    await key(tester, LogicalKeyboardKey.escape);
    expect(textFieldOf(tester, 'offset-x').controller!.text, '-1200');
    expect(dialog, findsOneWidget);
    expect(editState().history.undoStack, hasLength(2));
  });

  dialogTest('focusing a field does not move a point between two px', (
    tester,
  ) async {
    // The centre point is 0.4 px off: the field shows whole px.
    await open(tester, table: _gridTable(dx: 0.4));
    await clickPoint(tester, 4);
    expect(grid(tester).xAt(4), isNot(closeTo(1920, 0.01)));
    final before = grid(tester);
    final input = find.descendant(
      of: field('position-x'),
      matching: find.byType(TextField),
    );
    await tester.tap(input);
    await tester.pump();
    // Leaving the field without typing is no edit.
    await tester.tap(find.text('Control points'));
    await tester.pump();
    expect(editState().history.canUndo, isFalse);
    expect(editState().current, same(before));
    expect(editState().unstored, isFalse);
  });

  dialogTest('disabled fields are not focusable with no selection', (
    tester,
  ) async {
    await open(tester);
    for (final k in ['position-x', 'position-y', 'offset-x', 'offset-y']) {
      final f = textFieldOf(tester, k);
      expect(f.enabled, isFalse, reason: k);
      expect(f.controller!.text, isEmpty, reason: k);
      expect(f.focusNode!.canRequestFocus, isFalse, reason: k);
    }
    expect(find.text('none'), findsOneWidget);
    await clickPoint(tester, 4);
    expect(textFieldOf(tester, 'position-x').enabled, isTrue);
    expect(find.text('column 2, row 2'), findsOneWidget);
    expect(textFieldOf(tester, 'position-x').controller!.text, '1920');
    expect(textFieldOf(tester, 'position-y').controller!.text, '1200');
  });

  dialogTest(
    'live preview sends the table while dragging and nothing when off',
    (tester) async {
      await open(tester);
      expect(previewSets(), 0, reason: 'opening sends nothing');
      final g = await tester.startGesture(
        pointAt(tester, 4),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      await g.moveBy(const Offset(20, 0));
      await flush(tester);
      expect(previewSets(), greaterThanOrEqualTo(1));
      await g.up();
      await flush(tester);
      await flush(tester);
      final edited = tableFromControlGrid(
        grid(tester),
        _caps.geometry,
        header: container.read(warpEditSessionProvider(_id)).readHeader,
      );
      expect(ram(), isNotNull);
      expect(editState().unstored, isTrue);
      expect(
        (container.read(warpEditSessionProvider(_id))).previewError,
        isNull,
      );
      // The projector holds what is on the canvas.
      final baseline = MemoryWarpLink();
      await writeWarpPreview(baseline, caps: _caps, full: edited);
      expect(ram(), baseline.projector.blockOf(0x80));

      // Off: edits are not sent, and turning it on sends them once.
      await tester.tap(find.byKey(const ValueKey('free-grid-switch-live')));
      await tester.pump();
      final sent = previewSets();
      await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
      await clickPoint(tester, 4);
      await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
      await flush(tester);
      expect(previewSets(), sent);
      expect(
        find.text('PC-1 has changes that are not stored. Live preview is off.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('free-grid-switch-live')));
      await flush(tester);
      expect(previewSets(), sent + 1);
      expect(
        find.text(
          'PC-1 has changes that are not stored. The projector shows them live.',
        ),
        findsOneWidget,
      );
    },
  );

  final liveSwitch = find.byKey(const ValueKey('free-grid-switch-live'));
  const noPreview = 'No live preview on this model';

  void expectNoPreviewRow(WidgetTester tester) {
    expect(find.text(noPreview), findsOneWidget);
    expect(find.text('Live preview while dragging'), findsNothing);
    expect(
      tester
          .renderObject<RenderParagraph>(find.text(noPreview))
          .didExceedMaxLines,
      isFalse,
      reason: 'the text is cut',
    );
    final s = tester.widget<Switch>(liveSwitch);
    expect(s.value, isFalse);
    expect(s.onChanged, isNull);
    // The operator's own setting is for the other projectors too.
    expect(container.read(appSettingsProvider).freeGridLivePreview, isTrue);
  }

  for (final size in [const Size(1920, 1080), const Size(1024, 640)]) {
    dialogTest('a model without a live preview: the same row, off, at '
        '${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
      List<Rect> rects(String label) => [
        tester.getRect(liveSwitch),
        tester.getRect(find.text(label)),
        tester.getRect(find.byKey(freeGridControlsCardKey)),
      ];
      await open(tester, size: size);
      final usual = rects('Live preview while dragging');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      container.dispose();

      beOlderModel('RQ13K', '5a_00_28');
      await open(tester, size: size);
      expectNoPreviewRow(tester);
      expect(rects(noPreview), usual);
    });
  }

  dialogTest('a model without a live preview: edits stay in the app, and the '
      'texts say so', (tester) async {
    beOlderModel('RQ32K', '5c_00_28');
    await open(tester);
    expect(
      find.text('Edits go to the projector with Store to PC-1'),
      findsOneWidget,
    );
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(
      find.text(
        'PC-1 has changes that are not stored. No live preview on this model.',
      ),
      findsOneWidget,
    );
    bool isTable(Uint8List f) => f.length > 9 && f[2] == 0xA9 && f[6] != 0x90;
    expect(frames().where(isTable), isEmpty);
    // The cursor and the marks do not need the live preview.
    expect(cursorFrames(), isNotEmpty);
    expect(markFrames(), isNotEmpty);

    await tester.tap(find.text('PC-2'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The changes to PC-1 are discarded'),
      findsOneWidget,
    );
    expect(find.textContaining('the projector goes back'), findsNothing);
    await tester.tap(find.text('Discard and switch'));
    await settle(tester);
    expect(fake.warpFor(_ip).mode, 4);
    expect(editState().unstored, isFalse);
    expect(frames().where(isTable), isEmpty);
  });

  dialogTest('a projector that refuses the live preview: off, with a message, '
      'and nothing holds the editor up', (tester) async {
    beOlderModel('RZ770', '6e_00_26');
    fake.warpFor(_ip).refusedWrite = (
      base: 1,
      frame: 0,
      line: FakeWarpProjector.errorLine(0x8B),
    );
    await open(tester);
    expect(find.text('Live preview while dragging'), findsOneWidget);
    expect(tester.widget<Switch>(liveSwitch).value, isTrue);
    final at = tester.getRect(liveSwitch);

    // With the cursor: its success does not take the line away.
    await clickPoint(tester, 4);
    await flush(tester);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(
      find.text(
        'This projector does not take the live preview, Store still works',
      ),
      findsOneWidget,
    );
    expectNoPreviewRow(tester);
    expect(tester.getRect(liveSwitch), at);

    int refused() => frames().where((f) => f.length > 9 && f[6] == 0x10).length;
    expect(refused(), 1);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(refused(), 1);

    await tester.tap(storeButton);
    await settle(tester);
    expect(editState().unstored, isFalse);
    expect(fake.warpFor(_ip).saves, [0xE1]);
    // Not a plain success: the picture comes from an older table.
    final gap = find.byKey(const ValueKey('free-grid-footer-gap'));
    const said =
        'PC-1 stored. The picture may not match, switch the mode off and on '
        'to check it.';
    expect(find.descendant(of: gap, matching: find.text(said)), findsOneWidget);
    expect(
      tester
          .widget<CustomTooltip>(
            find.descendant(of: gap, matching: find.byType(CustomTooltip)),
          )
          .message,
      '$said The projector did not take the table for its picture.',
    );
    expect(
      tester.renderObject<RenderParagraph>(find.text(said)).didExceedMaxLines,
      isFalse,
    );
    // The next edit is newer than that.
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(gap, findsNothing);
    expect(
      find.textContaining('PC-1 has changes that are not stored.'),
      findsOneWidget,
    );
  });

  dialogTest('a grid that folds on a model with the inverted table: said, not '
      'stored, and gone with the fold', (tester) async {
    beOlderModel('RZ770', '6e_00_26');
    await open(tester, size: const Size(920, 800));
    void whole(Finder text) => expect(
      tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
      isFalse,
    );
    const shows =
        'This grid folds over itself, the projector still shows the last one';
    const stores =
        'This grid folds over itself, this model cannot store it. Undo the '
        'fold.';
    // The projector shows the last good one, and the canvas does not say that
    // it shows this one mirrored.
    await clickPoint(tester, 4);
    await flush(tester);
    container
        .read(freeGridEditProvider(_id).notifier)
        .applyField(FreeGridField.positionX, 2400);
    await flush(tester);
    expect(find.text(shows), findsOneWidget);
    whole(find.text(shows));
    whole(find.textContaining('not shown or stored'));
    expect(find.textContaining('mirrored'), findsNothing);
    await tester.tap(liveSwitch);
    await flush(tester);
    expect(find.text(shows), findsNothing);

    // Nothing of it is stored, the edits stay.
    await tester.tap(storeButton);
    await settle(tester);
    whole(find.text(stores));
    expect(editState().unstored, isTrue);
    expect(fake.warpFor(_ip).saves, isEmpty);

    // Without the live preview too the line goes with the fold.
    await key(tester, LogicalKeyboardKey.keyZ, control: true);
    await flush(tester);
    expect(find.text(stores), findsNothing);
    expect(find.textContaining('folds over itself'), findsNothing);
  });

  dialogTest('cursor follows the last clicked point and goes off', (
    tester,
  ) async {
    await open(tester);
    expect(cursorFrames(), isEmpty);
    await clickPoint(tester, 4);
    await flush(tester);
    var cursor = cursorFrames();
    expect(cursor, hasLength(1));
    expect(cursor.last[4], 1);
    expect((cursor.last[5] << 8) | cursor.last[6], 1920);
    expect((cursor.last[7] << 8) | cursor.last[8], 1200);
    expect(markFrames(), hasLength(1));

    await clickPoint(tester, 8, shift: true);
    await flush(tester);
    cursor = cursorFrames();
    expect(cursor.last[4], 1);
    expect((cursor.last[5] << 8) | cursor.last[6], 3840);
    expect((cursor.last[7] << 8) | cursor.last[8], 2400);
    expect(markFrames(), hasLength(2));

    // Off: the cursor goes, the marks stay on the projector.
    await tester.tap(find.byKey(const ValueKey('free-grid-switch-cursor')));
    await flush(tester);
    expect(cursorFrames().last[4], 0);
    final cursorCount = cursorFrames().length;
    final marks = markFrames().length;
    await clickPoint(tester, 0, shift: true);
    await flush(tester);
    expect(cursorFrames(), hasLength(cursorCount), reason: 'no cursor');
    expect(markFrames(), hasLength(marks + 1), reason: 'marks only');

    // Clearing the selection takes the marks off.
    await key(tester, LogicalKeyboardKey.escape);
    await flush(tester);
    expect(markFrames(), hasLength(marks + 2));
  });

  dialogTest('cursor goes off when the selection is cleared', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    await key(tester, LogicalKeyboardKey.escape);
    await flush(tester);
    expect(cursorFrames().last[4], 0);
  });

  dialogTest('a memory switch takes the cursor and marks off the projector', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    final cursors = cursorFrames().length;
    final marks = markFrames().length;
    await tester.tap(find.text('PC-2'));
    await settle(tester);
    await flush(tester);
    expect(container.read(warpEditSessionProvider(_id)).slot, WarpSlot.pc2);
    expect(editState().selection.isEmpty, isTrue);
    expect(cursorFrames().length, greaterThan(cursors));
    expect(cursorFrames().last[4], 0);
    expect(markFrames().length, greaterThan(marks));
  });

  dialogTest('store sends the edited table and clears the unstored dot', (
    tester,
  ) async {
    await open(tester);
    expect(storeButton, findsOneWidget);
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNull);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    expect(markerOn(tester, WarpSlot.pc1), isTrue);
    expect(markerOn(tester, WarpSlot.pc2), isFalse);
    expect(
      find.text(
        'PC-1 has changes that are not stored. The projector shows them live.',
      ),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);

    final edited = grid(tester);
    await tester.tap(storeButton);
    await settle(tester);
    expect(fake.warpFor(_ip).saves, [0xE1]);
    final stored = decodeTable(
      fake.warpFor(_ip).blockOf(warpTypeCode(_caps.fullBase, WarpSlot.pc1))!,
      WarpEncoding.triple,
      _caps.bits,
    );
    final want = tableFromControlGrid(edited, _caps.geometry);
    expect(
      stored.planes.single.points.length,
      want.planes.single.points.length,
    );
    expect(editState().unstored, isFalse);
    expect(markerOn(tester, WarpSlot.pc1), isFalse);
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNull);
    expect(
      find.text('Edits show on the projector live, Store keeps them in PC-1'),
      findsOneWidget,
    );
    // The history stays.
    expect(editState().history.canUndo, isTrue);
    expect(editState().selection.points, {4});
  });

  dialogTest('failed store keeps the edits', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    fake.warpFor(_ip).failFrame(fake.warpFor(_ip).frames.length + 1, 0x8B);
    await tester.tap(storeButton);
    await settle(tester);
    expect(fake.warpFor(_ip).saves, isEmpty);
    expect(editState().unstored, isTrue);
    expect(markerOn(tester, WarpSlot.pc1), isTrue);
    expect(
      find.textContaining('Storing PC-1 failed at step 2'),
      findsOneWidget,
    );
    expect(grid(tester).offsetAt(4).dx, closeTo(10, 1e-6));
    // Store can be tried again.
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    // The failure is logged with the projector, the memory and the step.
    final row = container.read(eventLogProvider).first;
    expect(row.severity, LogSeverity.error);
    expect(row.projectorIp, _ip);
    expect(row.message, startsWith('Free Grid PC-1 store failed at step 2'));
  });

  dialogTest(
    'discard re-sends the stored table to RAM and undo brings edits back',
    (tester) async {
      await open(tester);
      await clickPoint(tester, 4);
      await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
      await flush(tester);
      final stored = container.read(warpEditSessionProvider(_id)).table!;
      await openMemoryMenu(tester);
      await tester.tap(find.byKey(const ValueKey('free-grid-menu-discard')));
      await settle(tester);

      expect(editState().unstored, isFalse);
      expect(fake.warpFor(_ip).saves, isEmpty, reason: 'no Store, no SAVE');
      final baseline = MemoryWarpLink();
      await writeWarpPreview(baseline, caps: _caps, full: stored);
      expect(ram(), baseline.projector.blockOf(0x80));
      expect(find.byType(AlertDialog), findsNothing, reason: 'no confirmation');

      await tester.tap(find.byKey(const ValueKey('free-grid-undo')));
      await tester.pump();
      expect(editState().unstored, isTrue);
      expect(grid(tester).offsetAt(4).dx, closeTo(10, 1e-6));
      // Nothing to discard: the entry is off.
      await tester.tap(find.byKey(const ValueKey('free-grid-undo')));
      await tester.pump();
      await openMemoryMenu(tester);
      final item = tester.widget<MenuItemButton>(
        find.descendant(
          of: find.byKey(const ValueKey('free-grid-menu-discard')),
          matching: find.byType(MenuItemButton),
        ),
      );
      expect(item.onPressed, isNull);
    },
  );

  dialogTest('switch memory with unstored edits asks and cancel keeps them', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);

    await tester.tap(find.text('PC-2'));
    await tester.pumpAndSettle();
    expect(find.text('Switch to PC-2 without storing?'), findsOneWidget);
    expect(
      find.textContaining('The changes to PC-1 are discarded'),
      findsOneWidget,
    );
    expect(find.textContaining('PC-2 is read'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(editState().unstored, isTrue);
    expect(container.read(warpEditSessionProvider(_id)).slot, WarpSlot.pc1);
    expect(fake.warpFor(_ip).mode, 3);

    await tester.tap(find.text('PC-2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and switch'));
    await settle(tester);
    expect(container.read(warpEditSessionProvider(_id)).slot, WarpSlot.pc2);
    expect(fake.warpFor(_ip).mode, 4);
    expect(editState().unstored, isFalse);
    expect(editState().history.canUndo, isFalse, reason: 'a switch clears it');
    expect(fake.warpFor(_ip).saves, isEmpty);
  });

  dialogTest('leaving the mode with unstored edits asks', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    final stored = container.read(warpEditSessionProvider(_id)).table!;

    await tester.tap(find.text('Corner Correction'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Free Grid without storing?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<ModeTile>(find.byType(ModeTile))
          .singleWhere((t) => t.selected)
          .label,
      'Free Grid',
    );
    expect(editState().unstored, isTrue);

    await tester.tap(find.text('Corner Correction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and leave'));
    await settle(tester);
    expect(
      tester
          .widgetList<ModeTile>(find.byType(ModeTile))
          .singleWhere((t) => t.selected)
          .label,
      'Corner Correction',
    );
    final baseline = MemoryWarpLink();
    await writeWarpPreview(baseline, caps: _caps, full: stored);
    expect(ram(), baseline.projector.blockOf(0x80));
    expect(fake.warpFor(_ip).saves, isEmpty);
  });

  dialogTest('leave confirm names the mode selected on the projector', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);

    await tester.tap(find.text('Corner Correction'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The changes to PC-1 are discarded'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Corner Correction is selected on the projector'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  dialogTest(
    'drag chip sits above the pointer and flips below at the top edge',
    (tester) async {
      await open(tester);
      final chip = find.byKey(const ValueKey('free-grid-drag-chip'));
      final canvas = tester.getRect(paintFinder);

      // A point in the middle: the chip is centred above it, 24 px clear.
      await clickPoint(tester, 4);
      final start = pointAt(tester, 4);
      final g = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      var box = tester.getRect(chip);
      // The anchor is the dragged point, which has moved 10 px.
      expect(box.center.dx, closeTo(start.dx + 10, 1));
      expect(box.bottom, closeTo(start.dy - 24, 1));
      expect(canvas.contains(box.topLeft), isTrue);
      await g.up();
      await tester.pump();

      // A point on the top row: no room above, the chip goes below.
      final top = pointAt(tester, 0);
      await clickPoint(tester, 0);
      final g2 = await tester.startGesture(top, kind: PointerDeviceKind.mouse);
      // Up until the point is a few px from the canvas' top edge.
      await g2.moveBy(Offset(0, canvas.top + 10 - top.dy));
      await tester.pump();
      final raised = pointAt(tester, 0);
      expect(raised.dy - canvas.top, lessThan(24));
      box = tester.getRect(chip);
      expect(box.top, greaterThan(raised.dy));
      expect(canvas.contains(box.bottomRight), isTrue);
      await g2.up();
      await tester.pump();
    },
  );

  dialogTest('closing the dialog with unstored edits asks and discards', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    final stored = container.read(warpEditSessionProvider(_id)).table!;

    // The close button.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Close without storing?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    expect(editState().unstored, isTrue);

    // Esc with no selection asks too.
    await key(tester, LogicalKeyboardKey.escape);
    expect(editState().selection.isEmpty, isTrue);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Close without storing?'), findsOneWidget);
    await tester.tap(find.text('Discard and close'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    final baseline = MemoryWarpLink();
    await writeWarpPreview(baseline, caps: _caps, full: stored);
    expect(ram(), baseline.projector.blockOf(0x80));
    expect(fake.warpFor(_ip).saves, isEmpty);
  });

  dialogTest('window close discards unstored edits and logs', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    final stored = container.read(warpEditSessionProvider(_id)).table!;

    final guard = container.read(warpWindowCloseGuardProvider);
    await tester.runAsync(guard.settle);
    final warnings = container
        .read(eventLogProvider)
        .where((e) => e.severity == LogSeverity.warning)
        .toList();
    expect(warnings, hasLength(1));
    expect(
      warnings.single.message,
      'PT-RQ25K ($_ip): changes to PC-1 were not stored and were discarded',
    );
    final baseline = MemoryWarpLink();
    await tester.runAsync(
      () => writeWarpPreview(baseline, caps: _caps, full: stored),
    );
    expect(ram(), baseline.projector.blockOf(0x80));
    expect(fake.warpFor(_ip).saves, isEmpty);
  });

  dialogTest('show the point selects a folded corner', (tester) async {
    await open(tester, table: _gridTable(dx: -3000));
    final folded = painter(tester).foldedCells;
    expect(folded, isNotEmpty);
    final expected = freeGridFoldedCorner(grid(tester))!;
    final link = find.byKey(const ValueKey('free-grid-show-point'));
    expect(link, findsOneWidget);
    await tester.tap(link);
    await tester.pump();
    expect(editState().selection.points, {expected});
    expect(editState().selection.last, expected);
    expect(find.text('1 selected'), findsOneWidget);
    // The point is on the canvas.
    final at = pointAt(tester, expected);
    final rect = tester.getRect(paintFinder);
    expect(rect.contains(at), isTrue);
  });

  dialogTest('show the point is in the footer of a compact window', (
    tester,
  ) async {
    await open(
      tester,
      table: _gridTable(dx: -3000),
      size: const Size(800, 590),
    );
    final link = find.byKey(const ValueKey('free-grid-show-point'));
    expect(link, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('free-grid-footer-warning')),
        matching: link,
      ),
      findsOneWidget,
    );
    await tester.tap(link);
    await tester.pump();
    expect(editState().selection.length, 1);
  });

  dialogTest('rubber band hint and pill texts', (tester) async {
    await open(tester);
    expect(find.text('3 x 3 points'), findsOneWidget);
    String note() => tester
        .widget<Text>(find.byKey(const ValueKey('free-grid-note')))
        .textSpan!
        .toPlainText(includePlaceholders: false);

    final centre = pointAt(tester, 4);
    final g = await tester.startGesture(
      centre + const Offset(-40, -40),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(80, 80));
    await tester.pump();
    expect(find.text('1 in the area'), findsOneWidget);
    expect(note(), startsWith('Release to select 1 point. Hold'));
    expect(note(), endsWith('to add it.'));
    // A band that holds nothing says so.
    await g.moveTo(centre + const Offset(-30, -30));
    await tester.pump();
    expect(find.text('0 in the area'), findsOneWidget);
    expect(note(), startsWith('Empty area: release to clear,'));
    expect(note(), endsWith('keeps the selection.'));
    // A band down to the far corner holds the four points there.
    await g.moveTo(pointAt(tester, 8) + const Offset(30, 30));
    await tester.pump();
    expect(find.text('4 in the area'), findsOneWidget);
    expect(note(), startsWith('Release to select 4 points. Hold'));
    expect(note(), endsWith('to add them.'));
    await g.up();
    await tester.pump();
    expect(find.textContaining('in the area'), findsNothing);
    expect(editState().rubberCount, isNull);
    expect(editState().selection.points, {4, 5, 7, 8});
    expect(find.text('4 selected'), findsOneWidget);
    expect(find.text('3 x 3 points'), findsNothing);
  });

  dialogTest('rubber band selects, and a modifier adds', (tester) async {
    await open(tester);
    final centre = pointAt(tester, 4);
    var g = await tester.startGesture(
      centre + const Offset(-40, -40),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(80, 80));
    await g.up();
    await tester.pump();
    expect(editState().selection.points, {4});
    expect(find.text('1 selected'), findsOneWidget);

    // Around the top left corner, adding.
    final corner = pointAt(tester, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    g = await tester.startGesture(
      corner + const Offset(-20, -20),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 40));
    await g.up();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(editState().selection.points, {0, 4});

    // Without it the band replaces.
    g = await tester.startGesture(
      corner + const Offset(-20, -20),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(40, 40));
    await g.up();
    await tester.pump();
    expect(editState().selection.points, {0});
  });

  dialogTest('store and undo keep their enabled look during a drag', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(editState().unstored, isTrue);
    final undoButton = find.byKey(const ValueKey('free-grid-undo'));
    final redoButton = find.byKey(const ValueKey('free-grid-redo'));
    VoidCallback? onPressed(Finder f) =>
        tester.widget<FreeGridIconButton>(f).onPressed;
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    expect(onPressed(undoButton), isNotNull);
    final undoDepth = editState().history.undoStack.length;
    final saves = fake.warpFor(_ip).saves.length;

    final g = await tester.startGesture(
      pointAt(tester, 4),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 10));
    await tester.pump();
    expect(editState().dragging, isTrue);
    // Nothing fades while the point moves.
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    expect(onPressed(undoButton), isNotNull);

    // A click on them mid-drag does nothing.
    await tester.tap(storeButton, warnIfMissed: false);
    await tester.tap(undoButton, warnIfMissed: false);
    await tester.tap(redoButton, warnIfMissed: false);
    await tester.pump();
    expect(editState().dragging, isTrue);
    expect(editState().history.undoStack.length, undoDepth);
    expect(editState().unstored, isTrue);
    expect(fake.warpFor(_ip).saves.length, saves);

    await g.up();
    await tester.pump();
    expect(editState().dragging, isFalse);
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    expect(onPressed(undoButton), isNotNull);
  });

  dialogTest('selection actions keep their enabled look during a drag', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 0);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    const keys = [
      'free-grid-bezier',
      'free-grid-reset-positions',
      'free-grid-mirror-horizontally',
      'free-grid-mirror-vertically',
    ];
    bool enabled(String k) =>
        tester.widget<FreeGridIconButton>(find.byKey(ValueKey(k))).onPressed !=
        null;
    expect(keys.every(enabled), isTrue);
    final depth = editState().history.undoStack.length;

    final g = await tester.startGesture(
      pointAt(tester, 0),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 10));
    await tester.pump();
    expect(editState().dragging, isTrue);
    expect(keys.where((k) => !enabled(k)), isEmpty);

    final during = editState().curveCurrent;
    for (final k in keys) {
      await tester.tap(find.byKey(ValueKey(k)), warnIfMissed: false);
    }
    await tester.pump();
    expect(editState().dragging, isTrue);
    expect(editState().curveCurrent, same(during));
    expect(editState().history.undoStack.length, depth);

    await g.up();
    await tester.pump();
    expect(keys.every(enabled), isTrue);
  });

  dialogTest(
    'layout: header, fields and footer keep their rects between no selection, one point, mixed and dragging',
    (tester) async {
      await open(tester);
      final keys = <Finder>[
        find.byKey(freeGridCanvasCardKey),
        find.byKey(freeGridControlsCardKey),
        find.byKey(const ValueKey('free-grid-undo')),
        find.byKey(const ValueKey('free-grid-redo')),
        find.byKey(const ValueKey('free-grid-reset-positions')),
        find.byKey(const ValueKey('free-grid-bezier')),
        find.byKey(const ValueKey('free-grid-paint')),
        find.byKey(const ValueKey('free-grid-note')),
        find.byKey(const ValueKey('free-grid-memory-tabs')),
        find.byKey(const ValueKey('free-grid-reload')),
        field('position-x'),
        field('position-y'),
        field('offset-x'),
        field('offset-y'),
        find.byKey(const ValueKey('free-grid-switch-cursor')),
        find.byKey(const ValueKey('free-grid-switch-live')),
        storeButton,
      ];
      List<Rect> rects() => [for (final f in keys) tester.getRect(f)];
      final none = rects();

      await clickPoint(tester, 4);
      expect(rects(), none, reason: 'one point');

      await clickPoint(tester, 0);
      await clickPoint(tester, 3, shift: true);
      await clickPoint(tester, 6, shift: true);
      expect(find.text('Mixed'), findsOneWidget);
      expect(rects(), none, reason: 'mixed');

      final g = await tester.startGesture(
        pointAt(tester, 3),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(30, 10));
      await tester.pump();
      expect(editState().dragging, isTrue);
      expect(rects(), none, reason: 'dragging');
      await g.up();
      await tester.pump();
      expect(rects(), none, reason: 'edited and unstored');

      // The same at the smallest window, where the count moves.
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await open(tester, size: const Size(800, 590));
      final compactKeys = <Finder>[
        find.byKey(freeGridCanvasCardKey),
        find.byKey(const ValueKey('free-grid-undo')),
        find.byKey(const ValueKey('free-grid-paint')),
        field('position-x'),
        field('offset-y'),
        storeButton,
      ];
      List<Rect> compactRects() => [
        for (final f in compactKeys) tester.getRect(f),
      ];
      final compactNone = compactRects();
      await clickPoint(tester, 4);
      expect(find.text('1 point, column 2, row 2'), findsOneWidget);
      expect(compactRects(), compactNone);
    },
  );
}
