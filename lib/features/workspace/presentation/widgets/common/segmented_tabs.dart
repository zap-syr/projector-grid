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
    this.enabled = true,
  });

  final T value;

  /// False dims this tab and takes its clicks away; the strip's other tabs
  /// work. The strip's own `enabled` switches all of them.
  final bool enabled;

  /// A small amber dot right of the label for state the tab carries (unstored
  /// edits). It hangs beside the label and takes no layout width, so the
  /// label stays centred in the tab and does not move when the dot comes.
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

  /// The width a 40 px strip of [labels] takes, to pick a step before
  /// building it: each tab is its label in the bold weight (the weight the
  /// strip reserves), an optional 16 px icon and a 6 px gap, 12 px padding and
  /// a 1 px border each side; or with [iconOnly] the icon alone in the same
  /// padding. Text is measured in the ambient style at the current text scale.
  static double widthOf(
    BuildContext context,
    List<String> labels, {
    required bool icons,
    bool iconOnly = false,
  }) {
    final style = AppText.of(context).body
        .copyWith(fontWeight: FontWeight.w600);
    var w = 2 * (inset + 1) + (labels.length - 1) * gap;
    for (final label in labels) {
      w += 2 + 2 * tallIconPadding;
      if (iconOnly) {
        w += 16;
      } else {
        w += (icons ? 16 + 6 : 0) + _labelWidth(context, label, style);
      }
    }
    return w;
  }

  /// The padding of a tab's content on each side, by strip kind.
  double get _tabPadding => iconOnly
      ? (_short ? 8 : tallIconPadding)
      : dense
      ? 10
      : 12;

  bool get _short => short ?? (iconOnly || dense);
  double get _height => _short ? 32 : 40;

  // Pills: half the strip's height for the track, half the tab's for a tab
  // (height minus the inset on both sides and the track's 1 px border).
  double get _trackRadius => _height / 2;
  double get _tabRadius => _trackRadius - inset - 1;

  /// A count pill is fully round.
  static const double _countRadius = 999;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final strip = Container(
      height: _height,
      padding: const EdgeInsets.all(inset),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(_trackRadius),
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
    final dark = theme.brightness == Brightness.dark;
    // The selected tab: white on the grey track in light; in dark the
    // primary container with a half-strength primary border, the same
    // selection look as the mode tiles and chips (a lighter step of the
    // track alone left only the bold weight to mark it).
    final selectedFg = dark ? cs.onPrimaryContainer : cs.onSurface;
    final fg = !t.enabled
        ? text.disabled
        : isSelected
        ? selectedFg
        : cs.onSurfaceVariant;
    final raised = dark ? cs.primaryContainer : cs.surfaceContainerLowest;
    final selectedBorder = dark
        ? cs.primary.withValues(alpha: 0.5)
        : cs.outlineVariant;
    final selectedPillFill = dark
        ? cs.onPrimaryContainer.withValues(alpha: 0.16)
        : cs.primaryContainer;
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
            // The theme's own hover in both themes. In dark the selected tab
            // is marked by its primary fill and border, not by being the
            // brightest shape, so the full hover can't be mistaken for it
            // and is no longer lost against the track.
            hoverColor: null,
            borderRadius: BorderRadius.circular(_tabRadius),
            onTap: isSelected || !enabled || !t.enabled
                ? null
                : () => onChanged(t.value),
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
                      ? selectedBorder
                      : selectedBorder.withValues(alpha: 0),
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
                          child: Stack(
                            // The marker dot hangs right of the label without
                            // taking layout width, so the label is centred in
                            // its tab with or without it.
                            clipBehavior: Clip.none,
                            children: [
                              // Always laid out in the selected (bold) weight,
                              // so the tab is as wide unselected as selected
                              // and its neighbours never move on a switch.
                              // Never painted: the real label is the Text.
                              Opacity(
                                opacity: 0,
                                child: ExcludeSemantics(
                                  child: RichText(
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textScaler: MediaQuery.textScalerOf(
                                      context,
                                    ),
                                    text: TextSpan(
                                      text: t.label,
                                      style: DefaultTextStyle.of(context).style
                                          .merge(
                                            text.body.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: Align(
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
                              ),
                              if (t.marker ?? false)
                                Positioned(
                                  right: -12,
                                  top: 0,
                                  bottom: 0,
                                  width: 6,
                                  child: Center(
                                    child: SizedBox.square(
                                      dimension: 6,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: AppStatusColors.of(context)
                                              .warning,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (t.pill != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? selectedPillFill
                                  : cs.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(_countRadius),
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

/// The width [text] takes in [style] as a `Text` draws it: merged into the
/// ambient default style, which carries the app's font family (measured
/// without that merge it is the fallback font and comes out too narrow).
double _labelWidth(BuildContext context, String text, TextStyle style) {
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}
