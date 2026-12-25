import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../domain/free_grid_edit_state.dart';
import '../../../../domain/free_grid_editing.dart';
import '../../../../domain/free_grid_view.dart';
import '../../../../domain/geometry_modes.dart';
import '../../../../domain/warp_codec.dart';
import '../../../../domain/warp_curve_grid.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../common/canvas_card.dart';
import '../../common/controls_card.dart';
import '../../common/dashed_border.dart';
import '../../common/dialog_parts.dart';
import '../../common/key_caps.dart';
import '../../common/ring_focus.dart';
import '../geometry_loading.dart';
import 'free_grid_canvas.dart';
import 'free_grid_closest_grid.dart';
import 'free_grid_help.dart';
import '../../custom_tooltip.dart';
import 'free_grid_painter.dart';
import 'free_grid_parts.dart';

/// The key of the Free Grid's canvas card, for tests.
const freeGridCanvasCardKey = ValueKey('free-grid-canvas-card');

/// `PC-1`: the label of the memory a session shows.
String freeGridSlotLabel(WarpSlot slot) => GeometryMode.forWarpSlot(slot).label;

/// The Free Grid's left card: header with the count and the actions, the
/// canvas (or what stands in for it while a memory is read, fails to read or
/// is written), and a footer with the legend and one note line.
///
/// Undo, Redo and Reset positions work; Bezier and the two mirrors are placed
/// and disabled.
class FreeGridCanvasCard extends ConsumerStatefulWidget {
  const FreeGridCanvasCard({
    super.key,
    required this.nodeId,
    required this.session,
    required this.compact,
    required this.onRetry,
    this.locked = false,
  });

  /// The projector whose edit state ([freeGridEditProvider]) the card shows.
  final String nodeId;

  /// The dialog is leaving the mode: the card looks as it is and does
  /// nothing.
  final bool locked;

  final WarpSessionState session;

  /// The card is narrower than [FreeGridSplit.compactBelow].
  final bool compact;

  /// Reads the memory again: the button of a read that failed.
  final VoidCallback onRetry;

  @override
  ConsumerState<FreeGridCanvasCard> createState() => _FreeGridCanvasCardState();
}

class _FreeGridCanvasCardState extends ConsumerState<FreeGridCanvasCard> {
  final _focus = FocusNode(debugLabel: 'free grid canvas');

