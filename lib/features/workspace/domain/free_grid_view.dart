import 'dart:math' as math;
import 'dart:ui';

import '../../../core/services/warp_transfer.dart';
import 'warp_codec.dart';
import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';
import 'warp_inverse.dart';
import 'warp_model_caps.dart';
import 'warp_session_state.dart';
import 'warp_table.dart';

/// The Free grid canvas' view math: where panel pixels land on the canvas,
/// and the zoom and pan rules. Pure, so it is tested without a widget.
///
/// A [FreeGridView] maps panel px to canvas px as `screen = panel * zoom +
/// offset`. The [FreeGridFrame] knows the panel, the movable range around it
/// and the canvas, and keeps every view it produces inside the rules.
class FreeGridView {
  const FreeGridView({required this.zoom, required this.offset});

  /// Canvas px per panel px.
  final double zoom;

  /// Where panel (0, 0) sits on the canvas.
  final Offset offset;

  Offset toScreen(Offset panel) => panel * zoom + offset;

  Offset toPanel(Offset screen) => (screen - offset) / zoom;

  Rect rectToScreen(Rect panel) =>
      Rect.fromPoints(toScreen(panel.topLeft), toScreen(panel.bottomRight));

  /// Whether this view is the same as [other] within half a pixel.
  bool sameAs(FreeGridView other) =>
      (zoom - other.zoom).abs() < 1e-6 * math.max(1, zoom) &&
      (offset - other.offset).distance < 0.5;

  @override
  bool operator ==(Object other) =>
      other is FreeGridView && other.zoom == zoom && other.offset == offset;

  @override
  int get hashCode => Object.hash(zoom, offset);
}

/// What a click on Fit does next.
enum FreeGridFit { panel, movableRange }

/// The panel, its movable range and the canvas they are shown on.
class FreeGridFrame {
  const FreeGridFrame({
    required this.panelWidth,
    required this.panelHeight,
    required this.rangeX,
    required this.rangeY,
    required this.canvas,
    this.avoid,
  });

  /// A part of the canvas the drawing must stay clear of at the first view
  /// (the zoom cluster), in canvas px. When the panel fit would put the
  /// panel under it, the fit is made in the canvas above it instead.
  final Rect? avoid;

  final int panelWidth;
  final int panelHeight;

  /// How far a point may leave the panel on each side.
  final int rangeX;
  final int rangeY;
  final Size canvas;

  /// The share of the canvas left empty on each side of the panel at the
  /// first view.
  static const double panelMargin = 0.12;

  /// A thinner margin when the whole movable range is fitted.
  static const double rangeMargin = 0.03;

  /// Zoom steps of the zoom buttons.
  static const double zoomStep = 1.25;

  /// How far out the view may go, relative to the movable range fit, and how
  /// far in, relative to the panel fit.
  static const double minZoomOfRangeFit = 0.5;
  static const double maxZoomOfPanelFit = 16;

  /// The least of the movable range, in canvas px, that must stay in view
  /// when panning.
  static const double keepInView = 48;

  Rect get panel =>
      Rect.fromLTWH(0, 0, panelWidth.toDouble(), panelHeight.toDouble());

  Rect get range => Rect.fromLTRB(
    -rangeX.toDouble(),
    -rangeY.toDouble(),
    (panelWidth + rangeX).toDouble(),
    (panelHeight + rangeY).toDouble(),
  );

  Rect get canvasRect => Offset.zero & canvas;

  FreeGridView _fit(Rect target, double margin, {Rect? area}) {
    final within = area ?? canvasRect;
    if (within.isEmpty || target.isEmpty) {
      return const FreeGridView(zoom: 1, offset: Offset.zero);
    }
    final usable = 1 - 2 * margin;
    final zoom = math.min(
      within.width * usable / target.width,
      within.height * usable / target.height,
    );
    return FreeGridView(
      zoom: zoom,
      offset: within.center - target.center * zoom,
    );
  }

