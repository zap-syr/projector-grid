import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_icons.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/focus_ring.dart';
import '../common/scroll_fade.dart';
import '../custom_tooltip.dart';
import 'library_scroll.dart';
import '../panel/panel_icon_data.dart';

/// The category rail: `All` and the categories in rail order, each with how
/// many rows the whole Library holds there. The counts come from the caller
/// and never change with the search, the switch or the project, so the rail
/// never shifts.
///
/// The rail is one Tab stop, like the list: the selected item wears the ring
/// while the rail has the focus, and Up and Down move the selection. Below
/// the board's width ([compact]) an item is its icon and count, with the
/// category's name in a tooltip, so the list keeps its room.
class LibraryRail extends StatefulWidget {
  const LibraryRail({
    super.key,
    required this.counts,
    required this.selected,
    required this.onSelect,
    this.compact = false,
    this.width = boardWidth,
  });

  /// The rail's width in the 980 px dialog, and compact.
  static const double boardWidth = 244;
  static const double compactWidth = 76;

  final double width;
  final bool compact;

  /// A rail item: a 35 px pill, 2 px apart.
  static const double itemHeight = 35;
  static const double itemGap = 2;

  final Map<LibraryCategory?, int> counts;

  /// The selected category, or null for `All`.
  final LibraryCategory? selected;
  final ValueChanged<LibraryCategory?> onSelect;

  @override
  State<LibraryRail> createState() => _LibraryRailState();
}

class _LibraryRailState extends State<LibraryRail> {
  static const _all = <LibraryCategory?>[null, ...LibraryCategory.values];

  final _focus = FocusNode(debugLabel: 'library rail');
  final _scroll = ScrollController();
  var _hasFocus = false;

  /// What the items take: the padding, twelve 35 px items and the gaps.
  static const double _contentHeight =
      16 + 12 * LibraryRail.itemHeight + 11 * LibraryRail.itemGap;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final at = _all.indexOf(widget.selected);
    final next = (at + step).clamp(0, _all.length - 1);
    if (next != at) widget.onSelect(_all[next]);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      onFocusChange: (f) => setState(() => _hasFocus = f),
      child: Container(
        width: widget.width,
        color: DialogSurfaces.of(context).card,
        child: LayoutBuilder(
          builder: (context, box) {
            // A short window cuts the rail: the thumb shows, and the items
            // leave room for it.
            final overflows = _contentHeight > box.maxHeight;
            return AppScrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: ScrollFade(
                child: FocusClearOfFade(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    // 6 px at the sides and 10 inside an item (the board has 8
                    // and 12): the 10 px gaps now in the item leave
                    // "Installation and system" 6 px short of its room
                    // otherwise.
                    padding: EdgeInsets.fromLTRB(6, 8, overflows ? 12 : 6, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: LibraryRail.itemGap,
                      children: [
                        for (final c in _all)
                          _RailItem(
                            key: ValueKey('library-rail-${c?.name ?? 'all'}'),
                            label: c?.label ?? 'All',
                            icon: c == null
                                ? Icons.grid_view
                                : panelIconData(defaultIconFor(c)),
                            count: widget.counts[c] ?? 0,
                            selected: widget.selected == c,
                            ringed: _hasFocus,
                            compact: widget.compact,
                            scroll: _scroll,
                            onTap: () {
                              _focus.requestFocus();
                              widget.onSelect(c);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.ringed,
    required this.compact,
    required this.scroll,
    required this.onTap,
  });

  /// The rail's scroll controller, to bring a selected item clear of the
  /// fades.
  final ScrollController scroll;
  final String label;
  final IconData icon;
  final int count;
  final bool selected;

  /// The rail has the focus: the selected item wears the ring.
  final bool ringed;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  @override
  void didUpdateWidget(_RailItem old) {
    super.didUpdateWidget(old);
    // An arrow key can select past the visible part of a short rail.
    if (widget.selected && !old.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) revealClearOfFade(context, widget.scroll);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    const radius = LibraryRail.itemHeight / 2;
    final selected = widget.selected;
    final fg = selected ? cs.onSecondaryContainer : t.secondary;
    final count = Text(
      '${widget.count}',
      style: t.caption.copyWith(
        color: selected ? cs.onSecondaryContainer : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    Widget item = Semantics(
      selected: selected,
      button: true,
      label: widget.label,
      child: FocusRing(
        focused: selected && widget.ringed,
        radius: radius,
        distance: 2,
        child: Material(
          color: selected ? cs.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: widget.onTap,
            // The rail is one Tab stop and its ring is the focus look; a
            // click leaves no ink.
            canRequestFocus: false,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: SizedBox(
              height: LibraryRail.itemHeight,
              child: Padding(
                // Compact, 6 px keeps the icon and the count inside the focus
                // ring.
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 6 : 10,
                ),
                child: widget.compact
                    // The icon at one left edge and the count on one right
                    // edge, whatever the count's digits.
                    ? Row(
                        children: [
                          Icon(widget.icon, size: 18, color: fg),
                          const Spacer(),
                          count,
                        ],
                      )
                    : Row(
                        spacing: 10,
                        children: [
                          Icon(widget.icon, size: 18, color: fg),
                          Expanded(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              // The same weight selected or not, so the
                              // longest label ("Installation and system")
                              // keeps its room.
                              style: t.body.copyWith(
                                color: fg,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          count,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.compact) {
      item = CustomTooltip(
        message: widget.label,
        placement: TooltipPlacement.right,
        child: item,
      );
    }
    return item;
  }
}
