import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_view.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_curve_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_inverse.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_session_state.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';

void main() {
  // A 1000 x 500 panel with 200 / 100 px of range, on a 500 x 400 canvas.
  const frame = FreeGridFrame(
    panelWidth: 1000,
    panelHeight: 500,
    rangeX: 200,
    rangeY: 100,
    canvas: Size(500, 400),
  );

  group('fit', () {
    test('the panel is centred with a 12 % margin on each side', () {
      final view = frame.fitPanel();
      // Width allows 500 * 0.76 / 1000, height 400 * 0.76 / 500.
      expect(view.zoom, closeTo(0.38, 1e-9));
      final panel = view.rectToScreen(frame.panel);
      expect(panel.center.dx, closeTo(250, 1e-9));
      expect(panel.center.dy, closeTo(200, 1e-9));
      expect(panel.left, closeTo(60, 1e-9));
      // The width is the limit: 12 % of the canvas stays free on each side.
      expect(panel.left, closeTo(500 * 0.12, 1e-9));
    });

    test('the movable range fit shows the whole range', () {
      final view = frame.fitRange();
      final range = view.rectToScreen(frame.range);
      expect(range.left, greaterThan(0));
      expect(range.right, lessThan(500));
      expect(range.top, greaterThan(0));
      expect(range.bottom, lessThan(400));
      expect(range.center.dx, closeTo(250, 1e-9));
      expect(view.zoom, lessThan(frame.fitPanel().zoom));
    });

    test('Fit alternates between the panel and the movable range', () {
      final panel = frame.fitPanel();
      expect(frame.nextFit(panel), FreeGridFit.movableRange);
      final range = frame.applyFit(frame.nextFit(panel));
      expect(range.sameAs(frame.fitRange()), isTrue);
      expect(frame.nextFit(range), FreeGridFit.panel);
      // Any other view fits the panel first.
      final moved = frame.panBy(panel, const Offset(30, 0));
      expect(frame.nextFit(moved), FreeGridFit.panel);
    });

    test('an empty canvas has a neutral view', () {
      const empty = FreeGridFrame(
        panelWidth: 100,
        panelHeight: 100,
        rangeX: 10,
        rangeY: 10,
        canvas: Size.zero,
      );
      expect(empty.fitPanel().zoom, 1);
    });
  });

  group('zoom', () {
    test('the point under the pointer stays under it', () {
      final view = frame.fitPanel();
      const anchor = Offset(130, 150);
      final before = view.toPanel(anchor);
      for (final factor in [1.25, 0.8, 2.0]) {
        final zoomed = frame.zoomAbout(view, anchor, factor);
        expect(zoomed.zoom, closeTo(view.zoom * factor, 1e-9));
        final after = zoomed.toScreen(before);
        expect(after.dx, closeTo(anchor.dx, 1e-9));
        expect(after.dy, closeTo(anchor.dy, 1e-9));
      }
    });

    test('a zoom button zooms about the canvas centre', () {
      final view = frame.fitPanel();
      final centrePoint = view.toPanel(const Offset(250, 200));
      final zoomed = frame.zoomAboutCentre(view, FreeGridFrame.zoomStep);
      final after = zoomed.toScreen(centrePoint);
      expect(after.dx, closeTo(250, 1e-9));
      expect(after.dy, closeTo(200, 1e-9));
      expect(zoomed.zoom, closeTo(view.zoom * 1.25, 1e-9));
    });

    test('out to half the movable range fit, in to 16 times the panel fit', () {
      final view = frame.fitPanel();
      final out = frame.zoomAbout(view, const Offset(250, 200), 1e-6);
      expect(out.zoom, closeTo(frame.fitRange().zoom * 0.5, 1e-9));
      expect(out.zoom, frame.minZoom);
      final inward = frame.zoomAbout(view, const Offset(250, 200), 1e6);
      expect(inward.zoom, closeTo(frame.fitPanel().zoom * 16, 1e-9));
      expect(inward.zoom, frame.maxZoom);
    });
  });

  group('pan', () {
    test('keeps 48 px of the movable range in view', () {
      final view = frame.fitPanel();
      final right = frame.panBy(view, const Offset(100000, 0));
      final rangeRight = right.rectToScreen(frame.range);
      // Its left edge stops 48 px from the canvas' right edge.
      expect(rangeRight.left, closeTo(500 - 48, 1e-9));
      final left = frame.panBy(view, const Offset(-100000, 0));
      expect(left.rectToScreen(frame.range).right, closeTo(48, 1e-9));
      final down = frame.panBy(view, const Offset(0, 100000));
      expect(down.rectToScreen(frame.range).top, closeTo(400 - 48, 1e-9));
      final up = frame.panBy(view, const Offset(0, -100000));
      expect(up.rectToScreen(frame.range).bottom, closeTo(48, 1e-9));
    });

    test('a small pan is applied as it is', () {
      final view = frame.fitPanel();
      final moved = frame.panBy(view, const Offset(12, -7));
      expect(moved.offset, view.offset + const Offset(12, -7));
      expect(moved.zoom, view.zoom);
    });

    test('a view that is too small keeps all of the range in view', () {
      // At the smallest zoom the range is narrower than 48 px on this
      // canvas.
      const small = FreeGridFrame(
        panelWidth: 100,
        panelHeight: 100,
        rangeX: 0,
        rangeY: 0,
        canvas: Size(500, 400),
      );
      final far = small.panBy(small.fitPanel(), const Offset(100000, 0));
      expect(small.canvasRect.overlaps(far.rectToScreen(small.range)), isTrue);
    });
  });

  group('the first view keeps clear of the zoom cluster', () {
    // A 1000 x 500 panel on a 360 x 190 canvas, the cluster 130 x 34 in the
    // bottom right corner.
    const size = Size(360, 190);
    const cluster = Rect.fromLTWH(360 - 8 - 130, 190 - 6 - 34, 130, 34);
    const plain = FreeGridFrame(
      panelWidth: 1000,
      panelHeight: 500,
      rangeX: 200,
      rangeY: 100,
      canvas: size,
    );
    const guarded = FreeGridFrame(
      panelWidth: 1000,
      panelHeight: 500,
      rangeX: 200,
      rangeY: 100,
      canvas: size,
      avoid: cluster,
    );

    test('without it the panel reaches the cluster', () {
      final panel = plain.fitPanel().rectToScreen(plain.panel);
      expect(panel.overlaps(cluster), isTrue);
    });

    test('with it the panel is fitted above the cluster', () {
      final view = guarded.fitPanel();
      final panel = view.rectToScreen(guarded.panel);
      expect(panel.overlaps(cluster), isFalse);
      expect(panel.bottom, lessThan(cluster.top));
      expect(panel.top, greaterThan(0));
      expect(view.zoom, lessThan(plain.fitPanel().zoom));
      // Still centred across the canvas.
      expect(panel.center.dx, closeTo(size.width / 2, 1e-9));
    });

    test('a panel that is clear of it keeps the plain fit', () {
      const roomy = Size(900, 700);
      const clear = FreeGridFrame(
        panelWidth: 1000,
        panelHeight: 500,
        rangeX: 200,
        rangeY: 100,
        canvas: roomy,
        avoid: Rect.fromLTWH(900 - 10 - 100, 700 - 8 - 34, 100, 34),
      );
      const bare = FreeGridFrame(
        panelWidth: 1000,
        panelHeight: 500,
        rangeX: 200,
        rangeY: 100,
        canvas: roomy,
      );
      expect(clear.fitPanel().sameAs(bare.fitPanel()), isTrue);
    });

    test('Fit toggles from the guarded view', () {
      final view = guarded.fitPanel();
      expect(guarded.nextFit(view), FreeGridFit.movableRange);
      expect(guarded.nextFit(guarded.fitRange()), FreeGridFit.panel);
    });
  });

  group('movable range frame', () {
    test('shows while some of its outline is in view', () {
      expect(frame.rangeFrameVisible(frame.fitRange()), isTrue);
      expect(frame.rangeFrameVisible(frame.fitPanel()), isTrue);
    });

    test('is dropped once the canvas lies inside it', () {
      final zoomed = frame.zoomAbout(
        frame.fitPanel(),
        const Offset(250, 200),
        1e6,
      );
      expect(frame.rangeFrameVisible(zoomed), isFalse);
    });

    test('is dropped when it is out of view', () {
      const wide = FreeGridFrame(
        panelWidth: 3840,
        panelHeight: 2400,
        rangeX: 1200,
        rangeY: 1200,
        canvas: Size(500, 400),
      );
      // Fitting the panel with a margin leaves the far range off the canvas.
      expect(wide.rangeFrameVisible(wide.fitPanel()), isFalse);
      expect(wide.rangeFrameVisible(wide.fitRange()), isTrue);
    });
  });

  group('point radius', () {
    test('is big on coarse grids and a dot on dense ones', () {
      expect(freeGridPointRadius(2), 4.5);
      expect(freeGridPointRadius(3), 4.5);
      expect(freeGridPointRadius(4), 4.2);
      expect(freeGridPointRadius(5), 4.2);
      expect(freeGridPointRadius(6), 4.0);
      expect(freeGridPointRadius(9), 4.0);
      expect(freeGridPointRadius(10), 3.0);
      expect(freeGridPointRadius(16), 3.0);
      expect(freeGridPointRadius(17), 2.0);
      expect(freeGridPointRadius(33), 2.0);
    });

    test('a compact canvas takes 0.5 less, never below 2', () {
      expect(freeGridPointRadius(3, compact: true), 4.0);
      expect(freeGridPointRadius(5, compact: true), closeTo(3.7, 1e-9));
      expect(freeGridPointRadius(9, compact: true), 3.5);
      expect(freeGridPointRadius(16, compact: true), 2.5);
      expect(freeGridPointRadius(17, compact: true), 2.0);
      expect(freeGridPointRadius(33, compact: true), 2.0);
    });
  });

  group('table lines', () {
    test('are at least 8 px apart on the canvas', () {
      // 32 px nodes at a zoom of 0.17 are 5.4 px apart: every second line.
      expect(freeGridDenseStride(32, 0.17), 2);
      expect(freeGridDenseStride(32, 0.5), 1);
      expect(freeGridDenseStride(16, 0.1), 5);
      for (final (step, zoom) in [(32.0, 0.05), (16.0, 0.3), (64.0, 0.01)]) {
        final stride = freeGridDenseStride(step, zoom);
        expect(stride * step * zoom, greaterThanOrEqualTo(8));
      }
    });

    test('show below 17 columns of control points', () {
      expect(freeGridDenseLinesBelowColumns, 17);
    });
  });

  group('note', () {
    final caps = lookupWarpModelCaps('001c_00_26')!;
    final wuxga = lookupWarpModelCaps('0016_00_26')!;

    test('a memory that could not be read is neutral', () {
      final note = freeGridNote(
        const WarpSessionState(phase: WarpSessionPhase.failed),
      );
      expect(note.kind, FreeGridNoteKind.notRead);
      expect(note.isWarning, isFalse);
    });

    test('the warning texts spell color the US way and name the grid', () {
      final s = WarpSessionState(
        caps: caps,
        gridCounts: (columns: 9, rows: 7),
        readOnlyReason: WarpReadOnlyReason.colourPlanes,
      );
      expect(
        freeGridWarningText(freeGridNote(s), s),
        'This memory holds one table per color, the editor cannot change it.',
      );
      final detail = WarpSessionState(
        caps: caps,
        table: identityWarpTable(caps.geometry),
        gridCounts: (columns: 9, rows: 7),
        undescribedDetail: true,
      );
      expect(
        freeGridWarningText(freeGridNote(detail), detail),
        contains('detail a 9 x 7 grid cannot describe'),
      );
      expect(
        freeGridWarningText(const FreeGridNote(FreeGridNoteKind.hint), s),
        '',
      );
    });

    test('a shape no grid describes: the closest one, on older models', () {
      final older = lookupWarpModelCaps('6e_00_26')!;
      WarpSessionState closest(WarpModelCaps caps, {bool agreed = false}) =>
          WarpSessionState(
            caps: caps,
            table: identityWarpTable(caps.geometry),
            controlGrid: WarpControlGrid.identity(
              columns: 33,
              rows: 20,
              panelWidth: caps.panelWidth,
              panelHeight: caps.panelHeight,
            ),
            residual: 4.21,
            undescribedDetail: true,
            readOnlyReason: agreed ? null : WarpReadOnlyReason.closestGrid,
          );
      final asks = closest(older);
      final note = freeGridNote(asks);
      expect(note.kind, FreeGridNoteKind.closestGrid);
      expect(note.isWarning, isTrue);
      expect(
        freeGridWarningShortText(note, asks),
        'No grid size fits the stored shape.',
      );
      expect(
        freeGridWarningText(note, asks),
        'No grid size describes the shape stored in this memory, for example '
        'because it has curved edges. The canvas shows the stored shape. The '
        'closest grid, 33 x 20 points, is up to 4.3 px off. Nothing changes '
        'until you choose to edit it.',
      );
      final agreed = closest(older, agreed: true);
      expect(freeGridNote(agreed).kind, FreeGridNoteKind.undescribed);
      expect(
        freeGridWarningShortText(freeGridNote(agreed), agreed),
        'Closest grid, up to 4.3 px off. Store replaces the shape.',
      );
      expect(
        freeGridWarningText(freeGridNote(agreed), agreed),
        'This is the closest grid, it started up to 4.3 px off the shape '
        'stored in this memory. Store replaces that shape with the grid.',
      );
      // Newer models keep their words.
      final newer = closest(caps, agreed: true);
      expect(
        freeGridWarningShortText(freeGridNote(newer), newer),
        contains('grid cannot hold this detail, editing replaces it.'),
      );
    });

    WarpSessionState ready({
      WarpModelCaps? useCaps,
      WarpControlGrid? grid,
      WarpTable? table,
      WarpReadOnlyReason? readOnly,
      bool undescribed = false,
      WarpSessionPhase phase = WarpSessionPhase.ready,
    }) {
      final c = useCaps ?? caps;
      return WarpSessionState(
        phase: phase,
        caps: c,
        table: table ?? identityWarpTable(c.geometry),
        controlGrid:
            grid ??
            (readOnly == null
                ? WarpControlGrid.identity(
                    columns: 3,
                    rows: 3,
                    panelWidth: c.panelWidth,
                    panelHeight: c.panelHeight,
                  )
                : null),
        readOnlyReason: readOnly,
        undescribedDetail: undescribed,
      );
    }

    WarpControlGrid folded() {
      final grid = WarpControlGrid.identity(
        columns: 3,
        rows: 3,
        panelWidth: caps.panelWidth,
        panelHeight: caps.panelHeight,
      );
      // The centre point moves to the top left corner: its four cells fold.
      grid.points[8] = 0;
      grid.points[9] = 0;
      return grid;
    }

    test('a calm memory shows the hint', () {
      final note = freeGridNote(ready());
      expect(note.kind, FreeGridNoteKind.hint);
      expect(note.isWarning, isFalse);
    });

    test('read-only reasons come first', () {
      expect(
        freeGridNote(ready(readOnly: WarpReadOnlyReason.fit, undescribed: true))
            .kind,
        FreeGridNoteKind.readOnlyFit,
      );
      expect(
        freeGridNote(ready(readOnly: WarpReadOnlyReason.colourPlanes)).kind,
        FreeGridNoteKind.readOnlyPlanes,
      );
    });

    test('undescribed detail comes before folded cells', () {
      final note = freeGridNote(ready(grid: folded(), undescribed: true));
      expect(note.kind, FreeGridNoteKind.undescribed);
      expect(note.isWarning, isTrue);
    });

    test('points below -512 px on a WUXGA model', () {
      final table = identityWarpTable(wuxga.geometry);
      table.planes.first.points[0] = -600;
      final note = freeGridNote(
        ready(useCaps: wuxga, table: table, grid: folded()),
      );
      expect(note.kind, FreeGridNoteKind.belowLegacyLimit);
      // The same table on a model without that limit says nothing.
      final other = identityWarpTable(caps.geometry);
      other.planes.first.points[0] = -600;
      expect(freeGridNote(ready(table: other)).kind, FreeGridNoteKind.hint);
    });

    test('folded cells are counted', () {
      final note = freeGridNote(ready(grid: folded()));
      expect(note.kind, FreeGridNoteKind.folded);
      expect(note.foldedCells, foldedControlCells(folded()).length);
      expect(note.foldedCells, greaterThan(0));
    });

    test('folded cells of a model that cannot show them', () {
      const more = FreeGridNote(FreeGridNoteKind.folded, foldedCells: 12);
      for (final id in ['6d_00_26', '6e_00_26', '6a_00_26', '6f_00_26']) {
        final s = ready(useCaps: lookupWarpModelCaps(id));
        expect(
          freeGridWarningText(more, s),
          'The grid folds over itself, this model cannot show or store it.',
        );
        expect(
          freeGridWarningShortText(more, s),
          'The grid folds, not shown or stored.',
        );
      }
      for (final id in ['001c_00_26', '59_00_26', '5a_00_28']) {
        final s = ready(useCaps: lookupWarpModelCaps(id));
        expect(
          freeGridWarningText(more, s),
          '12 cells are folded, the image shows them mirrored.',
        );
        expect(
          freeGridWarningShortText(more, s),
          '12 cells are folded, shown mirrored.',
        );
      }
    });

    test('there the note goes by the table that is stored, as Store does', () {
      final rz770 = lookupWarpModelCaps('6e_00_26')!;
      final flat = WarpControlGrid.identity(
        columns: 3,
        rows: 3,
        panelWidth: 1920,
        panelHeight: 1200,
      );
      // An edge that is bent past the next one: no control cell folds.
      final bezier = setBezierOnSelection(
        WarpCurveGrid(grid: flat, curves: WarpCurves.straight(3, 3)),
        {for (var i = 0; i < 9; i++) i},
        on: true,
      );
      final bent = WarpCurveGrid(
        grid: flat,
        curves: WarpCurves(
          hor: [
            for (final (r, row) in bezier.curves.hor.indexed)
              [
                for (final e in row)
                  r == 0 && e != null
                      ? WarpEdgeCurve(
                          h1x: e.h1x,
                          h1y: e.h1y + 1100,
                          h2x: e.h2x,
                          h2y: e.h2y + 1100,
                        )
                      : e,
              ],
          ],
          ver: bezier.curves.ver,
        ),
      );
      expect(foldedControlCells(flat), isEmpty);
      final s = ready(useCaps: rz770, grid: flat);
      expect(
        freeGridNoteWithEdits(s, bent, unstored: true).kind,
        FreeGridNoteKind.folded,
      );
      expect(
        whyNoWorkingTable(tableFromCurveGrid(bent, rz770.geometry), rz770),
        isNotNull,
      );
      // Another model counts the cells, as before.
      expect(
        freeGridNoteWithEdits(
          ready(useCaps: lookupWarpModelCaps('59_00_26'), grid: flat),
          bent,
          unstored: true,
        ).kind,
        isNot(FreeGridNoteKind.folded),
      );

      // A cell that is not convex can count as folded and be stored: over
      // many grids the note says what Store does.
      final random = math.Random(4);
      var differ = 0;
      for (var n = 0; n < 400; n++) {
        final grid = WarpControlGrid(
          columns: 3,
          rows: 3,
          panelWidth: 1920,
          panelHeight: 1200,
          points: Float64List.fromList([
            for (final v in flat.points)
              v + (random.nextDouble() * 2 - 1) * 380,
          ]),
        );
        final table = tableFromControlGrid(grid, rz770.geometry);
        final note = freeGridNote(
          ready(useCaps: rz770),
          grid: grid,
          table: table,
        );
        if (note.kind == FreeGridNoteKind.belowLegacyLimit) continue;
        final folds = whyNoWorkingTable(table, rz770) != null;
        expect(note.kind == FreeGridNoteKind.folded, folds);
        if (foldedControlCells(grid).isNotEmpty != folds) differ++;
      }
      expect(differ, greaterThan(0));
    });

    test('while a memory is read or written, the backup line', () {
      expect(
        freeGridNote(const WarpSessionState(phase: WarpSessionPhase.loading))
            .kind,
        FreeGridNoteKind.loadingBackup,
      );
      expect(
        freeGridNote(ready(phase: WarpSessionPhase.storing)).kind,
        FreeGridNoteKind.storingBackup,
      );
    });
  });

  test('a time is shown as local date and minutes', () {
    expect(
      freeGridTimeLabel(DateTime(2026, 11, 20, 14, 32)),
      '2026-11-20 14:32',
    );
    expect(freeGridTimeLabel(DateTime(2026, 1, 2, 3, 4)), '2026-01-02 03:04');
    // A UTC time is converted to local time first.
    final utc = DateTime.utc(2026, 11, 20, 14, 32);
    expect(freeGridTimeLabel(utc), freeGridTimeLabel(utc.toLocal()));
  });
}