  /// The panel centred with [panelMargin] on each side: the first view. It
  /// keeps clear of [avoid]: when the panel would reach it, the panel is
  /// fitted in the canvas above it.
  FreeGridView fitPanel() {
    final view = _fit(panel, panelMargin);
    final avoid = this.avoid;
    if (avoid == null || !view.rectToScreen(panel).overlaps(avoid)) return view;
    return _fit(
      panel,
      panelMargin,
      area: Rect.fromLTRB(0, 0, canvas.width, math.max(1, avoid.top)),
    );
  }

  /// The whole movable range in view.
  FreeGridView fitRange() => _fit(range, rangeMargin);

  double get minZoom => fitRange().zoom * minZoomOfRangeFit;

  double get maxZoom => fitPanel().zoom * maxZoomOfPanelFit;

  /// What the Fit button does next: it fits the movable range when the view
  /// is the panel fit already, and the panel otherwise.
  FreeGridFit nextFit(FreeGridView view) =>
      view.sameAs(fitPanel()) ? FreeGridFit.movableRange : FreeGridFit.panel;

  FreeGridView applyFit(FreeGridFit fit) => switch (fit) {
    FreeGridFit.panel => fitPanel(),
    FreeGridFit.movableRange => fitRange(),
  };

  /// [view] with its zoom multiplied by [factor] (limited), the panel point
  /// under [anchor] staying under it.
  FreeGridView zoomAbout(FreeGridView view, Offset anchor, double factor) {
    final zoom = (view.zoom * factor).clamp(minZoom, maxZoom);
    if (zoom == view.zoom) return view;
    final panelPoint = view.toPanel(anchor);
    return clampView(
      FreeGridView(zoom: zoom, offset: anchor - panelPoint * zoom),
    );
  }

  FreeGridView zoomAboutCentre(FreeGridView view, double factor) =>
      zoomAbout(view, canvas.center(Offset.zero), factor);

  FreeGridView panBy(FreeGridView view, Offset delta) =>
      clampView(FreeGridView(zoom: view.zoom, offset: view.offset + delta));

  /// [view] with the zoom limited and the offset moved so that part of the
  /// movable range stays in view.
  FreeGridView clampView(FreeGridView view) {
    final zoom = view.zoom.clamp(minZoom, maxZoom);
    final r = Rect.fromLTRB(
      range.left * zoom,
      range.top * zoom,
      range.right * zoom,
      range.bottom * zoom,
    );
    // The range's screen edges are `r + offset`. Keep [keep] px of it
    // between the canvas edges, or all of it when it is smaller than that.
    double axis(double offset, double lo, double hi, double extent) {
      final keep = math.min(keepInView, hi - lo);
      return offset.clamp(keep - hi, extent - keep - lo);
    }

    return FreeGridView(
      zoom: zoom,
      offset: Offset(
        axis(view.offset.dx, r.left, r.right, canvas.width),
        axis(view.offset.dy, r.top, r.bottom, canvas.height),
      ),
    );
  }

  /// [view] panned, with its zoom kept, just far enough that the panel point
  /// [target] is on the canvas with [margin] px to spare; [view] itself when
  /// it is already.
  FreeGridView revealPoint(
    FreeGridView view,
    Offset target, {
    double margin = 24,
  }) {
    final area = canvasRect.deflate(math.min(margin, canvas.shortestSide / 4));
    final s = view.toScreen(target);
    double shift(double v, double lo, double hi) =>
        v < lo ? lo - v : (v > hi ? hi - v : 0);
    final dx = shift(s.dx, area.left, area.right);
    final dy = shift(s.dy, area.top, area.bottom);
    if (dx == 0 && dy == 0) return view;
    return panBy(view, Offset(dx, dy));
  }

