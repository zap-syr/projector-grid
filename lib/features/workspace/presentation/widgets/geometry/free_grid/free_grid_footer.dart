import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../domain/free_grid_edit_state.dart';
import '../../../../domain/free_grid_editing.dart';
import '../../../../domain/free_grid_view.dart';
import '../../../../domain/warp_codec.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../common/dialog_parts.dart';
import '../../common/ring_focus.dart';
import '../../custom_tooltip.dart';
import 'free_grid_canvas_card.dart';
import 'free_grid_closest_grid.dart';
import 'free_grid_parts.dart';

/// The footer of the dialog in the Free grid: what is going on, and the one
/// filled button, `Store to PC-n`. The footer keeps the height every mode
/// has.
class FreeGridFooter extends ConsumerWidget {
  const FreeGridFooter({
    super.key,
    required this.nodeId,
    required this.session,
    required this.compact,
    required this.onStore,
    this.locked = false,
  });

  final String nodeId;
  final WarpSessionState session;

  /// The canvas card is compact: it has no note line, so a warning that
  /// applies is the footer's message.
  final bool compact;

  /// Stores the edited grid into the memory.
  final VoidCallback onStore;

  /// The dialog is leaving the mode: nothing can be stored.
  final bool locked;

  bool get _storing => session.phase == WarpSessionPhase.storing;

