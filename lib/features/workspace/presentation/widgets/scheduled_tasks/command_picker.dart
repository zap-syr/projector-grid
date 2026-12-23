import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/scheduled_commands.dart';
import '../command_library/library_list.dart';
import '../common/ambient_text_width.dart';
import '../common/app_scrollbar.dart';
import '../common/app_switch.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../common/scroll_fade.dart';
import '../control_bar/answer_guard.dart';
import '../custom_tooltip.dart';
import 'command_picker_rail.dart';

const _bodyHeight = 220.0;
const _tileHeight = 40.0;
const _gap = 6.0;
const _columns = 2;

/// The open command picker, under the command field inside the editor:
/// search on top, categories with counts on the left, the commands as tiles
/// in two columns, and under them a way out to a typed command string and the
/// switch that hides what no projector of the project supports. The search
/// has the focus and the best match is lit; arrows move from it through the
/// tiles, Enter picks the lit one, Esc closes.
class CommandPicker extends StatefulWidget {
  const CommandPicker({
    super.key,
    required this.catalog,
    required this.models,
    required this.selected,
    required this.onlySupported,
    required this.onOnlySupported,
    required this.onPick,
    required this.onCommandString,
    required this.onClose,
    this.onLit,
  });

  final List<ScheduledCommand> catalog;

  /// The models of the project's projectors, one per projector.
  final List<String> models;
  final ScheduledCommand? selected;

  /// The switch, held by the owner so it outlives the picker.
  final bool onlySupported;
  final ValueChanged<bool> onOnlySupported;
  final ValueChanged<ScheduledCommand> onPick;
  final VoidCallback onCommandString;
  final VoidCallback onClose;

  /// Told the lit tile each time it is in view in the picker's own list, for
  /// the scroll view the picker stands in.
  final ValueChanged<BuildContext>? onLit;

  @override
  State<CommandPicker> createState() => _CommandPickerState();
}

class _CommandPickerState extends State<CommandPicker> {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _tileKeys = <ScheduledCommand, GlobalKey>{};
  late var _support = ScheduledCommandSupport(widget.models);
  CommandCategory? _category;

  /// The lit command: where the arrows went, the task's command on opening,
  /// or what was lit when the projectors changed. Null while it is the best
  /// match.
  ScheduledCommand? _highlight;

  /// The arrows went to the tiles since the list was last searched.
  bool _inTiles = false;

  @override
  void initState() {
    super.initState();
    // Not autofocus, which leaves the focus on the command field when the
    // picker was opened from there with the keyboard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
    if (_list.shown.contains(widget.selected)) {
      _highlight = widget.selected;
    }
    _revealLit();
  }

  @override
  void didUpdateWidget(CommandPicker old) {
    super.didUpdateWidget(old);
    if (listEquals(old.models, widget.models) &&
        listEquals(old.catalog, widget.catalog)) {
      return;
    }
    // The light stays with its command, wherever that stands now: Enter must
    // not pick another one because a projector came or went.
    final before = _listOf(old).shown;
    final lit = before.isEmpty ? null : before[_lit(before)];
    _support = ScheduledCommandSupport(widget.models);
    final stays = _list.shown.contains(lit);
    _highlight = stays ? lit : null;
    _inTiles = _inTiles && stays;
    _revealLit();
  }

  @override
  void dispose() {
    _query.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  CommandPickerList get _list => _listOf(widget);

  CommandPickerList _listOf(CommandPicker picker) => commandPickerList(
    picker.catalog,
    _query.text,
    category: _category,
    hides: picker.onlySupported ? _support.hides : null,
  );

  /// The tile Enter picks.
  int _lit(List<ScheduledCommand> shown) {
    final highlight = _highlight;
    final at = highlight == null ? -1 : shown.indexOf(highlight);
    return at >= 0 ? at : bestMatchIndex(shown, _query.text);
  }

  BuildContext? _litTile() {
    final shown = _list.shown;
    if (shown.isEmpty) return null;
    final tile = _tileKeys[shown[_lit(shown)]]?.currentContext;
    return tile != null && tile.mounted ? tile : null;
  }

  /// Another list: from its top, or as far down as its best match needs.
  void _listChanged() {
    _highlight = null;
    _inTiles = false;
    _revealLit(fromTop: true);
  }

  void _setCategory(CommandCategory? category) => setState(() {
    _category = category;
    _listChanged();
  });

  void _setOnlySupported(bool value) {
    setState(_listChanged);
    widget.onOnlySupported(value);
  }

  void _showAll() {
    // The button goes with the message.
    swallowHeldAnswerKeys();
    _searchFocus.requestFocus();
    _setOnlySupported(false);
  }

  /// Brings the lit tile clear of the list's fades, in one jump: it is in
  /// view before the next key, and stands where [CommandPicker.onLit] finds
  /// it.
  void _revealLit({bool fromTop = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (fromTop) _scroll.jumpTo(0);
      final tile = _litTile();
      if (tile == null) return;
      scrollClearOfFade(tile, margin: ScrollFade.defaultExtent + 2);
      widget.onLit?.call(tile);
    });
  }