  /// Whether the dashed movable range frame shows on the canvas: it does
  /// while some of its outline is in view, not when the canvas lies wholly
  /// inside it or wholly outside.
  bool rangeFrameVisible(FreeGridView view) {
    final frame = view.rectToScreen(range);
    final canvasRect = this.canvasRect;
    if (!frame.overlaps(canvasRect)) return false;
    final enclosesCanvas =
        frame.left <= 0 &&
        frame.top <= 0 &&
        frame.right >= canvas.width &&
        frame.bottom >= canvas.height;
    return !enclosesCanvas;
  }
}

/// The radius, in canvas px, of a control point on a grid of [columns]: big
/// on a coarse grid, a dot on a dense one. [compact] canvases take 0.5 less,
/// never below 2.
double freeGridPointRadius(int columns, {bool compact = false}) {
  final radius = switch (columns) {
    <= 3 => 4.5,
    <= 5 => 4.2,
    <= 9 => 4.0,
    <= 16 => 3.0,
    _ => 2.0,
  };
  return compact ? math.max(2.0, radius - 0.5) : radius;
}

/// The dense table's faint lines only show on a grid below this many
/// columns; beyond it they would hide the control grid.
const int freeGridDenseLinesBelowColumns = 17;

/// The least gap, in canvas px, between two faint table lines.
const double freeGridDenseLineGap = 8;

/// How many table nodes to skip between two drawn lines so that they are at
/// least [freeGridDenseLineGap] px apart on the canvas.
int freeGridDenseStride(double stepPanelPx, double zoom) {
  final gap = stepPanelPx * zoom;
  if (gap <= 0) return 1;
  return math.max(1, (freeGridDenseLineGap / gap).ceil());
}

/// What the canvas card's note line says, highest priority first.
enum FreeGridNoteKind {
  /// The memory cannot be shown as a grid at all.
  readOnlyFit,

  /// The memory holds one table per colour.
  readOnlyPlanes,

  /// No grid describes the memory, and the operator has not agreed to edit
  /// the closest one.
  closestGrid,

  /// The table has detail the grid cannot describe.
  undescribed,

  /// Some points are below the limit other tools can read.
  belowLegacyLimit,

  /// Some cells are folded; see [FreeGridNote.foldedCells].
  folded,

  /// A memory is being read.
  loadingBackup,

  /// A memory is being written.
  storingBackup,

  /// The memory could not be read: there is nothing to edit.
  notRead,

  /// Nothing to warn about: how to select.
  hint,
}

class FreeGridNote {
  const FreeGridNote(this.kind, {this.foldedCells = 0});

  final FreeGridNoteKind kind;
  final int foldedCells;

  /// The warnings carry the warning icon.
  bool get isWarning => switch (kind) {
    FreeGridNoteKind.readOnlyFit ||
    FreeGridNoteKind.readOnlyPlanes ||
    FreeGridNoteKind.closestGrid ||
    FreeGridNoteKind.undescribed ||
    FreeGridNoteKind.belowLegacyLimit ||
    FreeGridNoteKind.folded => true,
    FreeGridNoteKind.loadingBackup ||
    FreeGridNoteKind.storingBackup ||
    FreeGridNoteKind.notRead ||
    FreeGridNoteKind.hint => false,
  };
}

/// Whether the projector works with the inverse of the table: a grid that folds
/// has none.
bool _foldsAreLost(WarpSessionState s) =>
    s.caps?.workingTable == WarpWorkingTable.inverted;

/// The closest grid of a memory that no grid describes, for the texts that ask
/// the operator to edit it: `33 x 20` and how far it is from what is stored,
/// rounded up, `4.3 px`.
({String size, String difference}) freeGridClosest(WarpSessionState s) {
  final grid = s.controlGrid!;
  final difference = (s.residual! * 10).ceil() / 10;
  return (
    size: '${grid.columns} x ${grid.rows}',
    difference: '${difference.toStringAsFixed(1)} px',
  );
}

