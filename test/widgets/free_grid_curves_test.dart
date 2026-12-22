// The Free Grid's curves: Bezier on selection, the square handles, Mirror, the
// grid size and what a Store keeps in the project.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_curves.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_edit_state.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_editing.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/free_grid_edit_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_painter.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/sleek_stepper_input.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _id = '1';
const _ip = '10.0.0.1';
const _mids = 'MIDS1=0028:00:26';

final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

ProjectorNode _node({FreeGridCurves? curves}) => ProjectorNode(
  id: _id,
  name: 'PT-RQ25K',
  ipAddress: _ip,
  x: 0,
  y: 0,
  freeGridCurves: curves,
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

/// A fake whose binary frames can all fail, as a projector that went away.
class _Fake extends FakeProtocolService {
  String? failWith;

  @override
  Future<Uint8List> sendBinaryCommand(
    String ip,
    int port,
    String login,
    String password,
    Uint8List frame,
  ) async {
    if (failWith != null) {
      sentBinary.add((ip, frame));
      throw WarpTransportException(failWith!);
    }
    return super.sendBinaryCommand(ip, port, login, password, frame);
  }
}

WarpControlGrid _identity(int columns, int rows) => WarpControlGrid.identity(
  columns: columns,
  rows: rows,
  panelWidth: _caps.panelWidth,
  panelHeight: _caps.panelHeight,
);

WarpTable _neutral() => tableFromControlGrid(_identity(3, 3), _caps.geometry);

/// The 3 x 3 curve grid of the stored-curves tests: the middle point moved,
/// the four edges around it curved, one of them with handles of its own.
WarpCurveGrid _curved() {
  var grid = _identity(3, 3);
  grid = moveControlSelection(grid, {4}, 80, 50, rangeX: 600, rangeY: 600).grid;
  final on = setBezierOnSelection(
    WarpCurveGrid(grid: grid, curves: WarpCurves.straight(3, 3)),
    {4},
    on: true,
  );
  return WarpCurveGrid(
    grid: on.grid,
    curves: on.curves.withEdge(
      vertical: false,
      row: 1,
      column: 0,
      curve: const WarpEdgeCurve(h1x: 300, h1y: 90, h2x: -250, h2y: -40),
    ),
  );
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late _Fake fake;
  late ProviderContainer container;

  setUp(() {
    fake = _Fake();
    fake.rawResponses['QID'] = 'PT-RQ25K';
    fake.rawResponses['QVX:MIDS1'] = _mids;
  });

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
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

  Future<void> open(
    WidgetTester tester, {
    WarpTable? stored,
    String? storedAt,
    String counts = '3:3',
    FreeGridCurves? curves,
    Size size = const Size(1920, 1080),
  }) async {
    final e = encodeTable(
      stored ?? _neutral(),
      WarpEncoding.triple,
      _caps.bits,
    );
    final projector = fake.warpFor(_ip);
    projector.setBlock(
      warpTypeCode(_caps.fullBase, WarpSlot.pc1),
      Uint8List.fromList([...e.head, ...e.points]),
    );
    projector.mode = 3;
    projector.gridCounts[1] = counts;
    if (storedAt != null) projector.storedTimes[1] = storedAt;
    container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        warpBackupStoreProvider.overrideWithValue(_MemoryBackups()),
      ],
    );
    final node = _node(curves: curves);
    container.read(workspaceProvider.notifier).setNodes([node]);
    tester.view.physicalSize = size;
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
                    builder: (_) => GeometryCorrectionDialog(node: node),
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

  final paintFinder = find.byKey(const ValueKey('free-grid-paint'));
  final bezierButton = find.byKey(const ValueKey('free-grid-bezier'));

  FreeGridPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(paintFinder).painter! as FreeGridPainter;

  FreeGridEditState editState() => container.read(freeGridEditProvider(_id));

  FreeGridEdit notifier() => container.read(freeGridEditProvider(_id).notifier);

  FreeGridToggle? toggleOf(WidgetTester tester) =>
      tester.widget<FreeGridIconButton>(bezierButton).toggle;

  String bezierTooltip(WidgetTester tester) =>
      tester.widget<FreeGridIconButton>(bezierButton).tooltip;

  Offset pointAt(WidgetTester tester, int i) {
    final p = painter(tester);
    final g = p.grid!;
    return tester.getTopLeft(paintFinder) +
        p.view.toScreen(Offset(g.xAt(i), g.yAt(i)));
  }

  Offset handleAt(WidgetTester tester, FreeGridHandle h) {
    final p = painter(tester);
    final curveGrid = WarpCurveGrid(grid: p.grid!, curves: p.curves!);
    return tester.getTopLeft(paintFinder) +
        p.view.toScreen(freeGridHandlePosition(curveGrid, h));
  }

  Future<void> clickPoint(
    WidgetTester tester,
    int i, {
    bool add = false,
  }) async {
    if (add) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final g = await tester.startGesture(
      pointAt(tester, i),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    if (add) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    bool shift = false,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(k);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  /// Real time passes too: the preview gap is measured with the real clock,
  /// so the wait stays (it lets the throttle elapse on purpose).
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 130)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
  }

  int steps() => editState().history.undoStack.length;

  FilledButton sizeButton(WidgetTester tester, String key) =>
      tester.widget<FilledButton>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(FilledButton),
        ),
      );

  // ---------------------------------------------------------------- Bezier

  dialogTest('bezier toggle off on mixed and click from mixed turns all on', (
    tester,
  ) async {
    await open(tester);
    expect(
      tester.widget<FreeGridIconButton>(bezierButton).onPressed,
      isNull,
      reason: 'no selection',
    );

    await clickPoint(tester, 4);
    expect(toggleOf(tester), FreeGridToggle.off);

    await tester.tap(bezierButton);
    await tester.pump();
    expect(toggleOf(tester), FreeGridToggle.on);
    expect(editState().curves!.curvedCount, 4);
    expect(steps(), 1);

    // The corner's two edges are straight: the selection is mixed.
    await clickPoint(tester, 0, add: true);
    expect(toggleOf(tester), FreeGridToggle.mixed);
    await tester.tap(bezierButton);
    await tester.pump();
    expect(toggleOf(tester), FreeGridToggle.on);
    expect(editState().curves!.curvedCount, 6);

    // On turns every edge of the selection straight again.
    await tester.tap(bezierButton);
    await tester.pump();
    expect(toggleOf(tester), FreeGridToggle.off);
    expect(editState().curves!.curvedCount, 0);

    // The B key does the same.
    await key(tester, LogicalKeyboardKey.keyB);
    expect(editState().curves!.curvedCount, 6);
    await key(tester, LogicalKeyboardKey.keyB);
    expect(editState().curves!.curvedCount, 0);
  });

  dialogTest('bezier tooltip counts edges', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    expect(bezierTooltip(tester), 'Bezier on selection (B)');

    await tester.tap(bezierButton);
    await tester.pump();
    expect(
      bezierTooltip(tester),
      'Bezier on selection (B): on for the 4 edges of the selection',
    );

    await clickPoint(tester, 0, add: true);
    expect(bezierTooltip(tester), contains('4 of the 6 edges'));
    expect(bezierTooltip(tester), contains('of the selection are Bezier'));
    expect(bezierTooltip(tester), contains('Click to make all 6 Bezier.'));

    // The words for one curved edge of three, and of one edge.
    expect(
      freeGridBezierTooltip(3, 1),
      contains('1 of the 3 edges of the selection is Bezier'),
    );
    expect(
      freeGridBezierTooltip(2, 2),
      'Bezier on selection (B): on for the 2 edges of the selection',
    );
    expect(
      freeGridBezierTooltip(1, 1),
      'Bezier on selection (B): on for the 1 edge of the selection',
    );
    expect(freeGridBezierTooltip(5, 0), 'Bezier on selection (B)');
    expect(freeGridBezierNote(7), contains('one of the 7 Bezier edges'));
    expect(freeGridBezierNote(1), contains('bend the Bezier edge'));
  });

  dialogTest('every hint is one line at the narrowest window that has the '
      'note line, and the panel keeps its height', (tester) async {
    // A 920 px window: the canvas card is 480 px wide, the least before it
    // turns compact and drops the note line.
    await open(tester, size: const Size(920, 800));
    final card = find.byKey(freeGridCanvasCardKey);
    expect(tester.getSize(card).width, 480);
    final noteFinder = find.byKey(const ValueKey('free-grid-note'));
    final cardHeight = tester.getSize(card).height;
    final noteHeights = <double>{};
    final texts = <String>[];

    void oneLine() {
      final text = tester
          .widget<Text>(noteFinder)
          .textSpan!
          .toPlainText(includePlaceholders: false);
      texts.add(text);
      final paragraph = tester.renderObject<RenderParagraph>(noteFinder);
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
      noteHeights.add(paragraph.size.height);
      expect(tester.getSize(card).height, cardHeight, reason: text);
    }

    // The idle hint.
    oneLine();

    // The rubber band: nothing, one point, several.
    final centre = pointAt(tester, 4);
    final band = await tester.startGesture(
      centre + const Offset(-40, -40),
      kind: PointerDeviceKind.mouse,
    );
    await band.moveBy(const Offset(80, 80));
    await tester.pump();
    oneLine();
    await band.moveTo(centre + const Offset(-30, -30));
    await tester.pump();
    oneLine();
    await band.moveTo(pointAt(tester, 8) + const Offset(30, 30));
    await tester.pump();
    oneLine();
    await band.up();
    await tester.pump();

    // Four points selected: moving them.
    final move = await tester.startGesture(
      pointAt(tester, 4),
      kind: PointerDeviceKind.mouse,
    );
    await move.moveBy(const Offset(20, 0));
    await tester.pump();
    oneLine();
    await move.up();
    await tester.pump();

    // One point selected: moving it.
    await clickPoint(tester, 0);
    final one = await tester.startGesture(
      pointAt(tester, 0),
      kind: PointerDeviceKind.mouse,
    );
    await one.moveBy(const Offset(20, 0));
    await tester.pump();
    oneLine();
    await one.up();
    await tester.pump();

    // Bezier on a selection: the hint says how to bend, for one edge and
    // for several.
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    final handle = const FreeGridHandle(
      vertical: false,
      row: 1,
      column: 0,
      second: true,
    );
    oneLine();
    expect(texts.last, contains('Bezier'));
    await clickPoint(tester, 0, add: true);
    oneLine();

    // Bending an edge.
    final bend = await tester.startGesture(
      handleAt(tester, handle),
      kind: PointerDeviceKind.mouse,
    );
    await bend.moveBy(const Offset(0, -20));
    await tester.pump();
    oneLine();
    await bend.up();
    await tester.pump();

    expect(noteHeights, hasLength(1), reason: 'one line height: $noteHeights');
    expect(texts.toSet().length, greaterThan(6));
  });

  dialogTest('the hints with the biggest counts (33 x 21 points) are one line '
      'too', (tester) async {
    final grid = WarpControlGrid.identity(
      columns: 33,
      rows: 21,
      panelWidth: _caps.panelWidth,
      panelHeight: _caps.panelHeight,
    );
    await open(
      tester,
      stored: tableFromControlGrid(grid, _caps.geometry),
      counts: '33:21',
      size: const Size(920, 800),
    );
    expect(tester.getSize(find.byKey(freeGridCanvasCardKey)).width, 480);
    final noteFinder = find.byKey(const ValueKey('free-grid-note'));
    String oneLine() {
      final text = tester
          .widget<Text>(noteFinder)
          .textSpan!
          .toPlainText(includePlaceholders: false);
      expect(
        tester.renderObject<RenderParagraph>(noteFinder).didExceedMaxLines,
        isFalse,
        reason: text,
      );
      return text;
    }

    // A band over every point: 693 of them.
    final band = await tester.startGesture(
      pointAt(tester, 0) + const Offset(-12, -12),
      kind: PointerDeviceKind.mouse,
    );
    await band.moveTo(pointAt(tester, 33 * 21 - 1) + const Offset(12, 12));
    await tester.pump();
    expect(oneLine(), contains('Release to select 693 points.'));
    await band.up();
    await tester.pump();
    expect(editState().selection.length, 693);

    // Moving all of them.
    final move = await tester.startGesture(
      pointAt(tester, 16 * 33 + 10),
      kind: PointerDeviceKind.mouse,
    );
    await move.moveBy(const Offset(10, 0));
    await tester.pump();
    expect(oneLine(), contains('Moving 693 points'));
    await move.up();
    await tester.pump();

    // Bezier on all of them: 1332 curved edges.
    await key(tester, LogicalKeyboardKey.keyB);
    expect(editState().curves!.curvedCount, 1332);
    expect(oneLine(), contains('1332 Bezier edges'));
  });

  dialogTest('turning bezier on does not change the previewed table', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.arrowDown, shift: true);
    await clickPoint(tester, 0, add: true);
    await key(tester, LogicalKeyboardKey.arrowLeft, shift: true);
    await flush(tester);

    final before = tableFromCurveGrid(
      editState().curveCurrent!,
      _caps.geometry,
    );
    final sentBefore = fake.sentBinary.length;
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    await clickPoint(tester, 0);
    await key(tester, LogicalKeyboardKey.keyB);
    await flush(tester);

    expect(editState().curves!.curvedCount, greaterThan(0));
    final after = tableFromCurveGrid(editState().curveCurrent!, _caps.geometry);
    final a = before.planes.first;
    final b = after.planes.first;
    for (var r = 0; r < a.rows; r++) {
      for (var c = 0; c < a.columns; c++) {
        expect(b.x(c, r), closeTo(a.x(c, r), 0.05), reason: 'x $c,$r');
        expect(b.y(c, r), closeTo(a.y(c, r), 0.05), reason: 'y $c,$r');
      }
    }
    expect(
      fake.sentBinary.length,
      greaterThan(sentBefore),
      reason: 'the new table went to the projector as a preview',
    );
  });

  // --------------------------------------------------------------- handles

  dialogTest('handles drawn only on curved edges of the selection', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    expect(painter(tester).handles, isEmpty, reason: 'nothing is curved');

    await key(tester, LogicalKeyboardKey.keyB);
    // Four curved edges, a handle at each end.
    expect(painter(tester).handles, hasLength(8));
    expect(painter(tester).curves!.curvedCount, 4);

    // A corner far from them: none of its edges is curved.
    await clickPoint(tester, 0);
    expect(painter(tester).handles, isEmpty);

    // A point next to the middle owns one curved edge.
    await clickPoint(tester, 1);
    final handles = painter(tester).handles;
    expect(handles, hasLength(2));
    expect(handles.every((h) => h.vertical && h.column == 1), isTrue);

    // Nothing selected, nothing drawn.
    await key(tester, LogicalKeyboardKey.escape);
    expect(painter(tester).handles, isEmpty);
  });

  dialogTest('handle drag bends one edge with one undo step', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    final grid = editState().curveCurrent!;
    final handle = const FreeGridHandle(
      vertical: false,
      row: 1,
      column: 0,
      second: true,
    );
    final stepsBefore = steps();
    final start = handleAt(tester, handle);
    final zoom = painter(tester).view.zoom;

    final g = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, -30));
    await tester.pump();
    // The chip reads the handle's offset from its default place.
    final dy = -30 / zoom;
    expect(
      find.text('Handle X 0 Y ${dy.round()}'),
      findsOneWidget,
      reason: 'the chip follows the handle',
    );
    expect(painter(tester).activeHandle, handle);
    await g.up();
    await tester.pump();

    final after = editState().curveCurrent!;
    final was = grid.curves.hor[1][0]!;
    final now = after.curves.hor[1][0]!;
    expect(now.h1x, was.h1x);
    expect(now.h1y, was.h1y);
    expect(now.h2x, closeTo(was.h2x, 1e-6));
    expect(now.h2y, closeTo(was.h2y + dy, 1e-6));
    // The other edges and the points stay.
    expect(after.curves.hor[1][1], grid.curves.hor[1][1]);
    expect(after.curves.ver[0][1], grid.curves.ver[0][1]);
    expect(freeGridsEqual(after.grid, grid.grid), isTrue);
    expect(steps(), stepsBefore + 1);
    expect(editState().drag, isNull);

    notifier().undo();
    await tester.pump();
    expect(editState().curves!.hor[1][0], was);
    expect(steps(), stepsBefore);
  });

  dialogTest('esc cancels a handle drag', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    final before = editState().curveCurrent!;
    final stepsBefore = steps();
    final handle = const FreeGridHandle(
      vertical: true,
      row: 0,
      column: 1,
      second: true,
    );

    final g = await tester.startGesture(
      handleAt(tester, handle),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(25, 25));
    await tester.pump();
    expect(editState().dragging, isTrue);
    expect(freeGridCurveGridsEqual(editState().curveCurrent!, before), isFalse);

    await key(tester, LogicalKeyboardKey.escape);
    await g.up();
    await tester.pump();
    expect(editState().dragging, isFalse);
    expect(freeGridCurveGridsEqual(editState().curveCurrent!, before), isTrue);
    expect(steps(), stepsBefore, reason: 'no history step');
    expect(editState().selection.points, {4}, reason: 'the selection stays');
  });

  // ---------------------------------------------------------------- mirror

  dialogTest('mirror horizontally from the header and the H key', (
    tester,
  ) async {
    await open(tester);
    // The left middle point moves, and the top left one.
    await clickPoint(tester, 3);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.arrowDown, shift: true);
    final stepsBefore = steps();

    await tapKey(tester, 'free-grid-mirror-horizontally');
    var grid = editState().current!;
    expect(grid.offsetAt(5).dx, closeTo(-grid.offsetAt(3).dx, 1e-9));
    expect(grid.offsetAt(5).dy, closeTo(grid.offsetAt(3).dy, 1e-9));
    expect(steps(), stepsBefore + 1);

    await clickPoint(tester, 0);
    await key(tester, LogicalKeyboardKey.arrowLeft, shift: true);
    await key(tester, LogicalKeyboardKey.keyH);
    grid = editState().current!;
    expect(grid.offsetAt(2).dx, closeTo(-grid.offsetAt(0).dx, 1e-9));
    expect(grid.offsetAt(2).dy, closeTo(grid.offsetAt(0).dy, 1e-9));

    // V: the top row goes to the bottom row.
    await key(tester, LogicalKeyboardKey.keyV);
    grid = editState().current!;
    expect(grid.offsetAt(6).dx, closeTo(grid.offsetAt(0).dx, 1e-9));
    expect(grid.offsetAt(6).dy, closeTo(-grid.offsetAt(0).dy, 1e-9));
    await tapKey(tester, 'free-grid-mirror-vertically');
    expect(editState().current, isNotNull);
  });

  dialogTest('reset positions resets handles of the selection edges', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await key(tester, LogicalKeyboardKey.arrowDown, shift: true);
    // Bend one of the edges by hand too.
    final handle = const FreeGridHandle(
      vertical: false,
      row: 1,
      column: 1,
      second: false,
    );
    final g = await tester.startGesture(
      handleAt(tester, handle),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(0, 40));
    await g.up();
    await tester.pump();
    final bent = editState().curves!.hor[1][1]!;

    await tapKey(tester, 'free-grid-reset-positions');
    final grid = editState().curveCurrent!;
    expect(grid.grid.offsetAt(4), (dx: 0.0, dy: 0.0));
    expect(
      grid.curves.hor[1][1],
      defaultEdgeCurve(grid.grid, vertical: false, row: 1, column: 1),
    );
    expect(grid.curves.hor[1][1], isNot(bent));
    expect(grid.curves.curvedCount, 4, reason: 'the edges stay Bezier');
  });

  // ------------------------------------------------------------------ size

  dialogTest('grid steppers and 1/2 2x resample with one undo step', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    final shape = editState().current!;
    final stepsBefore = steps();

    await tapKey(tester, 'free-grid-double');
    var grid = editState().current!;
    expect((grid.columns, grid.rows), (5, 5));
    expect(steps(), stepsBefore + 1);
    expect(editState().selection.isEmpty, isTrue);
    expect(editState().unstored, isTrue);
    expect(find.text('5 x 5 points'), findsOneWidget);
    // The shape is kept: the old centre is the new centre.
    expect(grid.xAt(grid.index(2, 2)), closeTo(shape.xAt(4), 1e-6));

    // 2x up to the limits, each axis at its own.
    await tapKey(tester, 'free-grid-double');
    await tapKey(tester, 'free-grid-double');
    await tapKey(tester, 'free-grid-double');
    grid = editState().current!;
    expect((grid.columns, grid.rows), (33, 21));
    expect(
      sizeButton(tester, 'free-grid-double').onPressed,
      isNull,
      reason: 'at the limits',
    );

    await tapKey(tester, 'free-grid-half');
    grid = editState().current!;
    expect((grid.columns, grid.rows), (17, 11));

    // A typed H count.
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('free-grid-columns')),
        matching: find.byType(TextField),
      ),
      '7',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    grid = editState().current!;
    expect((grid.columns, grid.rows), (7, 11));

    // One undo per resize.
    final all = steps();
    notifier().undo();
    expect(editState().current!.columns, 17);
    expect(steps(), all - 1);
    notifier().undo();
    expect(editState().current!.columns, 33);

    // At 2 x 2, 1/2 has nowhere to go.
    for (var i = 0; i < 6; i++) {
      notifier().halveSize();
    }
    await tester.pump();
    expect(editState().current!.columns, 2);
    expect(editState().current!.rows, 2);
    expect(sizeButton(tester, 'free-grid-half').onPressed, isNull);
    expect(sizeButton(tester, 'free-grid-double').onPressed, isNotNull);
    expect(find.text('2 x 2 points'), findsOneWidget);
  });

  dialogTest('a memory stored as 2 x 2 loads and edits as four points', (
    tester,
  ) async {
    final corners = WarpControlGrid(
      columns: 2,
      rows: 2,
      panelWidth: _caps.panelWidth,
      panelHeight: _caps.panelHeight,
      points: Float64List.fromList([
        30,
        20,
        _caps.panelWidth - 40.0,
        0,
        0,
        _caps.panelHeight + 10.0,
        _caps.panelWidth.toDouble(),
        _caps.panelHeight - 30.0,
      ]),
    );
    await open(
      tester,
      stored: tableFromControlGrid(corners, _caps.geometry),
      counts: '2:2',
    );
    final grid = painter(tester).grid!;
    expect((grid.columns, grid.rows), (2, 2));
    expect(find.text('2 x 2 points'), findsOneWidget);
    expect(sizeButton(tester, 'free-grid-half').onPressed, isNull);
    expect(sizeButton(tester, 'free-grid-double').onPressed, isNotNull);
    for (final k in ['free-grid-columns', 'free-grid-rows']) {
      expect(tester.widget<SleekStepperInput>(find.byKey(ValueKey(k))).min, 2);
    }
    // The four points are where the table puts them.
    for (var i = 0; i < 4; i++) {
      expect(grid.xAt(i), closeTo(corners.xAt(i), 0.1), reason: 'x$i');
      expect(grid.yAt(i), closeTo(corners.yAt(i), 0.1), reason: 'y$i');
    }

    // A click selects a corner, Tab walks the four and wraps.
    await clickPoint(tester, 3);
    expect(editState().selection.points, {3});
    await key(tester, LogicalKeyboardKey.tab);
    expect(editState().selection.points, {0}, reason: 'wraps to the first');
    await key(tester, LogicalKeyboardKey.tab);
    expect(editState().selection.points, {1});

    // Bezier on the corner's two edges, then a mirror and a 2x.
    await key(tester, LogicalKeyboardKey.keyB);
    expect(editState().curves!.curvedCount, 2);
    expect(painter(tester).handles, isNotEmpty);
    await tapKey(tester, 'free-grid-double');
    final big = editState().current!;
    expect((big.columns, big.rows), (3, 3));
    await tapKey(tester, 'free-grid-half');
    expect((editState().current!.columns, editState().current!.rows), (2, 2));
  });

  dialogTest('1/2 from 3 x 3 gives 2 x 2 and Store writes GGNS1 2:2', (
    tester,
  ) async {
    await open(tester);
    await tapKey(tester, 'free-grid-half');
    expect((editState().current!.columns, editState().current!.rows), (2, 2));
    expect(sizeButton(tester, 'free-grid-half').onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('free-grid-store')));
    await settle(tester);
    expect(fake.warpFor(_ip).gridCounts[1], '2:2');
    expect(container.read(warpEditSessionProvider(_id)).gridCounts, (
      columns: 2,
      rows: 2,
    ));
  });

  dialogTest('resize makes every edge straight', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    expect(editState().curves!.curvedCount, 4);

    await tapKey(tester, 'free-grid-double');
    expect(editState().curves!.curvedCount, 0);
    expect(editState().curves!.hor, hasLength(5));
    expect(editState().curves!.hor.first, hasLength(4));
    expect(painter(tester).handles, isEmpty);

    // Undo brings the old grid, curves and all.
    notifier().undo();
    await tester.pump();
    expect(editState().curves!.curvedCount, 4);
  });

  // ----------------------------------------------------------------- store

  dialogTest('store writes curves into the project with the stored time', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    expect(editState().unstored, isTrue);
    expect(
      container.read(workspaceProvider).single.freeGridCurves,
      isNull,
      reason: 'nothing before the Store',
    );

    await tester.tap(find.byKey(const ValueKey('free-grid-store')));
    await settle(tester);

    final session = container.read(warpEditSessionProvider(_id));
    final field = container.read(workspaceProvider).single.freeGridCurves!;
    final memory = field[WarpSlot.pc1]!;
    expect(session.storedAt, isNotNull);
    expect(memory.storedAt, session.storedAt);
    expect((memory.columns, memory.rows), (3, 3));
    expect(memory.curves, editState().curves);
    expect(memory.curves.curvedCount, 4);
    expect(editState().unstored, isFalse);
    // And no workspace undo step.
    expect(container.read(workspaceProvider.notifier).canUndo, isFalse);
  });

  dialogTest('store without curves removes the memory entry', (tester) async {
    final entry = FreeGridCurves.withMemory(
      null,
      WarpSlot.pc1,
      FreeGridMemoryCurves(
        storedAt: DateTime.utc(2026, 1, 1, 12),
        columns: 3,
        rows: 3,
        curves: _curved().curves,
      ),
    );
    await open(tester, curves: entry);
    expect(container.read(workspaceProvider).single.freeGridCurves, isNotNull);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);

    await tester.tap(find.byKey(const ValueKey('free-grid-store')));
    await settle(tester);

    expect(container.read(workspaceProvider).single.freeGridCurves, isNull);
  });

  dialogTest('reload uses saved curves only when stored time and size match', (
    tester,
  ) async {
    final curved = _curved();
    final table = tableFromCurveGrid(curved, _caps.geometry);
    final stored = DateTime.utc(2026, 1, 1, 12);
    FreeGridCurves field(DateTime at, {int columns = 3}) =>
        FreeGridCurves.withMemory(
          null,
          WarpSlot.pc1,
          FreeGridMemoryCurves(
            storedAt: at,
            columns: columns,
            rows: 3,
            curves: curved.curves,
          ),
        )!;

    // The time and the size match: the edges come back, and the table is
    // the grid with them, nothing to warn about.
    await open(
      tester,
      stored: table,
      storedAt: '20260101120000',
      curves: field(stored),
    );
    expect(editState().curves!.curvedCount, 4);
    expect(editState().unstored, isFalse);
    expect(
      container.read(warpEditSessionProvider(_id)).undescribedDetail,
      isFalse,
    );
    final read = editState().current!;
    expect(read.xAt(4), closeTo(curved.grid.xAt(4), 0.5));

    // Reloading with the same file again gives the same.
    await tester.tap(find.byKey(const ValueKey('free-grid-reload')));
    await settle(tester);
    expect(editState().curves!.curvedCount, 4);

    // Stored again since (the time is another): the handles are not used.
    fake.warpFor(_ip).storedTimes[1] = '20260101120001';
    await tester.tap(find.byKey(const ValueKey('free-grid-reload')));
    await settle(tester);
    expect(editState().curves!.curvedCount, 0);
    expect(editState().unstored, isFalse);
    expect(
      container.read(warpEditSessionProvider(_id)).undescribedDetail,
      isTrue,
      reason: 'the curved table is more than the straight grid describes',
    );

    // The same time but another grid size: not used either.
    fake.warpFor(_ip).storedTimes[1] = '20260101120000';
    container
        .read(workspaceProvider.notifier)
        .setFreeGridCurves(_id, WarpSlot.pc1, null);
    container
        .read(workspaceProvider.notifier)
        .setFreeGridCurves(
          _id,
          WarpSlot.pc1,
          field(stored, columns: 4)[WarpSlot.pc1],
        );
    await tester.tap(find.byKey(const ValueKey('free-grid-reload')));
    await settle(tester);
    expect(editState().curves!.curvedCount, 0);
  });

  // ---------------------------------------------------------- footer, dimming

  dialogTest('put-back failure shows after an earlier failed store', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.keyB);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);

    // The Store fails: the footer says so.
    fake.failWith = 'connection refused';
    await tester.tap(find.byKey(const ValueKey('free-grid-store')));
    await settle(tester);
    expect(find.textContaining('Storing PC-1 failed'), findsOneWidget);

    // Discard and close: the stored table cannot be put back either. The
    // newest problem is the one on the footer.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and close'));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump();
    expect(
      find.text(
        'PC-1 could not be put back on the projector. Discard the changes '
        'again to retry, or Store them.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Storing PC-1 failed'), findsNothing);
    expect(editState().unstored, isTrue);

    // A Store that fails after it has the footer again.
    await tester.tap(find.byKey(const ValueKey('free-grid-store')));
    await settle(tester);
    expect(find.textContaining('Storing PC-1 failed'), findsOneWidget);
    expect(find.textContaining('could not be put back'), findsNothing);
  });

  dialogTest('grid row dims only when disabled', (tester) async {
    await open(tester);
    double opacityOf(WidgetTester tester, String key) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    const fields = ['free-grid-columns', 'free-grid-rows'];

    // Usable: full contrast, and the buttons are live.
    for (final k in fields) {
      expect(opacityOf(tester, k), 1, reason: k);
    }
    expect(sizeButton(tester, 'free-grid-double').onPressed, isNotNull);

    // Put back running (the dialog locks): dimmed.
    notifier().setPuttingBack(true);
    await tester.pump();
    for (final k in fields) {
      expect(opacityOf(tester, k), lessThan(1), reason: '$k puttingBack');
    }
    expect(sizeButton(tester, 'free-grid-double').onPressed, isNull);
    expect(sizeButton(tester, 'free-grid-half').onPressed, isNull);

    // Back to usable.
    notifier().setPuttingBack(false);
    await tester.pump();
    for (final k in fields) {
      expect(opacityOf(tester, k), 1, reason: '$k usable again');
    }
  });

  // ---------------------------------------------------------------- layout

  dialogTest(
    'layout: header, grid group and footer keep their rects across bezier '
    'off on mixed and resize',
    (tester) async {
      await open(tester);
      const keys = [
        'free-grid-canvas-card',
        'free-grid-controls-card',
        'free-grid-undo',
        'free-grid-redo',
        'free-grid-bezier',
        'free-grid-reset-positions',
        'free-grid-mirror-horizontally',
        'free-grid-mirror-vertically',
        'free-grid-columns',
        'free-grid-rows',
        'free-grid-half',
        'free-grid-double',
        'free-grid-store',
        'free-grid-paint',
      ];
      Map<String, Rect> rects() => {
        for (final k in keys) k: tester.getRect(find.byKey(ValueKey(k))),
      };

      await clickPoint(tester, 4);
      final off = rects();
      await key(tester, LogicalKeyboardKey.keyB);
      expect(toggleOf(tester), FreeGridToggle.on);
      expect(rects(), off, reason: 'on');
      await clickPoint(tester, 0, add: true);
      expect(toggleOf(tester), FreeGridToggle.mixed);
      expect(rects(), off, reason: 'mixed');

      await tapKey(tester, 'free-grid-double');
      expect(rects(), off, reason: 'after a resize');
      await tapKey(tester, 'free-grid-double');
      await tapKey(tester, 'free-grid-double');
      await tapKey(tester, 'free-grid-double');
      expect(editState().current!.columns, 33);
      expect(rects(), off, reason: 'at the largest grid');
    },
  );
}
