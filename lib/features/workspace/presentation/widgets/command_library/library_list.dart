import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/library_search.dart';
import '../../../domain/library_support.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/app_switch.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import '../common/scroll_fade.dart';
import 'library_scroll.dart';
import '../custom_tooltip.dart';

/// Where an add went, for the line a row shows after `Add to panel`.
class LibraryAdded {
  const LibraryAdded(this.entryId, this.label);

  final String entryId;

  /// `Show / Lens`.
  final String label;
}

/// The 44 px header over the list: the support switch, right aligned. It sits
/// on what it filters and keeps its place whatever the list holds.
class LibraryListHeader extends StatelessWidget {
  const LibraryListHeader({
    super.key,
    required this.onlySupported,
    required this.onChanged,
    this.compact = false,
  });

  static const String fullLabel = 'Show only commands my projectors support';

  /// The short label of a narrow dialog, the full sentence in its tooltip.
  static const String shortLabel = 'Only supported commands';

  final bool compact;

  static const double height = 44;

  final bool onlySupported;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: compact
                ? CustomTooltip(
                    message: fullLabel,
                    child: Text(
                      shortLabel,
                      key: const ValueKey('library-support-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.description,
                    ),
                  )
                : Text(
                    fullLabel,
                    key: const ValueKey('library-support-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.description,
                  ),
          ),
          const SizedBox(width: 10),
          AppSwitch(
            switchKey: const ValueKey('library-support-switch'),
            semanticLabel: fullLabel,
            value: onlySupported,
            onChanged: onChanged,
            // The Material track is 52 x 32 in a 40 px box: 30 scales it to
            // the board's 39 x 24 track.
            fitHeight: 30,
          ),
        ],
      ),
    );
  }
}

/// The entry list: rows of a fixed height, under category headers while a
/// search is on, ending in the `N hidden` line when the switch hides some.
/// The list itself is one Tab stop (the dialog's [listFocus]); the arrow
/// keys and Enter are the dialog's.
class LibraryList extends StatefulWidget {
  const LibraryList({
    super.key,
    required this.rows,
    required this.grouped,
    required this.searching,
    required this.onClearSearch,
    required this.words,
    required this.supportOf,
    required this.onPanel,
    required this.pickedId,
    required this.added,
    required this.hiddenCount,
    required this.emptyTitle,
    required this.listFocus,
    required this.onPick,
    required this.onShowAll,
  });

  final List<LibraryEntry> rows;

  /// The title of the empty state when the switch alone empties the list:
  /// `No supported commands in Lens`.
  final String emptyTitle;

  /// A search is on: the rows stand under their category's header.
  final bool grouped;

  /// A search is on: an empty list offers `Clear search`.
  final bool searching;
  final VoidCallback onClearSearch;

  /// The search words to mark in names and descriptions.
  final List<String> words;
  final LibrarySupport Function(LibraryEntry entry) supportOf;

  /// The entry ids the panel already shows.
  final Set<String> onPanel;
  final String? pickedId;
  final LibraryAdded? added;

  /// How many rows the switch leaves out of this list.
  final int hiddenCount;
  final FocusNode listFocus;
  final ValueChanged<LibraryEntry> onPick;
  final VoidCallback onShowAll;

  @override
  State<LibraryList> createState() => _LibraryListState();
}