/// The text of a warning note (the six kinds with [FreeGridNote.isWarning]);
/// the empty string for the others. It is the canvas card's note line, and the
/// footer's message in a compact window.
String freeGridWarningText(FreeGridNote note, WarpSessionState s) {
  final counts = s.gridCounts;
  return switch (note.kind) {
    FreeGridNoteKind.readOnlyFit =>
      'This memory cannot be shown as a grid. Reset it to neutral to edit it.',
    FreeGridNoteKind.readOnlyPlanes =>
      'This memory holds one table per color, the editor cannot change it.',
    FreeGridNoteKind.closestGrid =>
      'No grid size describes the shape stored in this memory, for example '
          'because it has curved edges. The canvas shows the stored shape. '
          'The closest grid, ${freeGridClosest(s).size} points, is up to '
          '${freeGridClosest(s).difference} off. Nothing changes until you '
          'choose to edit it.',
    FreeGridNoteKind.undescribed when !s.caps!.keepsStoredValues =>
      'This is the closest grid, it started up to '
          '${freeGridClosest(s).difference} off the shape stored in this '
          'memory. Store replaces that shape with the grid.',
    FreeGridNoteKind.undescribed =>
      'This table has detail a ${counts.columns} x ${counts.rows} grid '
          'cannot describe. Editing will replace it with the grid shape. '
          'Try a larger grid first.',
    FreeGridNoteKind.belowLegacyLimit =>
      'Some points are below ${warpLegacyReaderLimit(s.caps!.bits)} px. '
          'The projector shows them correctly, but other Panasonic tools '
          'may read this memory as broken.',
    FreeGridNoteKind.folded when _foldsAreLost(s) =>
      'The grid folds over itself, this model cannot show or store it.',
    FreeGridNoteKind.folded =>
      note.foldedCells == 1
          ? '1 cell is folded, the image shows it mirrored.'
          : '${note.foldedCells} cells are folded, the image shows them '
                'mirrored.',
    _ => '',
  };
}

/// What the running write is called on the button and in the canvas header:
/// the same word in both.
String freeGridWriteName(WarpWriteKind kind) => switch (kind) {
  WarpWriteKind.store => 'Storing',
  WarpWriteKind.restore => 'Restoring',
  WarpWriteKind.reset => 'Resetting',
};

/// Why a memory was written without the table the projector makes its picture
/// from, to follow "PC-1 stored, but ".
String freeGridGapReason(WarpWorkingTableGap gap) => switch (gap) {
  WarpWorkingTableGap.folded =>
    'this grid folds over itself, there is no table for the picture',
  WarpWorkingTableGap.noInverse => 'this grid has no table for the picture',
  WarpWorkingTableGap.refused =>
    'the projector did not take the table for its picture',
};

/// What the operator does about a [WarpWorkingTableGap].
const String freeGridGapAdvice =
    'The picture may not match, switch the mode off and on to check it';

/// The footer line of a memory that was written with a gap.
String freeGridGapLine(String label, WarpWriteKind kind) {
  final done = switch (kind) {
    WarpWriteKind.store => 'stored',
    WarpWriteKind.restore => 'restored',
    WarpWriteKind.reset => 'reset',
  };
  return '$label $done. $freeGridGapAdvice.';
}

/// [freeGridWarningText] cut down to fit one line of the canvas card's note
/// (about 60 characters, or 40 when it has a link after it). The note shows
/// the whole text as a tooltip. A warning that is short already is the same.
String freeGridWarningShortText(FreeGridNote note, WarpSessionState s) {
  final counts = s.gridCounts;
  return switch (note.kind) {
    FreeGridNoteKind.readOnlyFit =>
      'This memory is not a grid. Reset it to neutral to edit it.',
    FreeGridNoteKind.readOnlyPlanes =>
      'One table per color: the editor cannot change it.',
    FreeGridNoteKind.closestGrid => 'No grid size fits the stored shape.',
    FreeGridNoteKind.undescribed when !s.caps!.keepsStoredValues =>
      'Closest grid, up to ${freeGridClosest(s).difference} off. Store '
          'replaces the shape.',
    FreeGridNoteKind.undescribed =>
      'A ${counts.columns} x ${counts.rows} grid cannot hold this detail, '
          'editing replaces it.',
    FreeGridNoteKind.belowLegacyLimit =>
      'Points below ${warpLegacyReaderLimit(s.caps!.bits)} px: other '
          'Panasonic tools may misread the table.',
    FreeGridNoteKind.folded when _foldsAreLost(s) =>
      'The grid folds, not shown or stored.',
    FreeGridNoteKind.folded =>
      note.foldedCells == 1
          ? '1 cell is folded, shown mirrored.'
          : '${note.foldedCells} cells are folded, shown mirrored.',
    _ => '',
  };
}

