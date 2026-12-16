import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/event_log_view.dart';
import '../../../domain/log_event.dart';
import '../common/ambient_text_width.dart';
import '../common/bar_chip.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import 'event_log_row.dart';

/// The log's 56 px header: icon tile and title, the filter
/// chips, *Search log*, then Follow, Copy, Clear and Close. [narrow] drops the
/// title text, steps the chips down to icon and count and narrows the
/// search; without [showCounts] the chips also drop their counts, which stay
/// in their tooltips.
class EventLogHeader extends StatelessWidget {
  const EventLogHeader({
    super.key,
    required this.narrow,
    this.showCounts = true,
    required this.filter,
    required this.counts,
    required this.onFilter,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.follow,
    required this.onFollow,
    required this.copiedCount,
    required this.onCopy,
    required this.onClear,
    required this.onClose,
  });

  /// The search's widest: in the full header 36 px less than before
  /// Follow came, so the header needs no more room than it did.
  static const double searchWidth = 204;
  static const double searchWidthNarrow = 160;

  static const double height = 56;

  /// The widths the full header lays out around the chips and the search,
  /// which [narrowFor] adds up: padding, the icon tile, its gap to the
  /// title, the gap to the chips, the gaps either side of the search, the
  /// divider with its air and the four buttons with theirs.
  static const double _fullPadding = 16 + 10;
  static const double _tile = 30;
  static const double _titleGap = 10;
  static const double _filtersGap = 16;
  static const double _searchGap = 8;
  static const double _divider = 1 + 2 * 2 + 2;
  // A 36 px button takes its 48 px tap target.
  static const double _buttons = 4 * 48 + 3 * 6;
  static const double _chipGap = 6;

  /// The narrow header's padding and the gaps around its chips and search.
  static const double _narrowPadding = 12 + 6;
  static const double _narrowFiltersGap = 8;
  static const double _narrowSearchGap = 6;

  /// The header's mode at [width]: full only when the search keeps its whole
  /// [searchWidth] beside what that header lays out with the real [counts];
  /// else narrow when its search keeps 160 px beside the chips with their
  /// counts; else bare, the chips without them, where the search keeps 160 px
  /// at any count.
  static EventLogHeaderMode modeFor(
    BuildContext context,
    double width,
    Map<EventLogFilter, int> counts,
  ) {
    final title = ambientTextWidth(
      context,
      'Event log',
      AppText.of(context).cardTitle,
    );
    return eventLogHeaderMode(
      width: width,
      fullRest:
          _fullPadding +
          _tile +
          _titleGap +
          title +
          _filtersGap +
          estimatedFiltersWidth(context, counts, narrow: false) +
          2 * _searchGap +
          _divider +
          _buttons,
      narrowRest:
          _narrowPadding +
          _tile +
          _narrowFiltersGap +
          estimatedFiltersWidth(context, counts, narrow: true) +
          2 * _narrowSearchGap +
          _divider +
          _buttons,
      searchWidth: searchWidth,
      searchWidthNarrow: searchWidthNarrow,
    );
  }

  /// The width the chips' row takes, for a test to compare with the
  /// rendered one.
  @visibleForTesting
  static double estimatedFiltersWidth(
    BuildContext context,
    Map<EventLogFilter, int> counts, {
    required bool narrow,
    bool showCounts = true,
  }) {
    var w = _chipGap * (EventLogFilter.values.length - 1);
    for (final f in EventLogFilter.values) {
      w += _LogFilterChip.estimateWidth(
        context,
        f,
        counts[f] ?? 0,
        iconOnly: narrow,
        showCount: showCounts,
      );
    }
    return w;
  }

  final bool narrow;

  /// False in the bare mode: the chips drop their counts, which move to
  /// their tooltips. Only with [narrow].
  final bool showCounts;
  final EventLogFilter filter;
  final Map<EventLogFilter, int> counts;
  final ValueChanged<EventLogFilter> onFilter;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearch;

