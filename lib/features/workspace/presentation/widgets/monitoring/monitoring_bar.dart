import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/monitoring_filter.dart';
import '../../../domain/monitoring_search_hint.dart';
import '../../../domain/monitoring_table_columns.dart';
import '../../../domain/monitoring_view_settings.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/monitoring_filter_provider.dart';
import '../../providers/monitoring_status_provider.dart';
import '../../providers/monitoring_view_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/ambient_text_width.dart';
import '../common/bar_chip.dart';
import '../common/dialog_parts.dart';
import '../common/menu_check_gutter.dart';
import '../common/ring_focus.dart';
import '../common/segmented_tabs.dart';
import '../custom_tooltip.dart';
import 'monitoring_layout_watch.dart';

/// How much the bar spells out; each step is tried in turn until the
/// search keeps a usable width.
enum _BarStep {
  /// Everything in words.
  full,

  /// The quick filters drop their names (kept in a tooltip) for an icon
  /// and the count.
  iconFilters,

  /// Also Group by, the density and the view switch go to icons.
  compact,
}

/// The 56 px bar above the data. On the left what picks the
/// projectors: search, the quick filters with their counts, Group by. On
/// the right what lays them out: the column chooser in Table or the density
/// switch in Cards, then Table / Cards.
class MonitoringBar extends ConsumerStatefulWidget {
  const MonitoringBar({super.key});

  static const double height = 56;

  /// The estimated widths the step thresholds use, for a test to compare
  /// with the rendered strips.
  @visibleForTesting
  static double estimatedDensityWidth(BuildContext context, bool compact) =>
      _MonitoringBarState._densityWidth(context, compact);

  @visibleForTesting
  static double estimatedViewWidth(BuildContext context, bool compact) =>
      _MonitoringBarState._viewWidth(context, compact);

  @override
  ConsumerState<MonitoringBar> createState() => _MonitoringBarState();
}

class _MonitoringBarState extends ConsumerState<MonitoringBar> {
  /// Between the bar's blocks, and between the chips.
  static const double _gap = 8;
  static const double _chipGap = 6;
  static const double _maxSearch = 260;