  /// Whether the movable range frame shows on the canvas, set by the canvas
  /// after it lays out, for the legend.
  final _rangeVisible = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _focus.dispose();
    _rangeVisible.dispose();
    super.dispose();
  }

  WarpSessionState get _s => widget.session;

  bool get _hasTable => _s.table != null && _s.caps != null;

  /// What the canvas shows: the drawing, or something in its place.
  bool get _showsDrawing => _hasTable && !_reading;

  bool get _reading =>
      _s.phase == WarpSessionPhase.detecting ||
      _s.phase == WarpSessionPhase.loading;

  /// Points can be selected and moved: a memory with a control grid is shown
  /// and nothing reads, writes or leaves.
  bool get _editable =>
      _showsDrawing &&
      !widget.locked &&
      !_s.busy &&
      !_s.readOnly &&
      ref.read(freeGridEditProvider(widget.nodeId)).hasGrid;

  /// "Show the point" of the folded-cells note.
  void _showFoldedPoint() {
    final grid = ref.read(freeGridEditProvider(widget.nodeId)).current;
    if (grid == null) return;
    final corner = freeGridFoldedCorner(grid);
    if (corner == null) return;
    ref.read(freeGridEditProvider(widget.nodeId).notifier).showPoint(corner);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final edit = ref.watch(freeGridEditProvider(widget.nodeId));
    final notifier = ref.read(freeGridEditProvider(widget.nodeId).notifier);
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: cs.outlineVariant.withValues(alpha: 0.6),
    );
    final editable = _editable;
    return DialogCard(
      key: freeGridCanvasCardKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            session: _s,
            compact: widget.compact,
            active: _showsDrawing && !widget.locked,
            edit: edit,
            editable: editable,
            notifier: notifier,
          ),
          divider,
          Expanded(child: _body(context, editable)),
          divider,
          _Footer(
            session: _s,
            compact: widget.compact,
            rangeVisible: _rangeVisible,
            edit: edit,
            onShowPoint: editable ? _showFoldedPoint : null,
            onEditClosest: _s.busy || widget.locked
                ? null
                : () => askToEditClosestGrid(context, ref, widget.nodeId),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, bool editable) {
    final label = freeGridSlotLabel(_s.slot);
    if (_reading) {
      return GeometryLoadingView(
        title: _s.phase == WarpSessionPhase.detecting
            ? 'Reading the memory from the projector'
            : 'Reading $label from the projector',
        detail:
            'Free Grid is already selected on the projector. The control '
            'points appear once the $label table is read, in about a second.',
      );
    }
    if (!_hasTable) {
      return _ReadFailed(
        title: 'Could not read $label',
        detail:
            _s.failureMessage ??
            'The projector did not answer the read. Try again, or check '
                'that it is not busy.',
        reason: _s.failureDetail,
        onRetry: widget.locked ? null : widget.onRetry,
      );
    }
    final storing = _s.phase == WarpSessionPhase.storing;
    return Stack(
      children: [
        Positioned.fill(
          child: FreeGridCanvas(
            nodeId: widget.nodeId,
            session: _s,
            compact: widget.compact,
            enabled: !storing && !widget.locked,
            editable: editable,
            focusNode: _focus,
            onRangeFrameVisible: (visible) => _rangeVisible.value = visible,
            clusterTrailing: widget.compact
                ? FreeGridHelpButton(
                    enabled: !storing && !widget.locked,
                    size: 26,
                    iconSize: 16,
                  )
                : null,
          ),
        ),
        if (storing) const Positioned.fill(child: _StoringOverlay()),
      ],
    );
  }
}

// ------------------------------------------------------------------ header

class _Header extends StatelessWidget {
  const _Header({
    required this.session,
    required this.compact,
    required this.active,
    required this.edit,
    required this.editable,
    required this.notifier,
  });

  final WarpSessionState session;
  final bool compact;

  /// A memory is shown and no transfer runs.
  final bool active;
  final FreeGridEditState edit;