  /// The tiles as they stand: rows of [_columns], a new one for every
  /// category.
  List<List<int>> _rows(List<ScheduledCommand> shown) {
    final rows = <List<int>>[];
    for (final (i, c) in shown.indexed) {
      if (i > 0 &&
          rows.last.length < _columns &&
          shown[i - 1].category == c.category) {
        rows.last.add(i);
      } else {
        rows.add([i]);
      }
    }
    return rows;
  }

  int _moved(List<ScheduledCommand> shown, {int across = 0, int down = 0}) {
    final lit = _lit(shown);
    if (across != 0) return (lit + across).clamp(0, shown.length - 1);
    final rows = _rows(shown);
    final row = rows.indexWhere((r) => r.contains(lit));
    final column = rows[row].indexOf(lit);
    final next = rows[(row + down).clamp(0, rows.length - 1)];
    return next[column.clamp(0, next.length - 1)];
  }

  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final shown = _list.shown;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // Not a repeat: the Enter that opened the picker is still down.
      if (event is KeyDownEvent && shown.isNotEmpty) {
        widget.onPick(shown[_lit(shown)]);
      }
      return KeyEventResult.handled;
    }
    final (across, down) = switch (key) {
      LogicalKeyboardKey.arrowRight => (1, 0),
      LogicalKeyboardKey.arrowLeft => (-1, 0),
      LogicalKeyboardKey.arrowDown => (0, 1),
      LogicalKeyboardKey.arrowUp => (0, -1),
      _ => (0, 0),
    };
    // Left and right stay with the text while there's text to move in, until
    // up or down went to the tiles.
    if ((across == 0 && down == 0) ||
        shown.isEmpty ||
        (across != 0 && _query.text.isNotEmpty && !_inTiles)) {
      return KeyEventResult.ignored;
    }
    setState(() {
      _highlight = shown[_moved(shown, across: across, down: down)];
      _inTiles = true;
    });
    _revealLit();
    return KeyEventResult.handled;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) widget.onClose();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final surfaces = DialogSurfaces.of(context);
    final divider = Divider(
      height: 1,
      color: cs.outlineVariant.withValues(alpha: 0.6),
    );
    final list = _list;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      // A click anywhere in the picker leaves the focus in the search.
      child: TextFieldTapRegion(
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: surfaces.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < _compactBelow;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _search(context),
                  divider,
                  SizedBox(
                    height: _bodyHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CommandPickerRail(
                          counts: list.counts,
                          selected: _category,
                          onSelect: _setCategory,
                          compact: compact,
                        ),
                        VerticalDivider(
                          width: 1,
                          color: cs.outlineVariant.withValues(alpha: 0.6),
                        ),
                        Expanded(
                          child: list.shown.isEmpty
                              ? _empty(context, list.hidden)
                              : _grid(list.shown),
                        ),
                      ],
                    ),
                  ),
                  divider,
                  _Footer(
                    compact: compact,
                    onlySupported: widget.onlySupported,
                    onOnlySupported: _setOnlySupported,
                    onCommandString: widget.onCommandString,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Narrower than this, the rail shows icons and counts, so two columns of
  /// tiles keep room for their names.
  static const double _compactBelow = 500;

  Widget _search(BuildContext context) => Padding(
    padding: const EdgeInsets.all(10),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onSearchKey,
      child: TextField(
        key: const ValueKey('command-search'),
        controller: _query,
        focusNode: _searchFocus,
        style: plainFieldStyle,
        decoration: dialogFieldDecoration(
          context,
          hintText: 'Search commands',
          prefixIcon: Icons.search,
          pill: true,
          // 4 px, so the clear button's centre is as far from the pill's end
          // as in the other search fields. Its slot is kept while empty, so
          // the field's text room doesn't change when typing starts.
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: SizedBox.square(
              dimension: FieldSlotButton.slot,
              child: _query.text.isEmpty
                  ? null
                  : FieldSlotButton.clearSearch(
                      onPressed: () {
                        _query.clear();
                        _searchFocus.requestFocus();
                        setState(_listChanged);
                      },
                    ),
            ),
          ),
        ),
        onChanged: (_) => setState(_listChanged),
      ),
    ),
  );

  Widget _empty(BuildContext context, int hidden) {
    final t = AppText.of(context);
    final searching = _query.text.trim().isNotEmpty;
    final lines = [
      if (searching)
        'No commands match'
      else if (hidden == 0)
        'No custom commands in this project',
      if (hidden > 0)
        '$hidden hidden: no projector in this project supports them',
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (final line in lines)
              Text(line, textAlign: TextAlign.center, style: t.description),
            if (hidden > 0)
              RingFocus(
                radius: RingFocus.buttonRadius,
                child: TextButton(
                  key: const ValueKey('command-show-all'),
                  style: RingFocus.style(),
                  onPressed: _showAll,
                  child: const Text('Show all'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<ScheduledCommand> shown) => LayoutBuilder(
    builder: (context, box) {
      // A group of four rows, as Shutter's, fits the list without scrolling.
      const pad = EdgeInsets.fromLTRB(10, 4, 11, 8);
      final tileWidth =
          (box.maxWidth - pad.horizontal - (_columns - 1) * _gap) / _columns;
      final lit = shown[_lit(shown)];

      Widget tiles(Iterable<ScheduledCommand> commands) => Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final c in commands)
            SizedBox(
              key: _tileKeys.putIfAbsent(c, GlobalKey.new),
              width: tileWidth,
              child: _CommandTile(
                command: c,
                width: tileWidth,
                marked: !widget.onlySupported && _support.marks(c),
                selected: c == widget.selected,
                highlighted: c == lit,
                onTap: () => widget.onPick(c),
              ),
            ),
        ],
      );

      return AppScrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: ScrollFade(
          child: FocusClearOfFade(
            child: SingleChildScrollView(
              controller: _scroll,
              padding: pad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _category != null
                    ? [const SizedBox(height: 8), tiles(shown)]
                    : [
                        for (final cat in CommandCategory.values)
                          if (shown.any((c) => c.category == cat)) ...[
                            _GroupHeader(label: cat.label),
                            tiles(shown.where((c) => c.category == cat)),
                          ],
                      ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The way out to a typed command string and the support switch, in one row
/// while both fit, else each on its own.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.compact,
    required this.onlySupported,
    required this.onOnlySupported,
    required this.onCommandString,
  });

  final bool compact;
  final bool onlySupported;
  final ValueChanged<bool> onOnlySupported;
  final VoidCallback onCommandString;

  static const double _rowHeight = 44;
  static const _padding = EdgeInsets.only(left: 6, right: 12);
  static const _commandString = 'Enter a command string';

  /// The button's padding on both sides, the gaps and the switch.
  static const double _fixedWidth = 24 + 8 + 8 + 39;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final button = Align(
      alignment: Alignment.centerLeft,
      child: RingFocus(
        radius: RingFocus.buttonRadius,
        child: TextButton(
          style: RingFocus.style(),
          onPressed: onCommandString,
          child: const Text(
            _commandString,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );

    Widget support({required bool short}) => Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: CustomTooltip(
            message: LibraryListHeader.fullLabel,
            enabled: short,
            child: Text(
              short
                  ? LibraryListHeader.shortLabel
                  : LibraryListHeader.fullLabel,
              key: const ValueKey('command-support-label'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.description,
            ),
          ),
        ),
        const SizedBox(width: 8),
        AppSwitch(
          switchKey: const ValueKey('command-support-switch'),
          semanticLabel: LibraryListHeader.fullLabel,
          value: onlySupported,
          onChanged: onOnlySupported,
          // The board's 39 x 24 track, as in the Command Library.
          fitHeight: 30,
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth - _padding.horizontal;
        final label = ambientTextWidth(
          context,
          LibraryListHeader.fullLabel,
          t.description,
        );
        final command = ambientTextWidth(
          context,
          _commandString,
          Theme.of(context).textTheme.labelLarge ?? t.body,
        );
        if (!compact && command + label + _fixedWidth <= room) {
          return Padding(
            padding: _padding,
            child: SizedBox(
              height: _rowHeight,
              child: Row(
                children: [
                  button,
                  const SizedBox(width: 8),
                  Expanded(child: support(short: false)),
                ],
              ),
            ),
          );
        }
        return Padding(
          padding: _padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: _rowHeight, child: button),
              SizedBox(
                height: _rowHeight,
                child: support(short: label + 8 + 39 > room),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth - _gap),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.caption.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: _gap),
            Expanded(
              child: Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The control bar's icon for a Power or Shutter command, in its status
/// colour: green for what turns the picture on, red for what turns it off.
(IconData, Color)? _tileIcon(BuildContext context, ScheduledCommand c) {
  final on = AppStatusColors.of(context).success;
  final off = Theme.of(context).colorScheme.error;
  return switch (c.command) {
    'PON' => (Icons.power_settings_new, on),
    'POF' => (Icons.bedtime_outlined, off),
    'OSH:0' => (Icons.visibility_outlined, on),
    'OSH:1' => (Icons.visibility_off_outlined, off),
    _ => null,
  };
}

/// A command by name (Power and Shutter by the control bar's icon and
/// word). The current one has a primary border and a check; the
/// keyboard's position (and the mouse) a soft fill. A name that is cut says
/// itself in a tooltip.
class _CommandTile extends StatefulWidget {
  const _CommandTile({
    required this.command,
    required this.width,
    required this.marked,
    required this.selected,
    required this.highlighted,
    required this.onTap,
  });

  final ScheduledCommand command;
  final double width;

  /// No projector of the project takes the command: the amber mark.
  final bool marked;
  final bool selected;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  State<_CommandTile> createState() => _CommandTileState();
}

class _CommandTileState extends State<_CommandTile> {
  static const _padding = EdgeInsets.only(left: 8, right: 7);
  static const double _iconSize = 18;
  static const double _iconGap = 8;
  static const double _markSize = 14;
  static const double _checkSize = 18;
  static const double _endGap = 6;
  static const _unsupported = 'No projector in this project supports it';

  bool _hover = false;

  /// Where the mouse went down on the tile, for the second click of a double
  /// click: the picker closes under it.
  Offset? _pressedAt;

  void _tap() {
    final at = _pressedAt;
    if (at != null) absorbSecondClick(context, at);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final surfaces = DialogSurfaces.of(context);
    final lit = _hover || widget.highlighted;
    final radius = BorderRadius.circular(10);
    final fill = widget.selected
        ? Color.alphaBlend(cs.primary.withValues(alpha: 0.08), surfaces.field)
        : lit
        ? surfaces.soft
        : surfaces.field;
    final icon = _tileIcon(context, widget.command);
    final label = widget.command.tileLabel;
    final style = t.body.copyWith(fontWeight: FontWeight.w600);
    final room =
        widget.width -
        _padding.horizontal -
        (icon == null ? 0 : _iconSize + _iconGap) -
        (widget.marked ? _markSize + _endGap : 0) -
        (widget.selected ? _checkSize + _endGap : 0);
    final cut = ambientTextWidth(context, label, style) > room;
    return CustomTooltip(
      message: cut ? label : _unsupported,
      detail: cut && widget.marked ? _unsupported : null,
      enabled: cut || widget.marked,
      child: Semantics(
        button: true,
        selected: widget.selected,
        hint: widget.marked ? _unsupported : null,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Material(
            color: fill,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              canRequestFocus: false,
              onTapDown: (d) => _pressedAt = d.globalPosition,
              onTap: _tap,
              child: Container(
                height: _tileHeight,
                padding: _padding,
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: widget.selected
                        ? cs.primary
                        : lit
                        ? cs.outline
                        : cs.outlineVariant,
                    width: widget.selected ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon.$1, size: _iconSize, color: icon.$2),
                      const SizedBox(width: _iconGap),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    if (widget.marked) ...[
                      const SizedBox(width: _endGap),
                      Icon(
                        Icons.warning_amber_rounded,
                        size: _markSize,
                        color: AppStatusColors.of(context).warning,
                      ),
                    ],
                    if (widget.selected) ...[
                      const SizedBox(width: _endGap),
                      Container(
                        width: _checkSize,
                        height: _checkSize,
                        decoration: BoxDecoration(
                          color: cs.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.check, size: 14, color: cs.onPrimary),
                      ),
                    ],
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