class _LibraryListState extends State<LibraryList> {
  final _scroll = ScrollController();
  final _rowKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    // The dialog can open with a search.
    if (widget.searching) _revealPicked(jump: true);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LibraryList old) {
    super.didUpdateWidget(old);
    // Another search moves the rows round the picked one, too.
    final searched =
        widget.searching &&
        (!listEquals(widget.words, old.words) ||
            !listEquals(widget.rows, old.rows));
    if (searched || widget.pickedId != old.pickedId) {
      _revealPicked(jump: searched);
    }
  }

  /// Brings the picked row clear of the fades: with [jump] at once, so it is
  /// in view before the next key of a search.
  void _revealPicked({required bool jump}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _rowKeys[widget.pickedId]?.currentContext;
      if (row == null || !row.mounted) return;
      if (jump) {
        scrollClearOfFade(row, margin: ScrollFade.defaultExtent + 2);
      } else {
        revealClearOfFade(row, _scroll);
      }
    });
  }

  Widget _row(LibraryEntry e) => _LibraryRow(
    key: _rowKeys.putIfAbsent(e.id, GlobalKey.new),
    entry: e,
    words: widget.words,
    support: widget.supportOf(e),
    onPanel: widget.onPanel.contains(e.id),
    picked: e.id == widget.pickedId,
    addedTo: widget.added?.entryId == e.id ? widget.added!.label : null,
    listFocus: widget.listFocus,
    onTap: () {
      widget.listFocus.requestFocus();
      widget.onPick(e);
    },
  );

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    // No rows is the empty state: a search that finds nothing, or a category
    // the switch has emptied, each with the way back.
    final noMatch = widget.rows.isEmpty;
    if (noMatch) {
      children.add(
        _NoMatch(
          searching: widget.searching,
          emptyTitle: widget.emptyTitle,
          hiddenCount: widget.hiddenCount,
          onClearSearch: widget.onClearSearch,
          onShowAll: widget.onShowAll,
        ),
      );
    } else if (widget.grouped) {
      for (final (category, entries) in groupLibraryByCategory(widget.rows)) {
        children.add(_GroupHeader(label: category.label));
        children.addAll(entries.map(_row));
      }
    } else {
      children.addAll(widget.rows.map(_row));
    }
    if (widget.hiddenCount > 0 && !noMatch) {
      children.add(
        _HiddenLine(count: widget.hiddenCount, onShowAll: widget.onShowAll),
      );
    }
    // The thumb is there whenever the list overflows (nothing is drawn when
    // it does not).
    return AppScrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: ScrollFade(
        child: FocusClearOfFade(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(8),
            child: Focus(
              focusNode: widget.listFocus,
              // No rows, no stop: the Tab would land on an empty list. The
              // buttons inside (Show all, Clear search) keep their own.
              skipTraversal: widget.rows.isEmpty,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The list with no rows: the app's empty state (icon tile, a title, a line,
/// text buttons). A search that finds nothing offers `Clear search`; `Show
/// all` too when the switch is what hides the matches, or alone when it
/// empties a category with no search.
class _NoMatch extends StatelessWidget {
  const _NoMatch({
    required this.searching,
    required this.emptyTitle,
    required this.hiddenCount,
    required this.onClearSearch,
    required this.onShowAll,
  });

  final bool searching;
  final String emptyTitle;
  final int hiddenCount;
  final VoidCallback onClearSearch;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    Widget button(String key, String label, VoidCallback onPressed) =>
        RingFocus(
          radius: RingFocus.buttonRadius,
          child: TextButton(
            key: ValueKey(key),
            style: RingFocus.style(),
            onPressed: onPressed,
            child: Text(label),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 56, bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DialogIconTile(Icons.search_off, size: 48),
          const SizedBox(height: 14),
          Text(
            searching ? 'No commands match' : emptyTitle,
            key: const ValueKey('library-empty'),
            style: t.cardTitle,
          ),
          if (hiddenCount > 0) ...[
            const SizedBox(height: 6),
            Text(
              '$hiddenCount hidden: no projector in this project supports '
              'them',
              textAlign: TextAlign.center,
              style: t.description,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (searching)
                button('library-clear-search', 'Clear search', onClearSearch),
              if (hiddenCount > 0)
                button('library-show-all', 'Show all', onShowAll),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppText.of(context).label,
      ),
    );
  }
}

/// `2 hidden: no projector in this project supports them` and the way back.
class _HiddenLine extends StatelessWidget {
  const _HiddenLine({required this.count, required this.onShowAll});

  final int count;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, size: 16, color: t.tertiary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '$count hidden: no projector in this project supports them',
                key: const ValueKey('library-hidden-line'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.description.copyWith(color: t.tertiary),
              ),
            ),
            const SizedBox(width: 6),
            RingFocus(
              radius: RingFocus.buttonRadius,
              child: TextButton(
                key: const ValueKey('library-show-all'),
                style: RingFocus.style(),
                onPressed: onShowAll,
                child: const Text('Show all'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row: name, kind, a warning mark for a dangerous entry, the second line
/// (the description, or `Added to Show / Lens` right after an add), a green
/// check when the panel has the entry and the badge against the project.
class _LibraryRow extends StatefulWidget {
  const _LibraryRow({
    super.key,
    required this.entry,
    required this.words,
    required this.support,
    required this.onPanel,
    required this.picked,
    required this.addedTo,
    required this.listFocus,
    required this.onTap,
  });

  /// The height every row has, so a long description or a state never moves
  /// the rows below.
  static const double height = 58;
  static const double radius = 8;

  final LibraryEntry entry;
  final List<String> words;
  final LibrarySupport support;
  final bool onPanel;
  final bool picked;
  final String? addedTo;
  final FocusNode listFocus;
  final VoidCallback onTap;

  @override
  State<_LibraryRow> createState() => _LibraryRowState();
}

class _LibraryRowState extends State<_LibraryRow> {
  var _hover = false;

  /// The name or description with the search words marked.
  TextSpan _marked(String text, TextStyle style, Color mark) {
    final ranges = libraryMatchRanges(text, widget.words);
    if (ranges.isEmpty) return TextSpan(text: text, style: style);
    final spans = <InlineSpan>[];
    var from = 0;
    for (final (start, end) in ranges) {
      if (start > from) spans.add(TextSpan(text: text.substring(from, start)));
      // A rounded mark, 3 px, with 1 px either side: a text background would
      // fill the whole line height with square corners.
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: mark,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(text.substring(start, end), style: style),
          ),
        ),
      );
      from = end;
    }
    if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final status = AppStatusColors.of(context);
    final e = widget.entry;
    final radius = BorderRadius.circular(_LibraryRow.radius);
    // The board's own steps per theme: a light surface needs less tint.
    final dark = cs.brightness == Brightness.dark;
    final mark = cs.primary.withValues(alpha: dark ? 0.22 : 0.18);
    final fill = widget.picked
        ? cs.primary.withValues(alpha: dark ? 0.12 : 0.08)
        : _hover
        ? cs.onSurface.withValues(alpha: 0.08)
        : Colors.transparent;
    // Nothing is known about a string the user types: no badge for it.
    final badge = isRawCommandEntry(e) ? null : widget.support.badge;
    final kind = libraryKindLabel(e);
    final nameStyle = t.body.copyWith(
      fontWeight: FontWeight.w600,
      height: 20 / 14,
    );
    final secondLine = widget.addedTo != null
        ? Row(
            children: [
              Icon(Icons.check_circle_outline, size: 14, color: status.success),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Added to ${widget.addedTo}',
                  key: ValueKey('library-added-${e.id}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.description.copyWith(
                    color: status.success,
                    height: 18 / 12.5,
                  ),
                ),
              ),
            ],
          )
        : Text.rich(
            _marked(
              e.description,
              t.description.copyWith(height: 18 / 12.5),
              mark,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    return Semantics(
      button: true,
      selected: widget.picked,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: FocusRing(
          // The list is one Tab stop: its ring is on the picked row.
          // Only while the list itself has the focus: not with a button of
          // the list (Show all, Clear search) focused, which has its own ring.
          focused: widget.picked && widget.listFocus.hasPrimaryFocus,
          radius: _LibraryRow.radius,
          distance: 1,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Container(
              key: ValueKey('library-row-${e.id}'),
              height: _LibraryRow.height,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: radius,
                // Always 1 px, transparent when not picked: the rows keep
                // their size.
                border: Border.all(
                  color: widget.picked
                      ? cs.primary.withValues(alpha: 0.45)
                      : Colors.transparent,
                ),
              ),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Each line has its own height, so a mark never makes
                        // one taller and the rows keep their size.
                        SizedBox(
                          height: 20,
                          // One line of text: the name, the warning mark and the
                          // kind, so when the row is narrow it is the kind
                          // that is cut first and the name stays.
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text.rich(
                              TextSpan(
                                style: nameStyle,
                                children: [
                                  _marked(e.name, nameStyle, mark),
                                  if (e.dangerous)
                                    WidgetSpan(
                                      alignment: PlaceholderAlignment.middle,
                                      child: Padding(
                                        padding: const EdgeInsets.only(left: 6),
                                        child: CustomTooltip(
                                          message: 'Asks before sending',
                                          child: Icon(
                                            Icons.warning_amber_rounded,
                                            key: ValueKey(
                                              'library-danger-${e.id}',
                                            ),
                                            size: 14,
                                            color: status.warning,
                                          ),
                                        ),
                                      ),
                                    ),
                                  const WidgetSpan(child: SizedBox(width: 8)),
                                  TextSpan(
                                    text: kind,
                                    style: t.caption.copyWith(height: 1),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        SizedBox(height: 18, child: secondLine),
                      ],
                    ),
                  ),
                  if (widget.onPanel)
                    CustomTooltip(
                      message: 'On the panel',
                      child: Icon(
                        Icons.check_circle_outline,
                        key: ValueKey('library-on-panel-${e.id}'),
                        size: 18,
                        color: status.success,
                      ),
                    ),
                  if (badge != null)
                    Container(
                      key: ValueKey('library-badge-${e.id}'),
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        badge,
                        style: t.caption.copyWith(
                          fontWeight: FontWeight.w600,
                          color: t.secondary,
                        ),
                      ),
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