  late final _search = TextEditingController(
    text: ref.read(monitoringFilterProvider).query,
  );
  late final _searchFocus = FocusNode(
    debugLabel: 'monitoring-search',
    onKeyEvent: _onSearchKey,
  );

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Esc empties a search first; on an empty one it goes on up, where it
  /// closes the projector panel.
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _search.text.isEmpty) {
      return KeyEventResult.ignored;
    }
    _setQuery('');
    return KeyEventResult.handled;
  }

  void _setQuery(String query) {
    if (_search.text != query) _search.text = query;
    ref.read(monitoringFilterProvider.notifier).setQuery(query);
  }

  @override
  Widget build(BuildContext context) {
    // Show all (in the empty view) clears the search from outside.
    ref.listen(monitoringFilterProvider.select((f) => f.query), (_, query) {
      if (_search.text != query) _search.text = query;
    });
    ref.listen(monitoringSearchFocusProvider, (_, _) {
      _searchFocus.requestFocus();
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
    });
    final cs = Theme.of(context).colorScheme;

    return Container(
      height: MonitoringBar.height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.chromeBackground(cs),
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: LayoutBuilder(builder: (context, c) => _row(context, c.maxWidth)),
    );
  }

  /// The first step that leaves the search its room, from estimates of
  /// each block's width in the style its text is drawn with. [searchCount]
  /// is the count the search shows at its end, which with the short hint
  /// needs more than a step's usual room; null when it shows none.
  _BarStep _stepFor(
    BuildContext context,
    double width,
    QuickFilterCounts counts,
    bool byGroup,
    String? searchCount,
  ) {
    final searchMin = searchCount == null
        ? 0.0
        : _SearchField.minWidth(context, searchCount);
    for (final step in _BarStep.values) {
      final iconFilters = step != _BarStep.full;
      final compact = step == _BarStep.compact;
      var chips = 0.0;
      for (final f in MonitoringQuickFilter.values) {
        chips += _FilterChip.estimateWidth(
          context,
          f,
          counts[f],
          iconOnly: iconFilters,
        );
      }
      chips += _chipGap * (MonitoringQuickFilter.values.length - 1);
      final rest =
          chips +
          _GroupByButton.estimateWidth(context, byGroup, iconOnly: compact) +
          _densityWidth(context, compact) +
          _viewWidth(context, compact) +
          5 * _gap;
      final room = width - rest;
      final enough = switch (step) {
        _BarStep.full => math.max(220.0, searchMin),
        _BarStep.iconFilters => math.max(160.0, searchMin),
        _BarStep.compact => double.negativeInfinity,
      };
      if (room >= enough) return step;
    }
    return _BarStep.compact;
  }

  Widget _row(BuildContext context, double width) {
    final mode = ref.watch(monitoringViewProvider.select((s) => s.mode));
    final density = ref.watch(
      monitoringViewProvider.select((s) => s.cardDensity),
    );
    final byGroup = ref.watch(
      monitoringViewProvider.select((s) => s.groupByGroup),
    );
    final view = ref.read(monitoringViewProvider.notifier);
    final filter = ref.watch(monitoringFilterProvider);
    final counts = ref.watch(
      monitoringStatusProvider.select((m) => quickFilterCounts(m.values)),
    );
    // Only a quick filter reserves room for the count: with a typed search
    // alone the hint is gone, and the steps stay as they were.
    final searchCount = filter.quick == MonitoringQuickFilter.all
        ? null
        : _SearchField.countText(ref, filter);
    final step = _stepFor(context, width, counts, byGroup, searchCount);
    final iconFilters = step != _BarStep.full;
    final compact = step == _BarStep.compact;
    final setQuick = ref.read(monitoringFilterProvider.notifier).setQuick;

    return Row(
      children: [
        // The search gives way first, so the chips and Group by never
        // overflow; what is left over sits before the right-hand controls.
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxSearch),
                  child: _SearchField(
                    controller: _search,
                    focusNode: _searchFocus,
                    filter: filter,
                    onChanged: _setQuery,
                  ),
                ),
              ),
              const SizedBox(width: _gap),
              Row(
                key: const ValueKey('monitoring-quick-filters'),
                spacing: _chipGap,
                children: [
                  for (final f in MonitoringQuickFilter.values)
                    _FilterChip(
                      filter: f,
                      count: counts[f],
                      selected: filter.quick == f,
                      iconOnly: iconFilters,
                      onPressed: () => setQuick(f),
                    ),
                ],
              ),
              const SizedBox(width: _gap),
              _GroupByButton(byGroup: byGroup, iconOnly: compact),
            ],
          ),
        ),
        const SizedBox(width: _gap),
        IndexedStack(
          key: const ValueKey('monitoring-bar-slot'),
          alignment: Alignment.centerRight,
          index: mode == MonitoringViewMode.table ? 0 : 1,
          children: [
            const _ColumnsButton(),
            SegmentedTabs<MonitoringCardDensity>(
              expand: false,
              tabs: [
                SegmentedTab(
                  value: MonitoringCardDensity.compact,
                  label: 'Compact',
                  icon: compact ? Icons.view_comfy_outlined : null,
                ),
                SegmentedTab(
                  value: MonitoringCardDensity.extended,
                  label: 'Extended',
                  icon: compact ? Icons.view_module_outlined : null,
                ),
              ],
              iconOnly: compact,
              short: false,
              selected: density,
              onChanged: view.setCardDensity,
            ),
          ],
        ),
        const SizedBox(width: _gap),
        SegmentedTabs<MonitoringViewMode>(
          key: const ValueKey('monitoring-view-switch'),
          expand: false,
          tabs: [
            SegmentedTab(
              value: MonitoringViewMode.table,
              label: 'Table',
              icon: Icons.table_rows_outlined,
            ),
            SegmentedTab(
              value: MonitoringViewMode.cards,
              label: 'Cards',
              icon: Icons.grid_view_outlined,
            ),
          ],
          iconOnly: compact,
          short: false,
          selected: mode,
          onChanged: view.setMode,
        ),
      ],
    );
  }

  static double _densityWidth(BuildContext context, bool compact) {
    final strip = compact
        ? SegmentedTabs.widthOf(
            context,
            const ['Compact', 'Extended'],
            icons: true,
            iconOnly: true,
          )
        : SegmentedTabs.widthOf(context, const [
            'Compact',
            'Extended',
          ], icons: false);
    // The column chooser shares the slot; the slot is the wider of the two.
    return strip > 48 ? strip : 48;
  }

  static double _viewWidth(BuildContext context, bool compact) =>
      SegmentedTabs.widthOf(
        context,
        const ['Table', 'Cards'],
        icons: true,
        iconOnly: compact,
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.filter,
    required this.count,
    required this.selected,
    required this.iconOnly,
    required this.onPressed,
  });

  final MonitoringQuickFilter filter;
  final int count;
  final bool selected;
  final bool iconOnly;
  final VoidCallback onPressed;

  static const double _mark = 14;

  static String labelOf(MonitoringQuickFilter f) => switch (f) {
    MonitoringQuickFilter.all => 'All',
    MonitoringQuickFilter.online => 'Online',
    MonitoringQuickFilter.attention => 'Attention',
    MonitoringQuickFilter.offline => 'Offline',
    MonitoringQuickFilter.standby => 'Standby',
  };

  static TextStyle _labelStyle(BuildContext context) =>
      AppText.of(context).description.copyWith(fontWeight: FontWeight.w500);

  static TextStyle _countStyle(BuildContext context) => AppText.of(context)
      .caption
      .copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// All has no mark beside its name, as in the mockup; on its own (icon
  /// only) it needs one.
  static bool _hasMark(MonitoringQuickFilter f, bool iconOnly) =>
      iconOnly || f != MonitoringQuickFilter.all;

  static double estimateWidth(
    BuildContext context,
    MonitoringQuickFilter f,
    int count, {
    required bool iconOnly,
  }) {
    final parts = [
      if (_hasMark(f, iconOnly)) _mark,
      if (!iconOnly)
        ambientTextWidth(context, labelOf(f), _labelStyle(context)),
      ambientTextWidth(context, '$count', _countStyle(context)),
    ];
    return 2 * BarChip.defaultPadding +
        parts.fold<double>(0, (a, b) => a + b) +
        BarChip.gap * (parts.length - 1);
  }

  /// A dot in the colour the table and the status bar use, or the icon of
  /// the mockup (standby's moon).
  Widget _mark14(BuildContext context, Color fg) {
    final cs = Theme.of(context).colorScheme;
    final sc = AppStatusColors.of(context);
    Widget dot(Color color) => SizedBox.square(
      dimension: _mark,
      child: Center(
        child: Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
    return switch (filter) {
      MonitoringQuickFilter.all => Icon(Icons.apps, size: _mark, color: fg),
      MonitoringQuickFilter.online => dot(sc.success),
      MonitoringQuickFilter.attention => dot(sc.warning),
      MonitoringQuickFilter.offline => dot(cs.outline),
      MonitoringQuickFilter.standby => Icon(
        Icons.dark_mode_outlined,
        size: _mark,
        color: fg,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final fg = selected ? cs.onPrimaryContainer : t.secondary;
    final label = labelOf(filter);
    final chip = BarChip(
      key: ValueKey('monitoring-filter-${filter.name}'),
      selected: selected,
      onPressed: count == 0 ? null : onPressed,
      children: [
        if (_hasMark(filter, iconOnly)) _mark14(context, fg),
        if (!iconOnly)
          Text(label, style: _labelStyle(context).copyWith(color: fg)),
        Text(
          '$count',
          style: _countStyle(context)
              .copyWith(color: selected ? cs.onPrimaryContainer : t.tertiary),
        ),
      ],
    );
    return Semantics(
      label: iconOnly ? label : null,
      selected: selected,
      child: iconOnly ? CustomTooltip(message: label, child: chip) : chip,
    );
  }
}

class _SearchField extends ConsumerWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.filter,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final MonitoringFilter filter;
  final ValueChanged<String> onChanged;

  /// The suffix's padding, the air between the count and the clear button
  /// and the clear button's slot.
  static const double _suffixPadding = 8 + 4;
  static const double _countGap = 4;

  /// The field's own air between its text and the icon slot, and between the
  /// text and the suffix (measured).
  static const double _textAir = 4;

  /// `8 of 20` while a search or a quick filter hides some projectors, null
  /// while neither is on. Watches what the count reads.
  static String? countText(WidgetRef ref, MonitoringFilter filter) {
    if (!filter.active) return null;
    final shows = watchMonitoringFilter(ref);
    final shown = ref.watch(
      workspaceProvider.select((nodes) => nodes.where(shows).length),
    );
    final total = ref.watch(workspaceProvider.select((nodes) => nodes.length));
    return '$shown of $total';
  }

  /// The suffix's width: its padding, the clear button's slot and, with a
  /// [count], the count and its gap.
  static double _suffixWidth(BuildContext context, String? count) =>
      _suffixPadding +
      FieldSlotButton.slot +
      (count == null
          ? 0
          : ambientTextWidth(context, count, AppText.of(context).description) +
                _countGap);

  /// The width of the narrowest field that shows the short hint whole beside
  /// [count], which the bar's steps leave the search.
  static double minWidth(BuildContext context, String? count) =>
      pillPrefixSlot +
      _textAir +
      ambientTextWidth(context, monitoringSearchHintShort, plainFieldStyle) +
      _textAir +
      _suffixWidth(context, count);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = countText(ref, filter);
    final countStyle = AppText.of(context).description;
    return LayoutBuilder(
      builder: (context, c) {
        // The longer hint only when it fits the text room, the short one if
        // that fits, else none, so it is never cut; the count at the end
        // takes room from it.
        final room =
            c.maxWidth -
            pillPrefixSlot -
            _textAir -
            _suffixWidth(context, count) -
            _textAir;
        final hint = monitoringSearchHint(
          textRoom: room,
          longWidth: ambientTextWidth(
            context,
            monitoringSearchHintLong,
            plainFieldStyle,
          ),
          shortWidth: ambientTextWidth(
            context,
            monitoringSearchHintShort,
            plainFieldStyle,
          ),
        );
        return TextField(
          key: const ValueKey('monitoring-search'),
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          style: plainFieldStyle,
          decoration: dialogFieldDecoration(
            context,
            hintText: hint.isEmpty ? null : hint,
            prefixIcon: Icons.search,
            pill: true,
            suffixIcon: Padding(
              padding: const EdgeInsets.only(left: 8, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (count != null) ...[
                    Text(
                      count,
                      key: const ValueKey('monitoring-shown-count'),
                      style: countStyle,
                    ),
                    // Air between the count and the clear button's ring,
                    // which fills its 32 px slot.
                    const SizedBox(width: _countGap),
                  ],
                  // The clear button's slot is kept while empty, so the
                  // count doesn't move when typing starts.
                  controller.text.isEmpty
                      ? const SizedBox.square(dimension: FieldSlotButton.slot)
                      : FieldSlotButton.clearSearch(
                          onPressed: () => onChanged(''),
                        ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GroupByButton extends ConsumerWidget {
  const _GroupByButton({required this.byGroup, required this.iconOnly});

  final bool byGroup;
  final bool iconOnly;

  static String labelOf(bool byGroup) =>
      byGroup ? 'Group by: group' : 'Group by: none';

  static TextStyle _style(BuildContext context) =>
      AppText.of(context).description.copyWith(fontWeight: FontWeight.w500);

  static double estimateWidth(
    BuildContext context,
    bool byGroup, {
    required bool iconOnly,
  }) =>
      2 * BarChip.defaultPadding +
      (iconOnly
          ? 14
          : ambientTextWidth(context, labelOf(byGroup), _style(context))) +
      BarChip.gap +
      16;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(monitoringViewProvider.notifier);
    final t = AppText.of(context);
    final label = labelOf(byGroup);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        MenuItemButton(
          leadingIcon: MenuCheckGutter(checked: byGroup),
          onPressed: () => notifier.setGroupByGroup(true),
          child: const Text('Group'),
        ),
        MenuItemButton(
          leadingIcon: MenuCheckGutter(checked: !byGroup),
          onPressed: () => notifier.setGroupByGroup(false),
          child: const Text('None'),
        ),
      ],
      builder: (context, controller, _) {
        final chip = BarChip(
          key: const ValueKey('monitoring-group-by'),
          selected: false,
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          children: [
            if (iconOnly)
              Icon(Icons.workspaces_outlined, size: 14, color: t.secondary)
            else
              Text(label, style: _style(context).copyWith(color: t.secondary)),
            Icon(Icons.expand_more, size: 16, color: t.secondary),
          ],
        );
        return iconOnly ? CustomTooltip(message: label, child: chip) : chip;
      },
    );
  }
}

/// The column chooser: a checkbox per column, then *Show all columns* and
/// *Fit columns to window*. The menu stays open while columns are toggled.
class _ColumnsButton extends ConsumerWidget {
  const _ColumnsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(monitoringViewProvider.select((s) => s.columns));
    final fit = ref.watch(
      appSettingsProvider.select((s) => s.monitoringFitToWidth),
    );
    final visible = resolveMonitoringTableColumns(saved);
    final notifier = ref.read(monitoringViewProvider.notifier);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        for (final c in kMonitoringTableColumns)
          MenuItemButton(
            closeOnActivate: false,
            leadingIcon: MenuCheckGutter(checked: visible.contains(c.id)),
            onPressed: () => notifier.toggleColumn(c.id),
            child: SizedBox(width: 180, child: Text(c.label)),
          ),
        const Divider(),
        MenuItemButton(
          leadingIcon: const MenuCheckGutter(),
          onPressed: () => notifier.setColumns([
            for (final c in kMonitoringTableColumns) c.id,
          ]),
          child: const Text('Show all columns'),
        ),
        MenuItemButton(
          leadingIcon: MenuCheckGutter(checked: fit),
          onPressed: () => ref
              .read(appSettingsProvider.notifier)
              .setMonitoringFitToWidth(!fit),
          child: const Text('Fit columns to window'),
        ),
      ],
      builder: (context, controller, _) => CustomTooltip(
        message: 'Columns',
        child: RingFocus(
          // The 40 px face is a circle.
          radius: 20,
          child: IconButton(
            style: RingFocus.style(),
            icon: const Icon(Icons.view_column_outlined, size: 20),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
          ),
        ),
      ),
    );
  }
}