  /// Whether the list follows the newest event.
  final bool follow;
  final VoidCallback onFollow;

  /// Rows just copied, while Copy shows its check; null otherwise.
  final int? copiedCount;

  /// Null disables the button (nothing to copy or clear).
  final VoidCallback? onCopy;
  final VoidCallback? onClear;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final gap = narrow ? 6.0 : _searchGap;
    return Container(
      height: height,
      padding: EdgeInsets.fromLTRB(narrow ? 12 : 16, 0, narrow ? 6 : 10, 0),
      decoration: BoxDecoration(
        color: AppTheme.chromeBackground(cs),
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          const DialogIconTile(Icons.format_list_bulleted, size: _tile),
          if (!narrow) ...[
            const SizedBox(width: _titleGap),
            Text('Event log', style: t.cardTitle, maxLines: 1),
          ],
          SizedBox(width: narrow ? 8 : _filtersGap),
          Row(
            key: const ValueKey('event-log-filters'),
            spacing: _chipGap,
            children: [
              for (final f in EventLogFilter.values)
                _LogFilterChip(
                  filter: f,
                  count: counts[f] ?? 0,
                  selected: filter == f,
                  iconOnly: narrow,
                  showCount: showCounts,
                  onPressed: () => onFilter(f),
                ),
            ],
          ),
          SizedBox(width: gap),
          // The search takes what is left, up to its width, at the right.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: narrow ? searchWidthNarrow : searchWidth,
                ),
                child: _SearchField(
                  controller: search,
                  focusNode: searchFocus,
                  // The narrow field has no room for the longer hint.
                  hint: narrow ? 'Search' : 'Search log',
                  onChanged: onSearch,
                ),
              ),
            ),
          ),
          SizedBox(width: gap),
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: cs.outlineVariant,
          ),
          const SizedBox(width: 2),
          // 6 px apart: a button's focus ring reaches 4 px, so 2 px of air
          // are left before the next button's face.
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              _HeaderButton(
                key: const ValueKey('event-log-follow'),
                icon: Icons.vertical_align_top,
                tooltip: 'Follow new events',
                selected: follow,
                onPressed: onFollow,
              ),
              _HeaderButton(
                key: const ValueKey('event-log-copy'),
                icon: copiedCount == null ? Icons.copy_outlined : Icons.check,
                tooltip: copiedCount == null
                    ? 'Copy'
                    : 'Copied $copiedCount ${copiedCount == 1 ? 'event' : 'events'}',
                onPressed: onCopy,
              ),
              _HeaderButton(
                key: const ValueKey('event-log-clear'),
                icon: Icons.delete_outline,
                tooltip: 'Clear',
                onPressed: onClear,
              ),
              _HeaderButton(
                key: const ValueKey('event-log-close'),
                icon: Icons.close,
                tooltip: 'Close',
                onPressed: onClose,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LogFilterChip extends StatelessWidget {
  const _LogFilterChip({
    required this.filter,
    required this.count,
    required this.selected,
    required this.iconOnly,
    required this.showCount,
    required this.onPressed,
  });

  final EventLogFilter filter;
  final int count;
  final bool selected;
  final bool iconOnly;
  final bool showCount;
  final VoidCallback onPressed;

  static const double _mark = 14;

  static TextStyle _labelStyle(BuildContext context) =>
      AppText.of(context).description.copyWith(fontWeight: FontWeight.w500);

  static TextStyle _countStyle(BuildContext context) => AppText.of(context)
      .caption
      .copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// All keeps its name even when narrow: it has no icon of its own.
  static bool _showsLabel(EventLogFilter filter, bool iconOnly) =>
      !iconOnly || filter == EventLogFilter.all;

  bool get _showLabel => _showsLabel(filter, iconOnly);

  /// The chip's width, from its parts as laid out: padding, the mark (All
  /// has none), the label and the count, with the bar chip's gap between.
  static double estimateWidth(
    BuildContext context,
    EventLogFilter filter,
    int count, {
    required bool iconOnly,
    bool showCount = true,
  }) {
    final parts = [
      if (filter != EventLogFilter.all) _mark,
      if (_showsLabel(filter, iconOnly))
        ambientTextWidth(context, filter.label, _labelStyle(context)),
      if (showCount)
        ambientTextWidth(
          context,
          eventLogChipCount(count, narrow: iconOnly),
          _countStyle(context),
        ),
    ];
    return 2 * _padding(iconOnly) +
        parts.fold<double>(0, (a, b) => a + b) +
        BarChip.gap * (parts.length - 1);
  }

  static double _padding(bool iconOnly) =>
      iconOnly ? 9 : BarChip.defaultPadding;

  /// The chip's mark: Alerts' red dot, the type's icon, none for All.
  Widget? _markOf(BuildContext context, Color fg) {
    Widget icon(LogEventType type) =>
        Icon(logSourceIcon(type), size: _mark, color: fg);
    return switch (filter) {
      EventLogFilter.all => null,
      EventLogFilter.alerts => SizedBox.square(
        dimension: _mark,
        child: Center(
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
      EventLogFilter.commands => icon(LogEventType.command),
      EventLogFilter.connection => icon(LogEventType.connectivity),
      EventLogFilter.osc => icon(LogEventType.osc),
      EventLogFilter.web => icon(LogEventType.web),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final fg = selected ? cs.onPrimaryContainer : t.secondary;
    // Without its count on the chip, the tooltip carries it, exact.
    final label = showCount ? filter.label : '${filter.label}: $count';
    final chip = BarChip(
      key: ValueKey('event-log-filter-${filter.name}'),
      selected: selected,
      padding: _padding(iconOnly),
      // A chip with nothing behind it stays in place, dimmed; a selected
      // one that empties stays selected.
      onPressed: count == 0 ? null : onPressed,
      children: [
        ?_markOf(context, fg),
        if (_showLabel)
          Text(filter.label, style: _labelStyle(context).copyWith(color: fg)),
        if (showCount)
          Text(
            eventLogChipCount(count, narrow: iconOnly),
            style: _countStyle(context)
                .copyWith(color: selected ? cs.onPrimaryContainer : t.tertiary),
          ),
      ],
    );
    final needsTooltip = !_showLabel || !showCount;
    return Semantics(
      label: needsTooltip ? label : null,
      selected: selected,
      child: needsTooltip ? CustomTooltip(message: label, child: chip) : chip,
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('event-log-search'),
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      style: plainFieldStyle,
      decoration: dialogFieldDecoration(
        context,
        hintText: hint,
        prefixIcon: Icons.search,
        pill: true,
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 4),
          // The clear button keeps its slot while the field is empty.
          child: Visibility(
            visible: controller.text.isNotEmpty,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: FieldSlotButton.clearSearch(
              key: const ValueKey('event-log-search-clear'),
              onPressed: () => onChanged(''),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 36 px icon button of the header with its tooltip. [selected] fills
/// it in the primary container, the state colour (Follow while on).
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  static const double _size = 36;

  /// A circle in every state, selected included.
  static const double _radius = _size / 2;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return CustomTooltip(
      message: tooltip,
      child: RingFocus(
        radius: _radius,
        child: IconButton(
          icon: Icon(icon, size: 18),
          onPressed: onPressed,
          isSelected: selected,
          style: RingFocus.style(
            selected
                ? IconButton.styleFrom(
                    backgroundColor: cs.primaryContainer,
                    foregroundColor: cs.onPrimaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(_radius),
                    ),
                  )
                : null,
          ),
          visualDensity: VisualDensity.standard,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(
            width: _size,
            height: _size,
          ),
        ),
      ),
    );
  }
}
