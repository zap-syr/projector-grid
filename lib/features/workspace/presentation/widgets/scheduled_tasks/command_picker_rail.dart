import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/scheduled_commands.dart';
import '../command_library/library_rail.dart';
import '../command_library/library_scroll.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/focus_ring.dart';
import '../common/scroll_fade.dart';
import '../custom_tooltip.dart';
import 'command_field.dart';

/// The picker's categories, each with how many commands the list holds there.
/// A category with none stays in its place, dimmed: picking it says why it is
/// empty.
///
/// One Tab stop, as the Command Library's rail: the selected item wears the
/// ring while the rail has the focus, and Up and Down move the selection. A
/// click leaves the focus in the search field. [compact] shows an item as its
/// icon and count, with the name in a tooltip.
class CommandPickerRail extends StatefulWidget {
  const CommandPickerRail({
    super.key,
    required this.counts,
    required this.selected,
    required this.onSelect,
    required this.compact,
  });

  static const double fullWidth = 208;
  static const double compactWidth = LibraryRail.compactWidth;

  /// An item's height, and the space under it: the ring's 4 px and 2 px of
  /// surface, so it clears the next item and the selected one's fill.
  static const double itemHeight = 30;
  static const double itemGap = 6;

  /// The corner radius of an item, also its focus ring's.
  static const double itemRadius = 8;

  /// Narrower than elsewhere, so the thumb stands beside the items and the
  /// longest name keeps its room.
  static const double thumb = 4;

  final Map<CommandCategory?, int> counts;

  /// Null for all.
  final CommandCategory? selected;
  final ValueChanged<CommandCategory?> onSelect;
  final bool compact;

  @override
  State<CommandPickerRail> createState() => _CommandPickerRailState();
}

class _CommandPickerRailState extends State<CommandPickerRail> {
  static const _all = <CommandCategory?>[null, ...CommandCategory.values];

  final _scroll = ScrollController();
  final _itemKeys = {for (final c in _all) c: GlobalKey()};
  var _hasFocus = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CommandPickerRail old) {
    super.didUpdateWidget(old);
    if (widget.selected == old.selected) return;
    // An arrow key can select past the visible part.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final item = _itemKeys[widget.selected]?.currentContext;
      if (item != null && item.mounted) revealClearOfFade(item, _scroll);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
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
      debugLabel: 'command picker rail',
      onKeyEvent: _onKey,
      onFocusChange: (f) => setState(() => _hasFocus = f),
      child: Container(
        width: widget.compact
            ? CommandPickerRail.compactWidth
            : CommandPickerRail.fullWidth,
        color: DialogSurfaces.of(context).editor,
        child: AppScrollbar(
          controller: _scroll,
          thumbVisibility: true,
          thickness: CommandPickerRail.thumb,
          child: ScrollFade(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(6, 10, 7, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: CommandPickerRail.itemGap,
                children: [
                  for (final c in _all)
                    _RailItem(
                      key: _itemKeys[c],
                      label: c?.label ?? 'All',
                      icon: commandCategoryIcon(c),
                      count: widget.counts[c] ?? 0,
                      selected: widget.selected == c,
                      ringed: _hasFocus,
                      compact: widget.compact,
                      onTap: () => widget.onSelect(c),
                    ),
                ],
              ),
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
    required this.ringed,
    required this.compact,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int count;
  final bool selected;

  /// The rail has the focus: the selected item wears the ring.
  final bool ringed;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final shape = BorderRadius.circular(CommandPickerRail.itemRadius);
    final fg = selected
        ? cs.onPrimaryContainer
        : count == 0
        ? t.disabled
        : null;
    final number = Text(
      '$count',
      style: t.caption.copyWith(
        color: fg,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final glyph = Icon(icon, size: 16, color: fg ?? t.secondary);
    final item = Semantics(
      selected: selected,
      button: true,
      label: compact ? label : null,
      child: FocusRing(
        focused: selected && ringed,
        radius: CommandPickerRail.itemRadius,
        outside: true,
        distance: 2,
        child: Material(
          color: selected ? cs.primaryContainer : Colors.transparent,
          borderRadius: shape,
          child: InkWell(
            borderRadius: shape,
            canRequestFocus: false,
            onTap: onTap,
            child: SizedBox(
              height: CommandPickerRail.itemHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Row(
                  children: [
                    glyph,
                    if (compact)
                      // Three digits in large text take less than their size
                      // rather than run out of the item.
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: number,
                        ),
                      )
                    else ...[
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.description.copyWith(
                            fontWeight: FontWeight.w500,
                            color: fg ?? t.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      number,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return CustomTooltip(
      message: label,
      placement: TooltipPlacement.right,
      enabled: compact,
      child: item,
    );
  }
}
