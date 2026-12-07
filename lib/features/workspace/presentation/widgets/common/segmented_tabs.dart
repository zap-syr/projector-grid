import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import 'focus_ring.dart';

class SegmentedTab<T> {
  const SegmentedTab({
    required this.value,
    required this.label,
    this.icon,
    this.pill,
    this.content,
    this.marker,
  });

  final T value;

  /// A small amber dot after the label for state the tab carries (unstored
  /// edits). Null has no dot and no room for one; false keeps the room, so
  /// the label does not move when the dot comes.
  final bool? marker;

  /// Shown, or with [content] read out by a screen reader.
  final String label;
  final IconData? icon;

  /// A short state shown in a pill after the label (`3 colors`, `Off`), so
  /// each tab's state is visible without switching to it.
  final String? pill;

  /// What the tab shows in place of icon, label and pill, given whether it
  /// is the selected one (Edge Blending's A / B tabs: letter, IP in mono,
  /// status dot). The track, raised tab and its animation stay the strip's.
  final Widget Function(BuildContext context, bool selected)? content;
}

/// The pill tab strip shared by the dialogs and the control bar: a rounded
/// track with the selected tab raised on it.
class SegmentedTabs<T> extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    this.expand = true,
    this.iconOnly = false,
    this.dense = false,
    this.short,
    this.enabled = true,
  });

  final List<SegmentedTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Tabs share the full width; otherwise each takes its own width.
  final bool expand;

  /// Icons only, each label in a tooltip and as the semantics label. Also a
  /// 32 px strip unless [short] says otherwise (the alerts panel's grouping
  /// switch, in a 52 px header).
  final bool iconOnly;

  /// Overrides whether the strip is the 32 px one; null follows [iconOnly]
  /// and [dense]. False keeps the 40 px strip with icon-only tabs (the
  /// Monitoring bar's compact step).
  final bool? short;

  /// A 32 px strip of text tabs, 24 px each, for a row of a controls card
  /// (the Free grid's PC-1 / PC-2 / PC-3).
  final bool dense;

  /// False dims the strip and takes its clicks away.
  final bool enabled;

  /// Space between neighbouring tabs: their edges (the raised border, the
  /// hover and press fill) never touch, in any state.
  static const double gap = 3;

  /// Space between the tabs and the track's inner edge, on all four sides
  /// and in every size of strip. Equal to [gap].
  static const double inset = 3;

  /// Horizontal padding of an icon-only tab in the 40 px strip: the same as
  /// a text tab's, so the tab is 16 + 2 x 12 wide plus its 1 px borders.
  static const double tallIconPadding = 12;

  /// The padding of a tab's content on each side, by strip kind.
  double get _tabPadding => iconOnly
      ? (_short ? 8 : tallIconPadding)
      : dense
      ? 10
      : 12;

  bool get _short => short ?? (iconOnly || dense);
  double get _height => _short ? 32 : 40;
  double get _tabRadius => _short ? 8 : 9;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strip = Container(
      height: _height,
      padding: const EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(_short ? 10 : 12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        spacing: gap,
        children: [
          for (final t in tabs)
            if (expand) Expanded(child: _tab(context, t)) else _tab(context, t),
        ],
      ),
    );
    // Always the same wrapper, so the tabs' elements survive a switch
    // between enabled and disabled.
    return Opacity(opacity: enabled ? 1 : 0.38, child: strip);
  }

  Widget _tab(BuildContext context, SegmentedTab<T> t) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = AppText.of(context);
    final isSelected = t.value == selected;
    final fg = isSelected ? cs.onSurface : cs.onSurfaceVariant;
    // Raised above the track: white in light, a lighter step in dark (the
    // lowest container is the darkest there).
    final raised = theme.brightness == Brightness.light
        ? cs.surfaceContainerLowest
        : Color.alphaBlend(
            cs.onSurface.withValues(alpha: 0.10),
            cs.surfaceContainerHighest,
          );
    final content = t.content;
    final tab = Semantics(
      selected: isSelected,
      button: true,
      label: content == null && !iconOnly ? null : t.label,
      child: _RingedTab(
        radius: _tabRadius,
        builder: (onFocusChange) => Material(
          color: Colors.transparent,
          child: InkWell(
            // The ring is the focus look; a focus fill would only add a
            // second shape (in dark it read brighter than the selected tab).
            focusColor: Colors.transparent,
            onFocusChange: onFocusChange,
            // In dark the theme's hover fill is almost the selected tab's
            // raised step; half its alpha keeps the selected tab the
            // brightest shape. Light keeps the theme's own hover.
            hoverColor: theme.brightness == Brightness.dark
                ? theme.hoverColor.withValues(alpha: theme.hoverColor.a / 2)
                : null,
            borderRadius: BorderRadius.circular(_tabRadius),
            onTap: isSelected || !enabled ? null : () => onChanged(t.value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(horizontal: _tabPadding),
              alignment: Alignment.center,
              // No shadow: a BoxShadow paints a blurred filled box under the
              // whole tab, which showed through as a dark flash while the fill
              // of the tab being left faded out. A border lifts the selected
              // tab instead; every tab has one (transparent when not selected)
              // so the width never changes, and both fade to the same colour at
              // zero alpha rather than to null.
              decoration: BoxDecoration(
                color: isSelected ? raised : raised.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(_tabRadius),
                border: Border.all(
                  color: isSelected
                      ? cs.outlineVariant
                      : cs.outlineVariant.withValues(alpha: 0),
                ),
              ),
              child: content != null
                  ? ExcludeSemantics(child: content(context, isSelected))
                  : iconOnly
                  ? Icon(t.icon, size: 16, color: fg)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (t.icon != null) ...[
                          Icon(t.icon, size: 16, color: fg),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            t.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.body.copyWith(
                              color: fg,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (t.marker != null) ...[
                          const SizedBox(width: 6),
                          // Same size shown or not, so the label stays put.
                          SizedBox.square(
                            dimension: 6,
                            child: t.marker!
                                ? DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppStatusColors.of(context)
                                          .warning,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                          ),
                        ],
                        if (t.pill != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? cs.primaryContainer
                                  : cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t.pill!,
                              style: text.caption.copyWith(
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? cs.onPrimaryContainer
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
    return iconOnly ? CustomTooltip(message: t.label, child: tab) : tab;
  }
}

/// A tab with the shared focus ring on its own shape, inside it (the track is
/// only 3 px away), so no tab or strip changes size.
class _RingedTab extends StatefulWidget {
  const _RingedTab({required this.radius, required this.builder});

  final double radius;
  final Widget Function(ValueChanged<bool> onFocusChange) builder;

  @override
  State<_RingedTab> createState() => _RingedTabState();
}

class _RingedTabState extends State<_RingedTab> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      focused: _focused,
      radius: widget.radius,
      child: widget.builder((f) => setState(() => _focused = f)),
    );
  }
}
