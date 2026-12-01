import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_editing.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_view.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';

WarpControlGrid _grid({int columns = 5, int rows = 4}) =>
    WarpControlGrid.identity(
      columns: columns,
      rows: rows,
      panelWidth: 400,
      panelHeight: 300,
    );

WarpCurveGrid _cg(WarpControlGrid grid) => WarpCurveGrid(
  grid: grid,
  curves: WarpCurves.straight(grid.columns, grid.rows),
);

void main() {
  test('selection click replaces, modifier click adds', () {
    var s = freeGridClickPoint(FreeGridSelection.empty, 3, add: false);
    expect(s.points, {3});
    expect(s.last, 3);

    s = freeGridClickPoint(s, 7, add: false);
    expect(s.points, {7});

    s = freeGridClickPoint(s, 9, add: true);
    expect(s.points, {7, 9});
    expect(s.last, 9);

    // Only adds: a selected point clicked with the modifier changes nothing.
    final again = freeGridClickPoint(s, 7, add: true);
    expect(again, s);
    expect(again.last, 9);

    // Without the modifier a point of a selection takes it over.
    expect(freeGridClickPoint(s, 7, add: false).points, {7});
  });

  test('rubber band selects points inside the rectangle', () {
    final grid = _grid(); // x: 0 100 200 300 400, y: 0 100 200 300
    expect(freeGridPointsInRect(grid, const Rect.fromLTRB(90, 90, 210, 210)), {
      6,
      7,
      11,
      12,
    });
    // Edges count.
    expect(
      freeGridPointsInRect(grid, const Rect.fromLTRB(100, 100, 100, 100)),
      {6},
    );
    expect(
      freeGridPointsInRect(grid, const Rect.fromLTRB(-50, -50, -10, -10)),
      isEmpty,
    );

    const before = FreeGridSelection(points: {0, 1}, last: 1);
    final replaced = freeGridSelectArea(before, {6, 7}, add: false);
    expect(replaced.points, {6, 7});
    expect(replaced.last, isNull);
    expect(replaced.anchor, 6);
    final added = freeGridSelectArea(before, {6, 7}, add: true);
    expect(added.points, {0, 1, 6, 7});
    expect(added.last, 1);
    // An empty area clears the selection, and adds nothing with the modifier.
    expect(freeGridSelectArea(before, {}, add: false).isEmpty, isTrue);
    expect(freeGridSelectArea(before, {}, add: true), before);
  });

  test('tab order wraps rows and the grid', () {
    final grid = _grid(columns: 3, rows: 2); // 6 points
    int? tab(int at, {bool reverse = false}) => freeGridTabTarget(
      grid,
      FreeGridSelection(points: {at}, last: at),
      reverse: reverse,
    );
    expect(tab(0), 1);
    expect(tab(2), 3, reason: 'the end of a row goes to the next row');
    expect(tab(5), 0, reason: 'the last point wraps to the first');
    expect(tab(3, reverse: true), 2);
    expect(tab(0, reverse: true), 5, reason: 'the first wraps to the last');
    expect(
      freeGridTabTarget(grid, FreeGridSelection.empty, reverse: false),
      isNull,
    );
  });

  test('tab collapses a multi selection after the last clicked point', () {
    final grid = _grid();
    const s = FreeGridSelection(points: {3, 5, 8}, last: 5);
    expect(freeGridTabTarget(grid, s, reverse: false), 6);
    expect(freeGridTabTarget(grid, s, reverse: true), 4);
    // After a rubber band there is no last clicked point: the first one.
    const band = FreeGridSelection(points: {8, 3});
    expect(freeGridTabTarget(grid, band, reverse: false), 4);
  });

  test('mixed values per axis', () {
    final grid = _grid();
    // A column: same x, different y.
    final column = {2, 7, 12};
    expect(
      freeGridFieldValue(grid, column, FreeGridField.positionX),
      const FreeGridFieldValue.single(200),
    );
    expect(
      freeGridFieldValue(grid, column, FreeGridField.positionY),
      const FreeGridFieldValue.mixed(),
    );
    expect(
      freeGridFieldValue(grid, column, FreeGridField.offsetX),
      const FreeGridFieldValue.single(0),
    );
    // Nothing is corrected: every offset is 0, until one point moves.
    expect(
      freeGridFieldValue(grid, column, FreeGridField.offsetY),
      const FreeGridFieldValue.single(0),
    );
    final bent = setControlOffset(grid, {7}, dy: 9, rangeX: 1200, rangeY: 1200);
    expect(
      freeGridFieldValue(bent, column, FreeGridField.offsetY),
      const FreeGridFieldValue.mixed(),
    );
    expect(
      freeGridFieldValue(grid, {}, FreeGridField.positionX).isNone,
      isTrue,
    );

    // Values that round to the same whole px are one value.
    final moved = setControlPosition(
      grid,
      {1},
      x: 100.3,
      rangeX: 1200,
      rangeY: 1200,
    );
    expect(
      freeGridFieldValue(moved, {1, 6}, FreeGridField.positionX),
      const FreeGridFieldValue.single(100),
    );
    expect(
      freeGridFieldValue(
        setControlOffset(grid, {2}, dx: -618, rangeX: 1200, rangeY: 1200),
        {2},
        FreeGridField.offsetX,
      ),
      const FreeGridFieldValue.single(-618),
    );
  });

  test('typed position aligns and typed offset equalises within the range', () {
    final grid = moveControlSelection(
      _grid(),
      {6, 7},
      13,
      7,
      rangeX: 600,
      rangeY: 600,
    ).grid;
    final aligned = freeGridApplyField(
      grid,
      {6, 12},
      FreeGridField.positionX,
      150,
      rangeX: 600,
      rangeY: 600,
    );
    expect(aligned.xAt(6), 150);
    expect(aligned.xAt(12), 150);
    expect(aligned.yAt(6), grid.yAt(6), reason: 'the other axis is kept');

    final equal = freeGridApplyField(
      grid,
      {6, 12},
      FreeGridField.offsetY,
      25,
      rangeX: 600,
      rangeY: 600,
    );
    expect(equal.offsetAt(6).dy, 25);
    expect(equal.offsetAt(12).dy, 25);
    expect(equal.xAt(6), grid.xAt(6));

    // Held in the movable range: the panel is 400 wide, the range 600.
    final far = freeGridApplyField(
      grid,
      {6, 12},
      FreeGridField.positionX,
      99999,
      rangeX: 600,
      rangeY: 600,
    );
    expect(far.xAt(6), 1000);
    expect(far.xAt(12), 1000);
    final near = freeGridApplyField(
      grid,
      {6},
      FreeGridField.offsetX,
      -99999,
      rangeX: 600,
      rangeY: 600,
    );
    expect(near.xAt(6), -600);
  });

  test('history undo redo and limits', () {
    final a = _cg(_grid());
    final b = _cg(
      moveControlSelection(a.grid, {0}, 5, 0, rangeX: 600, rangeY: 600).grid,
    );
    final c = _cg(
      moveControlSelection(b.grid, {0}, 5, 0, rangeX: 600, rangeY: 600).grid,
    );

    var h = FreeGridHistory.empty;
    expect(h.canUndo, isFalse);
    expect(h.undo(a), isNull);
    expect(h.redo(a), isNull);

    h = h.push(a).push(b);
    final undone = h.undo(c)!;
    expect(undone.grid, same(b));
    expect(undone.history.canRedo, isTrue);
    final undone2 = undone.history.undo(undone.grid)!;
    expect(undone2.grid, same(a));
    expect(undone2.history.canUndo, isFalse);

    final redone = undone2.history.redo(undone2.grid)!;
    expect(redone.grid, same(b));
    expect(redone.history.canUndo, isTrue);

    // A new step drops what could be redone.
    expect(undone.history.push(b).canRedo, isFalse);

    // The oldest steps go beyond the limit.
    var long = FreeGridHistory.empty;
    for (var i = 0; i < FreeGridHistory.limit + 5; i++) {
      long = long.push(i.isEven ? a : b);
    }
    expect(long.undoStack.length, FreeGridHistory.limit);
  });

  test('unstored compares with last stored', () {
    final base = _cg(_grid());
    expect(freeGridUnstored(null, base), isFalse);
    expect(freeGridUnstored(base, null), isFalse);
    expect(freeGridUnstored(base, base), isFalse);
    // Equal points in another object are not an edit.
    expect(freeGridUnstored(_cg(_grid()), base), isFalse);

    final moved = _cg(
      moveControlSelection(base.grid, {4}, 1, 0, rangeX: 600, rangeY: 600).grid,
    );
    expect(freeGridUnstored(moved, base), isTrue);
    final back = _cg(
      moveControlSelection(
        moved.grid,
        {4},
        -1,
        0,
        rangeX: 600,
        rangeY: 600,
      ).grid,
    );
    expect(freeGridUnstored(back, base), isFalse);
    expect(freeGridUnstored(_cg(_grid(columns: 6)), base), isTrue);
  });

  test('unstored sees an edge that turned Bezier or a handle that moved', () {
    final base = _cg(_grid());
    final bezier = setBezierOnSelection(base, {6}, on: true);
    expect(freeGridUnstored(bezier, base), isTrue);
    expect(
      freeGridUnstored(setBezierOnSelection(bezier, {6}, on: false), base),
      isFalse,
    );
    final handle = FreeGridHandle(
      vertical: false,
      row: 1,
      column: 1,
      second: false,
    );
    final bent = freeGridSetHandle(bezier, handle, 220, 190);
    expect(freeGridUnstored(bent, bezier), isTrue);
    expect(
      freeGridUnstored(freeGridSetHandle(bent, handle, 220.001, 190.001), bent),
      isFalse,
      reason: 'below the tolerance of a point',
    );
  });

  test('selection captions name the count, column and row', () {
    final grid = _grid(); // 5 columns
    String caption(Set<int> p, {bool compact = false}) =>
        freeGridSelectionCaption(grid, p, compact: compact);
    expect(caption({}), 'none');
    expect(caption({7}), 'column 3, row 2');
    expect(caption({7}, compact: true), '1 point, column 3, row 2');
    expect(caption({2, 7, 12}), '3 points, column 3');
    expect(caption({5, 6, 7}), '3 points, row 2');
    expect(caption({0, 7}), '2 points');
    expect(caption({0, 7}, compact: true), '2 points');
  });

  test('drag chip signs the applied offset', () {
    expect(freeGridDragChip(96, 0), 'X +96 Y 0');
    expect(freeGridDragChip(-3.4, 12.6), 'X -3 Y +13');
  });

  test('the folded corner is the most moved corner of the first fold', () {
    expect(freeGridFoldedCorner(_grid()), isNull);
    // Point 1 (column 1, row 0) moved far past point 2: the cells either side
    // of it fold.
    final folded = moveControlSelection(
      _grid(),
      {6},
      250,
      0,
      rangeX: 600,
      rangeY: 600,
    ).grid;
    final corner = freeGridFoldedCorner(folded);
    expect(corner, 6);
  });

  test('reveal pans only when the point is off the canvas', () {
    const frame = FreeGridFrame(
      panelWidth: 400,
      panelHeight: 300,
      rangeX: 100,
      rangeY: 100,
      canvas: Size(300, 200),
    );
    final view = frame.fitPanel();
    expect(frame.revealPoint(view, const Offset(200, 150)), same(view));
    final shown = frame.revealPoint(view, const Offset(480, 150));
    expect(shown.zoom, view.zoom);
    final s = shown.toScreen(const Offset(480, 150));
    expect(s.dx, lessThanOrEqualTo(300));
    expect(s.dx, greaterThan(200));
  });
}