  /// Points can be selected and edited.
  final bool editable;
  final FreeGridEdit notifier;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    // What the grid on screen has, which a resize changes before a Store.
    final counts = (
      columns: edit.current?.columns ?? session.gridCounts.columns,
      rows: edit.current?.rows ?? session.gridCounts.rows,
    );
    final selected = edit.selection.length;
    final rubber = edit.rubberCount;
    // The count of the selection, or of the rubber band that runs, takes the
    // pill's place with the primary colour.
    final String? stateful = !editable || compact
        ? null
        : rubber != null
        ? '$rubber in the area'
        : selected > 0
        ? '$selected selected'
        : null;
    final String? pill = switch (session.phase) {
      _ when compact => null,
      _ when stateful != null => stateful,
      WarpSessionPhase.storing => freeGridWriteName(session.writeKind),
      // A read-only memory has no control grid to count.
      _ when session.table != null && !session.busy && !session.readOnly =>
        '${counts.columns} x ${counts.rows} points',
      _ => null,
    };
    final separator = Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: cs.outlineVariant,
    );
    // The four selection actions need a selection, a grid that can be
    // edited and nothing running. A drag does not dim them (it would flash on
    // every drag): the notifier ignores a click while it goes on.
    final actions = editable && edit.selection.isNotEmpty;
    final curveGrid = edit.curveCurrent;
    final bezier = curveGrid == null
        ? (total: 0, curved: 0)
        : bezierSelectionCounts(curveGrid, edit.selection.points);
    final bezierState = curveGrid == null
        ? WarpBezierState.off
        : bezierSelectionState(curveGrid, edit.selection.points);
    return SizedBox(
      height: compact ? 40 : CanvasCard.headerHeight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(compact ? 14 : 16, 0, compact ? 4 : 6, 0),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'Control points',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.cardTitle,
                    ),
                  ),
                  if (pill != null) ...[
                    const SizedBox(width: 10),
                    Flexible(child: CardPill(pill, selected: stateful != null)),
                  ],
                ],
              ),
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-undo'),
              icon: FreeGridIcons.undo,
              tooltip: 'Undo',
              // The history, not `edit.canUndo`: a drag must not flash the
              // buttons. `undo` and `redo` ignore a click while it goes on.
              onPressed: editable && edit.history.canUndo
                  ? notifier.undo
                  : null,
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-redo'),
              icon: FreeGridIcons.redo,
              tooltip: 'Redo',
              onPressed: editable && edit.history.canRedo
                  ? notifier.redo
                  : null,
            ),
            separator,
            FreeGridIconButton(
              key: const ValueKey('free-grid-bezier'),
              icon: FreeGridIcons.bezier,
              tooltip: freeGridBezierTooltip(bezier.total, bezier.curved),
              toggle: switch (bezierState) {
                WarpBezierState.off => FreeGridToggle.off,
                WarpBezierState.on => FreeGridToggle.on,
                WarpBezierState.mixed => FreeGridToggle.mixed,
              },
              onPressed: actions ? notifier.toggleBezier : null,
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-reset-positions'),
              icon: FreeGridIcons.resetPositions,
              tooltip: 'Reset positions (R)',
              onPressed: actions ? notifier.resetSelected : null,
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-mirror-horizontally'),
              icon: FreeGridIcons.mirrorHorizontally,
              tooltip: 'Mirror horizontally (H)',
              onPressed: actions
                  ? () => notifier.mirror(horizontal: true)
                  : null,
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-mirror-vertically'),
              icon: FreeGridIcons.mirrorVertically,
              quarterTurns: 1,
              tooltip: 'Mirror vertically (V)',
              onPressed: actions
                  ? () => notifier.mirror(horizontal: false)
                  : null,
            ),
            if (!compact) ...[separator, FreeGridHelpButton(enabled: active)],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ states

/// The canvas' place while a memory could not be read.
class _ReadFailed extends StatelessWidget {
  const _ReadFailed({
    required this.title,
    required this.detail,
    required this.reason,
    required this.onRetry,
  });

  final String title;

  /// What to do, in words.
  final String detail;