/// [freeGridNote] for the grid on screen: while there are edits, the control
/// grid and the table they build take the place of the memory's, so a fold
/// or a point below the limit shows as it appears and goes when it is undone.
FreeGridNote freeGridNoteWithEdits(
  WarpSessionState s,
  WarpCurveGrid? current, {
  required bool unstored,
}) {
  final caps = s.caps;
  if (current == null || !unstored || caps == null) return freeGridNote(s);
  if (!identical(_editedTableFor, current)) {
    _editedTableFor = current;
    _editedTable = tableFromCurveGrid(current, caps.geometry);
  }
  return freeGridNote(s, grid: current.grid, table: _editedTable);
}

// The table of the grid [freeGridNoteWithEdits] saw last: a drag asks for
// the note on every move.
WarpCurveGrid? _editedTableFor;
WarpTable? _editedTable;

// Whether a table folds: the note is asked for on every build.
final Expando<bool> _tableFolds = Expando();

/// The note for the session as it is now, or for [grid] and [table] when
/// they are given (the edited ones).
FreeGridNote freeGridNote(
  WarpSessionState s, {
  WarpControlGrid? grid,
  WarpTable? table,
}) {
  switch (s.readOnlyReason) {
    case WarpReadOnlyReason.fit:
      return const FreeGridNote(FreeGridNoteKind.readOnlyFit);
    case WarpReadOnlyReason.colourPlanes:
      return const FreeGridNote(FreeGridNoteKind.readOnlyPlanes);
    case WarpReadOnlyReason.closestGrid:
      return const FreeGridNote(FreeGridNoteKind.closestGrid);
    case null:
      break;
  }
  if (s.undescribedDetail) {
    return const FreeGridNote(FreeGridNoteKind.undescribed);
  }
  grid ??= s.controlGrid;
  final caps = s.caps;
  table ??= s.table;
  if (table != null &&
      caps != null &&
      tableBreaksLegacyReader(table, caps.bits)) {
    return const FreeGridNote(FreeGridNoteKind.belowLegacyLimit);
  }
  if (grid != null) {
    final folded = foldedControlCells(grid).length;
    // Where a fold cannot be stored, the note goes by what Store looks at: the
    // table can fold with no folded cell (a curved edge), and the other way
    // round.
    final folds = _foldsAreLost(s) && table != null
        ? _tableFolds[table] ??= warpTableFolds(table, caps!.geometry)
        : folded > 0;
    if (folds) {
      return FreeGridNote(FreeGridNoteKind.folded, foldedCells: folded);
    }
  }
  if (s.phase == WarpSessionPhase.failed && table == null) {
    return const FreeGridNote(FreeGridNoteKind.notRead);
  }
  return switch (s.phase) {
    WarpSessionPhase.detecting || WarpSessionPhase.loading =>
      const FreeGridNote(FreeGridNoteKind.loadingBackup),
    WarpSessionPhase.storing => const FreeGridNote(
      FreeGridNoteKind.storingBackup,
    ),
    _ => const FreeGridNote(FreeGridNoteKind.hint),
  };
}

/// `2026-11-20 14:32`, local time, for a stored or backup time.
String freeGridTimeLabel(DateTime time) {
  final t = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}';
}
