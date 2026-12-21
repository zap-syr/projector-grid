import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_icons.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../common/scroll_fade.dart';
import '../panel/panel_icon_data.dart';

/// The category rail: `All` and the categories in rail order, each with how
/// many rows the whole Library holds there. The counts come from the caller
/// and never change with the search, the switch or the project, so the rail
/// never shifts.
class LibraryRail extends StatelessWidget {
  const LibraryRail({
    super.key,
    required this.counts,
    required this.selected,
    required this.onSelect,
    this.width = boardWidth,
  });

  /// The rail's width in the 980 px dialog.
  static const double boardWidth = 244;

  final double width;

  /// A rail item: a 35 px pill, 2 px apart.
  static const double itemHeight = 35;
  static const double itemGap = 2;

  final Map<LibraryCategory?, int> counts;

  /// The selected category, or null for `All`.
  final LibraryCategory? selected;
  final ValueChanged<LibraryCategory?> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      color: DialogSurfaces.of(context).card,
      child: ScrollFade(
        child: FocusClearOfFade(
          child: SingleChildScrollView(
            // 6 px at the sides and 10 inside an item (the board has 8 and
            // 12): the 10 px gaps now in the item leave "Installation and
            // system" 6 px short of its room otherwise.
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: itemGap,
              children: [
                for (final c in [null, ...LibraryCategory.values])
                  _RailItem(
                    key: ValueKey('library-rail-${c?.name ?? 'all'}'),
                    label: c?.label ?? 'All',
                    icon: c == null
                        ? Icons.grid_view
                        : panelIconData(defaultIconFor(c)),
                    count: counts[c] ?? 0,
                    selected: selected == c,
                    onTap: () => onSelect(c),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    const radius = LibraryRail.itemHeight / 2;
    final fg = selected ? cs.onSecondaryContainer : t.secondary;
    return Semantics(
      selected: selected,
      button: true,
      child: RingFocus(
        radius: radius,
        distance: 2,
        outside: false,
        child: Material(
          color: selected ? cs.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: onTap,
            // The ring is the focus look; a click leaves no ink.
            focusColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            child: SizedBox(
              height: LibraryRail.itemHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(icon, size: 18, color: fg),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        // The same weight selected or not, so the longest
                        // label ("Installation and system") keeps its room.
                        style: t.body.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '$count',
                      style: t.caption.copyWith(
                        color: selected ? cs.onSecondaryContainer : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