  /// The reason as the projector gave it: a tooltip on the detail.
  final String? reason;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final text = Text(
      detail,
      textAlign: TextAlign.center,
      style: t.description,
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(FreeGridIcons.error, size: 28, color: cs.error),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: t.body.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: reason == null
                  ? text
                  : CustomTooltip(
                      message: reason!,
                      placement: TooltipPlacement.top,
                      maxWidth: 340,
                      child: text,
                    ),
            ),
            const SizedBox(height: 14),
            // The in-place secondary action, as Scan again in Discover.
            RingFocus(
              radius: RingFocus.buttonRadius,
              child: FilledButton.tonal(
                key: const ValueKey('free-grid-try-again'),
                style: RingFocus.style(),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dims the canvas while a write runs. How far it is has its say in the
/// footer, not here.
class _StoringOverlay extends StatelessWidget {
  const _StoringOverlay();

  @override
  Widget build(BuildContext context) {
    // Takes the pointer too: nothing under it may be used meanwhile.
    return AbsorbPointer(
      child: ColoredBox(
        color: DialogSurfaces.of(context).card.withValues(alpha: 0.55),
        child: const SizedBox.expand(),
      ),
    );
  }
}

// ------------------------------------------------------------------ footer

class _Footer extends StatelessWidget {
  const _Footer({
    required this.session,
    required this.compact,
    required this.rangeVisible,
    required this.edit,
    required this.onShowPoint,
    required this.onEditClosest,
  });

  final WarpSessionState session;
  final bool compact;
  final ValueNotifier<bool> rangeVisible;
  final FreeGridEditState edit;

  /// The folded-cells note's link; null while nothing can be selected.
  final VoidCallback? onShowPoint;

  /// The link of a memory that no grid describes; null while a read or a write
  /// runs.
  final VoidCallback? onEditClosest;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          ValueListenableBuilder<bool>(
            valueListenable: rangeVisible,
            builder: (context, visible, _) => _Legend(
              compact: compact,
              showRange: visible && !compact,
              // A read-only memory has no control grid to explain.
              showGrid: !session.readOnly,
              showBezier: (edit.curves?.curvedCount ?? 0) > 0,
            ),
          ),
          if (!compact)
            _NoteLine(
              session: session,
              edit: edit,
              onShowPoint: onShowPoint,
              onEditClosest: onEditClosest,
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.compact,
    required this.showRange,
    required this.showGrid,
    required this.showBezier,
  });

  final bool compact;
  final bool showRange;
  final bool showGrid;

  /// Some edge is curved: the legend names them.
  final bool showBezier;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final warning = AppStatusColors.of(context).warning;
    return CanvasLegend(
      items: [
        (
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: t.tertiary),
            ),
          ),
          'Panel',
        ),
        if (showGrid)
          (
            Center(child: Container(height: 2, color: cs.primary)),
            compact ? 'Grid' : 'Control grid',
          ),
        if (showBezier && showGrid)
          (
            Center(child: Container(height: 2, color: t.primary)),
            compact ? 'Bezier' : 'Bezier edge',
          ),
        if (showRange)
          (
            DashedBorder(
              color: t.tertiary,
              radius: 2,
              dash: 3,
              gap: 2,
              child: const SizedBox.expand(),
            ),
            'Movable range',
          ),
        (
          CustomPaint(painter: FreeGridFoldedSwatch(warning)),
          compact ? 'Folded' : 'Folded cell',
        ),
      ],
    );
  }
}

enum _Gesture { moving, bending, rubber }

/// The one note line under the legend: one line in every state, so a warning
/// never moves the drawing above it. A warning or a note that a narrow card
/// could cut has its whole text as a tooltip.
class _NoteLine extends StatelessWidget {
  const _NoteLine({
    required this.session,
    required this.edit,
    required this.onShowPoint,
    required this.onEditClosest,
  });

  final WarpSessionState session;
  final FreeGridEditState edit;
  final VoidCallback? onShowPoint;
  final VoidCallback? onEditClosest;