  bool get _reading =>
      session.phase == WarpSessionPhase.detecting ||
      session.phase == WarpSessionPhase.loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = freeGridSlotLabel(session.slot);
    final edit = ref.watch(freeGridEditProvider(nodeId));
    // A drag does not disable the button (it would flash on every drag):
    // `FreeGridEdit.store` ignores the click while a drag goes on.
    final canStore =
        edit.unstored &&
        !edit.puttingBack &&
        !session.busy &&
        !session.readOnly &&
        session.table != null &&
        !locked;
    final cs = Theme.of(context).colorScheme;
    final total = session.progressTotal;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        DialogFooter(
          // The height the footer has with its standard button, in every mode.
          minHeight: DialogFooter.heightWithButton,
          message: _message(context, ref, label, edit),
          actions: [
            _StoreButton(
              label: label,
              storing: _storing,
              writeKind: session.writeKind,
              onPressed: canStore ? onStore : null,
            ),
          ],
        ),
        // Along the footer's top border, over it: it takes no room, so the
        // footer never changes height when a write starts.
        if (_storing)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _progressHeight,
            child: LinearProgressIndicator(
              key: const ValueKey('free-grid-footer-progress'),
              value: total > 0
                  ? (session.progressDone / total).clamp(0.0, 1.0)
                  : 0.0,
              minHeight: _progressHeight,
              color: cs.primary,
              backgroundColor: cs.outlineVariant,
            ),
          ),
      ],
    );
  }

  static const double _progressHeight = 2;

  /// What the footer says while a write runs: "Storing to PC-1, step 20 of
  /// 23". The step is left out until the first one is done.
  @visibleForTesting
  static String writeLine(
    WarpWriteKind kind,
    String label,
    int done,
    int total,
  ) {
    final what = switch (kind) {
      WarpWriteKind.store => 'Storing to $label',
      WarpWriteKind.restore => 'Restoring $label from the backup',
      WarpWriteKind.reset => 'Resetting $label',
    };
    return total > 0 ? '$what, step $done of $total' : what;
  }

  Widget _message(
    BuildContext context,
    WidgetRef ref,
    String label,
    FreeGridEditState edit,
  ) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    // The projector is waited for, up to many seconds: the dialog says what
    // it is doing, and an old error line has no place beside it.
    if (edit.puttingBack) {
      return _Line(
        key: const ValueKey('free-grid-footer-putting-back'),
        leading: const _Spinner(14),
        text: 'Putting $label back on the projector',
      );
    }
    final failure = session.failureMessage;
    // The newest problem first. What a preview, an overlay or a put-back said
    // is newer than a failed Store still on the screen (the session clears it
    // when the next write starts, and a write that fails after it has the
    // line itself).
    final overlayError = session.previewError;
    final overlayLine =
        overlayError != null && !_reading && !_storing && !edit.puttingBack
        ? _Line(
            leading: Icon(FreeGridIcons.error, size: 16, color: cs.error),
            text: overlayError,
            tooltip: session.previewErrorDetail,
            style: t.description.copyWith(color: cs.error),
          )
        : null;
    if (overlayLine != null && session.table != null) return overlayLine;
    // A write that failed leaves the memory on screen: say what happened, in
    // the error colour, where the operator is looking. One line that ends
    // with what to do; the reason is the tooltip's.
    if (session.phase == WarpSessionPhase.failed &&
        session.table != null &&
        failure != null) {
      return _Line(
        leading: Icon(FreeGridIcons.error, size: 16, color: cs.error),
        text: failure,
        tooltip: session.failureDetail,
        style: t.description.copyWith(color: cs.error),
      );
    }
    // A read that failed has its say on the canvas; nothing can be edited.
    if (session.phase == WarpSessionPhase.failed) {
      return _Line(
        leading: Icon(FreeGridIcons.info, size: 16, color: t.secondary),
        text: '$label was not read',
      );
    }
    // A grid overlay or a cursor the projector did not take: the switch says
    // on, so the operator has to be told it is not.
    if (overlayLine != null) return overlayLine;
    if (_reading) {
      return _Line(
        leading: const _Spinner(14),
        text: session.phase == WarpSessionPhase.detecting
            ? 'Reading the memory from the projector'
            : 'Reading $label from the projector',
      );
    }
    if (_storing) {
      return _Line(
        // The bar on the footer's edge and the button's spinner show that it
        // runs; the line keeps its 16 px slot, empty, so the text stays put.
        leading: const SizedBox.shrink(),
        text: writeLine(
          session.writeKind,
          label,
          session.progressDone,
          session.progressTotal,
        ),
      );
    }
    final warning = AppStatusColors.of(context).warning;
    // The memory is written, but the picture is made from another table.
    if (session.workingTableGap case final gap?) {
      final text = freeGridGapLine(label, session.writeKind);
      final reason = freeGridGapReason(gap);
      return _Line(
        key: const ValueKey('free-grid-footer-gap'),
        leading: Icon(FreeGridIcons.warning, size: 16, color: warning),
        text: text,
        tooltip: '$text ${reason[0].toUpperCase()}${reason.substring(1)}.',
        style: t.description.copyWith(color: t.primary),
      );
    }
    // The table is in the projector, but its stored time or grid size is
    // not: until the next read or write the operator is told.
    if (session.lastStoreIncomplete) {
      return _Line(
        leading: Icon(FreeGridIcons.warning, size: 16, color: warning),
        text:
            '$label is stored, but the projector did not keep its stored '
            'time or grid size. Reload to check.',
        tooltip:
            '$label is stored, but the projector did not keep its stored '
            'time or grid size. Reload to check.',
        style: t.description.copyWith(color: t.primary),
      );
    }
    // A compact canvas has no note line: what it would warn about goes here,
    // in the note line's own short wording, with the whole text in a tooltip.
    final note = freeGridNoteWithEdits(
      session,
      edit.curveCurrent,
      unstored: edit.unstored,
    );
    if (compact && note.isWarning) {
      final text = freeGridWarningShortText(note, session);
      final grid = edit.current;
      final corner = note.kind == FreeGridNoteKind.folded && grid != null
          ? freeGridFoldedCorner(grid)
          : null;
      final style = t.description.copyWith(color: t.primary);
      return _Line(
        key: const ValueKey('free-grid-footer-warning'),
        leading: Icon(FreeGridIcons.warning, size: 16, color: warning),
        text: text,
        tooltip: freeGridWarningText(note, session),
        style: style,
        // The text gives way to the link: it is always whole.
        trailing: corner != null && !session.busy
            ? FreeGridLink(
                key: const ValueKey('free-grid-show-point'),
                label: 'Show the point',
                style: style,
                onTap: () => ref
                    .read(freeGridEditProvider(nodeId).notifier)
                    .showPoint(corner),
              )
            : note.kind == FreeGridNoteKind.closestGrid &&
                  !session.busy &&
                  !locked
            ? FreeGridLink(
                key: const ValueKey('free-grid-edit-closest'),
                label: freeGridEditClosestLabel,
                style: style,
                onTap: () => askToEditClosestGrid(context, ref, nodeId),
              )
            : null,
      );
    }
    if (note.kind == FreeGridNoteKind.closestGrid) {
      return _Line(
        leading: Icon(FreeGridIcons.info, size: 16, color: t.secondary),
        text: '$label is shown as it is stored',
      );
    }
    // Edits that exist only on the projector's live picture: said where the
    // operator looks, after anything that needs attention more.
    if (edit.unstored) {
      return _Line(
        key: const ValueKey('free-grid-footer-unstored'),
        leading: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: warning, shape: BoxShape.circle),
        ),
        text: !session.livePreviewAvailable
            ? '$label has changes that are not stored. No live preview on this '
                  'model.'
            : edit.livePreview
            ? '$label has changes that are not stored. The projector shows '
                  'them live.'
            : '$label has changes that are not stored. Live preview is off.',
        style: t.description,
      );
    }
    return _Line(
      leading: Icon(FreeGridIcons.info, size: 16, color: t.secondary),
      text: session.livePreviewAvailable
          ? 'Edits show on the projector live, Store keeps them in $label'
          : 'Edits go to the projector with Store to $label',
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.leading,
    required this.text,
    this.style,
    this.tooltip,
    this.trailing,
  });

  final Widget leading;
  final String text;
  final TextStyle? style;

  /// After the text, which gives way to it (a link).
  final Widget? trailing;

  /// The whole text or the reason behind it, for a line that is cut short.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final line = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return Row(
      children: [
        // The spinner sits in the icon's 16 px box, so the text keeps its
        // place when one gives way to the other.
        SizedBox.square(dimension: 16, child: Center(child: leading)),
        const SizedBox(width: 8),
        Flexible(
          child: tooltip == null
              ? line
              : CustomTooltip(
                  message: tooltip!,
                  placement: TooltipPlacement.top,
                  maxWidth: 380,
                  child: line,
                ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner(this.size, {this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(strokeWidth: 2, color: color),
  );
}

class _StoreButton extends StatelessWidget {
  const _StoreButton({
    required this.label,
    required this.storing,
    required this.writeKind,
    required this.onPressed,
  });

  final String label;
  final bool storing;

  /// The write that runs, named on the button while it does.
  final WarpWriteKind writeKind;

  /// Null while there is nothing to store or it cannot be stored now.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = storing ? freeGridWriteName(writeKind) : 'Store to $label';
    return RingFocus(
      radius: RingFocus.buttonRadius,
      child: FilledButton(
        key: const ValueKey('free-grid-store'),
        style: RingFocus.style(),
        // Nothing can be stored until something is edited. While a write runs
        // the button stays filled, and a click on it does nothing.
        onPressed: storing ? () {} : onPressed,
        // The theme's size, as every dialog's filled button: a height of its
        // own made this one lower than the rest (the theme's compact density
        // takes 8 px off a minimum height).
        // The widest of all the states (the icon or spinner box, the gap and
        // the longest label of every memory and write) sets the width, so the
        // button keeps one rect whichever memory is shown or write runs (the
        // figures of the font are not all as wide). The real group, the icon
        // or spinner and the label of the moment, is centred in that width. The
        // widest is measured, not laid out as hidden texts, so a hidden label
        // is never found as the button's own text.
        child: Builder(
          builder: (context) {
            final style = DefaultTextStyle.of(context).style;
            final scaler = MediaQuery.textScalerOf(context);
            final direction = Directionality.of(context);
            var widest = 0.0;
            for (final label in _labels) {
              final painter = TextPainter(
                text: TextSpan(text: label, style: style),
                textDirection: direction,
                textScaler: scaler,
              )..layout();
              widest = widest > painter.width ? widest : painter.width;
              painter.dispose();
            }
            return Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(width: _iconBox + _gap + widest),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (storing)
                      // In the icon's box, so the label keeps its place.
                      SizedBox.square(
                        dimension: _iconBox,
                        child: Center(child: _Spinner(16, color: cs.onPrimary)),
                      )
                    else
                      const Icon(FreeGridIcons.store, size: _iconBox),
                    const SizedBox(width: _gap),
                    Text(text),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static const double _iconBox = 18;
  static const double _gap = 8;

  /// Every label the button can read.
  static final List<String> _labels = [
    for (final slot in const [WarpSlot.pc1, WarpSlot.pc2, WarpSlot.pc3])
      'Store to ${freeGridSlotLabel(slot)}',
    for (final kind in WarpWriteKind.values) freeGridWriteName(kind),
  ];
}
