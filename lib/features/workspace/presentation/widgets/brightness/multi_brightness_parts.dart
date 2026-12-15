import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/multi_brightness.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../common/skeleton.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';

/// The pieces only the dialog for several projectors has: the Projectors
/// card with its list, and the footer line.

/// The Projectors card: a summary line, and the list of every projector
/// under it once opened. The list is part of the dialog body's scroll.
class ProjectorsCard extends StatelessWidget {
  const ProjectorsCard({
    super.key,
    required this.units,
    required this.open,
    required this.onToggle,
    this.loading = false,
  });

  final List<BrightnessUnit> units;
  final bool open;
  final VoidCallback onToggle;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return DialogCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The whole header row toggles; the chevron is the keyboard and
          // screen reader stop.
          MouseRegion(
            cursor: loading ? MouseCursor.defer : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: loading ? null : onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 38),
                  child: Row(
                    spacing: 14,
                    children: [
                      const DialogIconTile(Icons.format_list_bulleted),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Projectors',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.cardTitle,
                            ),
                            if (loading)
                              TextLineSkeleton(style: t.description)
                            else
                              Text(
                                projectorsSubtitle(units),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.description,
                              ),
                          ],
                        ),
                      ),
                      _Chevron(open: open, onToggle: loading ? null : onToggle),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open && !loading) _ProjectorList(units: listOrder(units)),
        ],
      ),
    );
  }
}

/// The chevron that opens and closes the list. A held Space or Enter toggles
/// it once per press: the key repeats are dropped before they reach the
/// button.
class _Chevron extends StatefulWidget {
  const _Chevron({required this.open, required this.onToggle});

  final bool open;
  final VoidCallback? onToggle;

  @override
  State<_Chevron> createState() => _ChevronState();
}

class _ChevronState extends State<_Chevron> {
  final _focus = FocusNode(onKeyEvent: ActivationKeyGuard.dropRepeats);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 32,
    height: 32,
    // The 32 px face is a circle.
    child: RingFocus(
      radius: RingFocus.buttonRadius,
      child: IconButton(
        focusNode: _focus,
        padding: EdgeInsets.zero,
        iconSize: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        style: RingFocus.style(),
        tooltip: widget.open
            ? 'Hide the projector list'
            : 'Show the projector list',
        onPressed: widget.onToggle,
        icon: Icon(widget.open ? Icons.expand_less : Icons.expand_more),
      ),
    ),
  );
}

// 1fr, 50, 75, 126 and three gaps of 6 at 560 wide: the first column is 211
// px, which holds `PT-RQ25KE (192.168.100.200)` (about 207), the Result
// column `Skipped (in standby)` (about 125), the Mode column `Normal` (about
// 49) and the Light output column its header (about 75).
const double _modeColumn = 50;
const double _lightColumn = 75;
const double _resultColumn = 126;
const double _columnGap = 6;

/// The dialog's width, and the room between its edge and the list's rows
/// (the body padding of 24 and the row padding of 16).
const double multiBrightnessDialogWidth = 560;
const double _rowEdge = 24 + 16;
const double _firstColumn =
    multiBrightnessDialogWidth -
    2 * _rowEdge -
    _modeColumn -
    _lightColumn -
    _resultColumn -
    3 * _columnGap;

/// A tooltip is centred on its cell, so the widest one that stays inside the
/// dialog (with the tooltip's 8 px margin) is twice the room from the cell's
/// centre to the nearer edge; longer text wraps (QA-133).
double _bubbleWidthAt(double centreX) =>
    2 * math.min(centreX, multiBrightnessDialogWidth - centreX) - 16;

final double _projectorTooltipWidth = _bubbleWidthAt(
  _rowEdge + _firstColumn / 2,
);
final double _resultTooltipWidth = _bubbleWidthAt(
  multiBrightnessDialogWidth - _rowEdge - _resultColumn / 2,
);

class _ProjectorList extends StatelessWidget {
  const _ProjectorList({required this.units});