  /// How many Bezier edges the selection has: the hint then says how to bend
  /// one.
  int get bezierEdges {
    final grid = edit.curveCurrent;
    if (grid == null || edit.selection.isEmpty) return 0;
    return bezierSelectionCounts(grid, edit.selection.points).curved;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    // What the pointer is doing speaks first, even over a warning: the line
    // keeps its place and its two-line height.
    final gesture = edit.dragging
        ? (edit.drag!.handle != null ? _Gesture.bending : _Gesture.moving)
        : edit.rubberCount != null
        ? _Gesture.rubber
        : null;
    final note = gesture != null
        ? const FreeGridNote(FreeGridNoteKind.hint)
        : freeGridNoteWithEdits(
            session,
            edit.curveCurrent,
            unstored: edit.unstored,
          );
    final warning = AppStatusColors.of(context).warning;
    final style = t.description.copyWith(
      color: note.isWarning ? t.primary : t.secondary,
    );
    final icon = switch (note.kind) {
      _ when note.isWarning => FreeGridIcons.warning,
      FreeGridNoteKind.hint => FreeGridIcons.help,
      _ => FreeGridIcons.info,
    };
    return Stack(
      children: [
        // One line of the note's own text style, never shown.
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text('A', style: style),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                icon,
                size: 16,
                color: note.isWarning ? warning : t.secondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _withFullText(
                _fullText(note),
                Text.rich(
                  gesture == null
                      ? _span(context, note, style)
                      : _gestureSpan(gesture),
                  key: const ValueKey('free-grid-note'),
                  // One line for everything, the ellipsis only a safety net:
                  // the texts are written to fit the narrowest card, and what
                  // could still be cut has its whole text as a tooltip.
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The whole text of a warning or a note, for its tooltip; null for a hint,
  /// which is one line in every state.
  String? _fullText(FreeGridNote note) {
    final label = freeGridSlotLabel(session.slot);
    return switch (note.kind) {
      FreeGridNoteKind.hint => null,
      FreeGridNoteKind.notRead =>
        'There is nothing to edit until $label has been read.',
      FreeGridNoteKind.loadingBackup =>
        'Before the first Store, the table is saved as a backup on this '
            'computer.',
      FreeGridNoteKind.storingBackup =>
        'The previous $label table is saved as a backup on this computer. '
            'Polling is paused.',
      _ => freeGridWarningText(note, session),
    };
  }

  Widget _withFullText(String? text, Widget child) => text == null
      ? child
      : CustomTooltip(
          message: text,
          placement: TooltipPlacement.top,
          maxWidth: 380,
          child: child,
        );

  static InlineSpan _cap(String key) => WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: KeyCap(key, small: true),
    ),
  );

  /// The line while the pointer drags points or draws a rubber band.
  InlineSpan _gestureSpan(_Gesture gesture) {
    switch (gesture) {
      case _Gesture.moving:
        return TextSpan(
          children: [
            TextSpan(text: '${freeGridMovingNote(edit.selection.length)} '),
            _cap('Esc'),
            const TextSpan(text: ' cancels.'),
          ],
        );
      case _Gesture.bending:
        return TextSpan(
          children: [
            const TextSpan(text: 'Bending the edge. '),
            _cap('Esc'),
            const TextSpan(text: ' cancels.'),
          ],
        );
      case _Gesture.rubber:
        final count = edit.rubberCount ?? 0;
        return TextSpan(
          children: [
            TextSpan(text: '${freeGridRubberNote(count)} '),
            _cap('Shift'),
            const TextSpan(text: ' or '),
            _cap(freeGridModifierName),
            TextSpan(text: freeGridRubberNoteTail(count)),
          ],
        );
    }
  }

  InlineSpan _span(BuildContext context, FreeGridNote note, TextStyle style) {
    final s = session;
    final label = freeGridSlotLabel(s.slot);
    final cap = _cap;
    InlineSpan withLink(String key, String label, VoidCallback? onTap) =>
        TextSpan(
          children: [
            TextSpan(text: '${freeGridWarningShortText(note, s)} '),
            if (onTap != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: FreeGridLink(
                  key: ValueKey(key),
                  label: label,
                  style: style,
                  onTap: onTap,
                ),
              ),
          ],
        );
    return switch (note.kind) {
      FreeGridNoteKind.folded => withLink(
        'free-grid-show-point',
        'Show the point',
        onShowPoint,
      ),
      FreeGridNoteKind.closestGrid => withLink(
        'free-grid-edit-closest',
        freeGridEditClosestLabel,
        onEditClosest,
      ),
      FreeGridNoteKind.readOnlyFit ||
      FreeGridNoteKind.readOnlyPlanes ||
      FreeGridNoteKind.undescribed ||
      FreeGridNoteKind.belowLegacyLimit => TextSpan(
        text: freeGridWarningShortText(note, s),
      ),
      FreeGridNoteKind.notRead => TextSpan(
        text: 'There is nothing to edit until $label has been read.',
      ),
      FreeGridNoteKind.loadingBackup => TextSpan(
        text: '$label is backed up on this computer before the first Store.',
      ),
      FreeGridNoteKind.storingBackup => TextSpan(
        text: '$label has a backup on this computer. Polling is paused.',
      ),
      FreeGridNoteKind.hint when bezierEdges > 0 => TextSpan(
        text: freeGridBezierNote(bezierEdges),
      ),
      FreeGridNoteKind.hint => TextSpan(
        children: [
          const TextSpan(text: 'Drag a point or an area. '),
          cap('Shift'),
          const TextSpan(text: ' or '),
          cap(freeGridModifierName),
          const TextSpan(text: ' click adds to the selection.'),
        ],
      ),
    };
  }
}
