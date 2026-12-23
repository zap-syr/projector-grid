import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import 'dashed_border.dart';
import 'focus_ring.dart';

/// One choice in a [ModeTileRow]: icon + label (+ an optional muted line).
class ModeTileData<T> {
  const ModeTileData({
    required this.value,
    required this.icon,
    required this.label,
    this.shortLabel,
    this.detail,
    this.gapBefore = false,
    this.enabled = true,
    this.tooltip,
    this.partialCount,
  });

  final T value;

  /// Shown on hover when the tile does not already carry a tooltip of its
  /// own (the full label of a shortened one).
  final String? tooltip;

  /// How many of several selected projectors are in this mode while they
  /// differ: a dashed outline and the count in the corner. Null for none.
  final int? partialCount;

  /// False dims this tile alone (the other modes while a write runs).
  final bool enabled;
  final IconData icon;
  final String label;

  /// Used when the row is too narrow for [label]; the full label then goes
  /// into a tooltip.
  final String? shortLabel;

  /// Muted line under the label (Edge Blending: "No blending").
  final String? detail;

  /// A small extra gap before this tile, to split the row into families
  /// (Brightness: Normal / Eco / Quiet, then User 1 to 3).
  final bool gapBefore;
}

/// A row of equal-width mode tiles. The icon sits over the label when there
/// is no [ModeTileData.detail], left of label and detail otherwise. Tile
/// heights are per dialog: Brightness 60, Color Temperature 44, Geometry 46,
/// Edge Blending and Import Panel 54.
class ModeTileRow<T> extends StatelessWidget {
  const ModeTileRow({
    super.key,
    required this.tiles,
    required this.selected,
    required this.onSelected,
    required this.height,
    this.iconAbove = true,
    this.shortLabelsBelow = 0,
    this.horizontalPadding = 10,
    this.autofocus = false,
  });

  /// The selected tile takes the focus when the dialog opens.
  final bool autofocus;

  /// Space between a tile's edge and its content; Geometry's five tiles take
  /// less, so `Corner Correction` fits a fifth of the row.
  final double horizontalPadding;

  final List<ModeTileData<T>> tiles;

  /// Null selects none (a pair with mixed modes, a mode fixed elsewhere).
  final T? selected;

  /// Null disables every tile.
  final ValueChanged<T>? onSelected;
  final double height;

  /// Icon over the label; false puts it on the left (single-line tiles).
  final bool iconAbove;

  /// Below this width each tile shows its short label.
  final double shortLabelsBelow;

  static const double _gap = 8;
  static const double _familyGap = 14;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final short = constraints.maxWidth < shortLabelsBelow;
        return SizedBox(
          height: height,
          // Stretch: a tile whose content is a Row (iconAbove false) would
          // otherwise shrink to the label's height instead of [height].
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in tiles.indexed) ...[
                if (i > 0) SizedBox(width: t.gapBefore ? _familyGap : _gap),
                Expanded(
                  child: ModeTile(
                    icon: t.icon,
                    label: short && t.shortLabel != null
                        ? t.shortLabel!
                        : t.label,
                    tooltip: short && t.shortLabel != null
                        ? t.label
                        : t.tooltip,
                    partialCount: t.partialCount,
                    detail: t.detail,
                    iconAbove: iconAbove,
                    horizontalPadding: horizontalPadding,
                    selected: t.value == selected,
                    autofocus: autofocus && t.value == selected,
                    onTap: onSelected == null || !t.enabled
                        ? null
                        : () => onSelected!(t.value),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class ModeTile extends StatefulWidget {
  const ModeTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail,
    this.tooltip,
    this.iconAbove = true,
    this.horizontalPadding = 10,
    this.partialCount,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final String? tooltip;
  final bool autofocus;

  /// Some of several projectors are in this mode: the border is a dashed
  /// outline drawn over the tile (no size change) and the count sits in the
  /// top right corner.
  final int? partialCount;
  final bool selected;
  final bool iconAbove;
  final double horizontalPadding;

  /// Null disables the tile (dimmed).
  final VoidCallback? onTap;

  @override
  State<ModeTile> createState() => _ModeTileState();
}

class _ModeTileState extends State<ModeTile> {
  static const double _radius = 10;

  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final icon = widget.icon;
    final label = widget.label;
    final detail = widget.detail;
    final tooltip = widget.tooltip;
    final iconAbove = widget.iconAbove;
    final selected = widget.selected;
    final onTap = widget.onTap;
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final enabled = onTap != null;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurface;
    final labelText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: iconAbove ? TextAlign.center : TextAlign.start,
      style: t.body.copyWith(
        color: fg,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );
    final iconWidget = Icon(
      icon,
      size: 20,
      color: selected ? cs.onPrimaryContainer : cs.onSurfaceVariant,
    );
    final detailText = detail == null
        ? null
        : Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.caption.copyWith(
              color: selected
                  ? cs.onPrimaryContainer.withValues(alpha: 0.8)
                  : cs.onSurfaceVariant,
            ),
          );

    final Widget content = iconAbove && detailText == null
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [iconWidget, const SizedBox(height: 4), labelText],
          )
        : Row(
            mainAxisAlignment: detailText == null
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              iconWidget,
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [labelText, ?detailText],
                ),
              ),
            ],
          );

    final count = selected ? null : widget.partialCount;
    final material = Material(
      color: selected ? cs.primaryContainer : cs.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_radius),
        // A partial tile's dashed outline is drawn over it, in place of
        // this border.
        side: count != null
            ? BorderSide.none
            : BorderSide(
                color: selected ? cs.primary : cs.outlineVariant,
                width: selected ? 2 : 1,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        autofocus: widget.autofocus,
        // The ring is the focus look; the InkWell's fill would compete.
        focusColor: Colors.transparent,
        onFocusChange: (f) => setState(() => _focused = f),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
          child: content,
        ),
      ),
    );
    final tile = Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        // Around the tile after a 2 px gap: a selected tile's own border is
        // primary too, and a ring on the tile would merge with it. Painted
        // outside the Material, so its clip does not cut it.
        child: FocusRing(
          focused: _focused,
          radius: _radius,
          outside: true,
          distance: 2,
          child: count == null
              ? material
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    DashedBorder(
                      color: cs.primary,
                      strokeWidth: 1.5,
                      child: material,
                    ),
                    Positioned(
                      top: 4,
                      // `99+` sits 2 px closer to the corner: room for it
                      // beside the icon.
                      right: _PartialCount.capped(count) ? 2 : 4,
                      child: IgnorePointer(child: _PartialCount(count)),
                    ),
                  ],
                ),
        ),
      ),
    );
    return tooltip == null
        ? tile
        : CustomTooltip(message: tooltip, child: tile);
  }
}

/// The count in a partial tile's corner: primary on a soft primary pill.
class _PartialCount extends StatelessWidget {
  const _PartialCount(this.count);

  final int count;

  static const _maxShown = 99;

  /// Above 99 the count reads `99+` (the tooltip and the list have the exact
  /// split) in a tighter pill, so it stays clear of the tile's icon.
  static bool capped(int count) => count > _maxShown;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final capped = _PartialCount.capped(count);
    return Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: EdgeInsets.symmetric(horizontal: capped ? 1 : 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        capped ? '$_maxShown+' : '$count',
        style: AppText.of(context).caption
            .copyWith(color: primary, fontWeight: FontWeight.w600, height: 1),
      ),
    );
  }
}