  final List<BrightnessUnit> units;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final line = cs.outlineVariant.withValues(alpha: 0.6);
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 32,
            color: DialogSurfaces.of(context).soft,
            child: _Columns(
              projector: Text('Projector', style: t.label),
              mode: Text('Mode', style: t.label),
              light: Text('Light output', style: t.label, maxLines: 1),
              result: Text('Result', style: t.label),
            ),
          ),
          for (final u in units) _ProjectorRow(unit: u, line: line),
        ],
      ),
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns({
    required this.projector,
    required this.mode,
    required this.light,
    required this.result,
  });

  final Widget projector;
  final Widget mode;
  final Widget light;
  final Widget result;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: _columnGap,
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: projector),
        ),
        SizedBox(
          width: _modeColumn,
          child: Align(alignment: Alignment.centerLeft, child: mode),
        ),
        SizedBox(
          width: _lightColumn,
          child: Align(alignment: Alignment.centerRight, child: light),
        ),
        SizedBox(
          width: _resultColumn,
          child: Align(alignment: Alignment.centerLeft, child: result),
        ),
      ],
    ),
  );
}

class _ProjectorRow extends StatelessWidget {
  const _ProjectorRow({required this.unit, required this.line});

  final BrightnessUnit unit;
  final Color line;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final colors = AppStatusColors.of(context);
    final result = rowResult(unit);
    final skipped = result.tone == RowTone.skipped;
    final failed = result.tone == RowTone.failed;
    final text = skipped
        ? t.body.copyWith(color: t.disabled)
        : t.body.copyWith(fontWeight: FontWeight.w500);
    final ipStyle = t.monoSmall.copyWith(
      color: skipped ? t.disabled : t.secondary,
    );
    final active = unit.active;
    // As the app's other lists: what only tells rows apart (Mode, as the
    // Network Setup table's model and serial columns) is secondary, the value
    // acted on (Light output, as the Monitoring table's values) is primary.
    // A failed row still holds its old value: secondary.
    final modeColor = skipped ? t.disabled : t.secondary;
    final lightColor = skipped
        ? t.disabled
        : failed
        ? t.secondary
        : t.primary;
    final model = unit.model.isEmpty || unit.model == unit.ip
        ? null
        : unit.model;

    final (IconData? icon, Color? iconColor) = switch (result.tone) {
      RowTone.failed => (Icons.error_outline, cs.error),
      RowTone.sent => (Icons.check_circle_outline, colors.success),
      RowTone.limited => (Icons.vertical_align_top, t.secondary),
      // No icon: the text is the longest cell of the list and the row is
      // dimmed and last already.
      RowTone.skipped => (null, null),
      RowTone.none => (null, null),
    };

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: failed ? cs.error.withValues(alpha: 0.06) : null,
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: _Columns(
        projector: _CutText(
          tooltipWidth: _projectorTooltipWidth,
          span: TextSpan(
            style: text,
            children: [
              if (model != null) TextSpan(text: '$model '),
              TextSpan(
                text: model == null ? unit.ip : '(${unit.ip})',
                style: ipStyle,
              ),
            ],
          ),
        ),
        mode: Text(
          active ? unit.mode!.label : '-',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.body.copyWith(color: modeColor),
        ),
        light: Text(
          active ? '${unit.light.toStringAsFixed(1)}%' : '-',
          maxLines: 1,
          style: t.body.copyWith(
            color: lightColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        result: _CutText(
          tooltipWidth: _resultTooltipWidth,
          tooltip: failed
              ? failureTooltip(unit.result, code: unit.failureCode)
              : null,
          icon: icon,
          iconColor: iconColor,
          span: TextSpan(
            text: result.text,
            style: t.description.copyWith(
              color: failed
                  ? cs.error
                  : skipped
                  ? t.disabled
                  : t.secondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of text that is cut with an ellipsis when the column is too
/// narrow, and then says the whole of it in a tooltip (the worst case,
/// `PT-RQ25KE (192.168.100.200)`, must stay readable).
class _CutText extends StatelessWidget {
  const _CutText({
    required this.span,
    required this.tooltipWidth,
    this.icon,
    this.iconColor,
    this.tooltip,
  });

  final TextSpan span;

  /// The widest tooltip that stays inside the dialog (see [_bubbleWidthAt]).
  final double tooltipWidth;
  final IconData? icon;
  final Color? iconColor;

  /// Said instead of the text itself when it is set.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, constraints) {
        final iconWidth = icon == null ? 0.0 : 22.0;
        final painter = TextPainter(
          // The ambient style first, as the Text below gets it.
          text: TextSpan(style: style, children: [span]),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final cut = painter.width > constraints.maxWidth - iconWidth;
        painter.dispose();
        final line = Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text.rich(
                span,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
        final message = tooltip ?? span.toPlainText();
        return CustomTooltip(
          message: message,
          maxWidth: tooltipWidth,
          enabled: tooltip != null || cut,
          child: line,
        );
      },
    );
  }
}
