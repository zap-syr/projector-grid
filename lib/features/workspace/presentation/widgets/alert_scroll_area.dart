import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'alert_row.dart';
import 'common/focus_clear_of_fade.dart';
import 'common/focus_ring.dart';
import 'network_setup/activation_key_guard.dart';

/// A panel row of known height, so the area can tell how many are hidden. The
/// key, one per entry of a list, keeps the row's focus with it while the rows
/// around it come and go.
typedef AlertScrollEntry = ({
  Key key,
  Widget child,
  double height,
  bool counts,
});

/// The alert panels' list: scrolls past [maxHeight] or past the height its
/// parent leaves it (put it in a `Flexible`), fades the edge where rows are
/// hidden, and says how many rows are below the fold.
class AlertScrollArea extends StatefulWidget {
  const AlertScrollArea({
    super.key,
    required this.entries,
    required this.maxHeight,
    this.gap = 3,
  });

  /// [AlertScrollEntry.counts] marks what "N more below" counts: alert rows
  /// and lines, not section headers.
  final List<AlertScrollEntry> entries;
  final double maxHeight;
  final double gap;

  @override
  State<AlertScrollArea> createState() => _AlertScrollAreaState();
}

class _AlertScrollAreaState extends State<AlertScrollArea> {
  final _controller = ScrollController();
  final _list = FocusNode(
    debugLabel: 'alert list',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    FocusManager.instance.addListener(_onFocusMoved);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusMoved);
    _list.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The key of the entry with the focus in it.
  Key? _focusedKey;

  /// The rows changed since the last layout.
  bool _changed = false;

  /// The part of the list on screen: where it starts and how tall it is.
  ({double offset, double height}) _shown = (offset: 0, height: 0);

  /// A key that found its row out of sight, until it is let go.
  LogicalKeyboardKey? _swallowed;

  @override
  void didUpdateWidget(AlertScrollArea old) {
    super.didUpdateWidget(old);
    final same =
        old.gap == widget.gap &&
        listEquals(
          [for (final e in old.entries) (e.key, e.height)],
          [for (final e in widget.entries) (e.key, e.height)],
        );
    if (same) return;
    _changed = true;
    _keepFocusClear();
  }

  /// Read here and not while the rows change: the row with the focus may be on
  /// its way out of the tree then.
  void _onFocusMoved() {
    _focusedKey = null;
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null || !_list.hasFocus) return;
    final keys = {for (final e in widget.entries) e.key};
    context.visitAncestorElements((e) {
      if (keys.contains(e.widget.key)) _focusedKey = e.widget.key;
      return _focusedKey == null && e.widget is! AlertScrollArea;
    });
  }

  /// The entry with the focus in it.
  int? get _focused {
    if (_focusedKey == null || !_controller.hasClients) return null;
    final i = widget.entries.indexWhere((e) => e.key == _focusedKey);
    return i < 0 ? null : i;
  }

  double _topOf(int index) {
    var top = 0.0;
    for (final e in widget.entries.take(index)) {
      top += e.height + widget.gap;
    }
    return top;
  }

  /// Whether the button of the entry at [index] is on screen, [margin] px
  /// clear of both edges where the list goes on past them.
  bool _inSight(int index, {double margin = 0}) {
    final height = widget.entries[index].height;
    final top = _topOf(index) + (height - AcknowledgeButton.size) / 2;
    final bottom = top + AcknowledgeButton.size;
    final end = _shown.offset + _shown.height;
    return top >= _shown.offset + (_shown.offset > 0 ? margin : 0) &&
        bottom <= end - (end < _contentHeight ? margin : 0);
  }

  /// The scroll offset nearest to the one shown with the entry at [index]
  /// wholly in view and clear of the fades. From the entries' heights: a row
  /// that moved far is not laid out and has no place of its own.
  double _offsetFor(int index) {
    final top = _topOf(index) - _focusMargin;
    final bottom = _topOf(index) + widget.entries[index].height + _focusMargin;
    final offset = _shown.offset > top
        ? top
        : max(_shown.offset, bottom - _shown.height);
    return offset.clamp(0.0, max(0.0, _contentHeight - _shown.height));
  }

  /// A key must not press a row nobody sees (scrolled away with the wheel, or
  /// moved while the mouse was in use): the first one only brings it back.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent ||
        !ActivationKeyGuard.activationKeys.contains(key)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent && key == _swallowed) {
      return KeyEventResult.handled;
    }
    _swallowed = null;
    final index = _focused;
    if (index == null || _inSight(index)) return KeyEventResult.ignored;
    _swallowed = key;
    _controller.jumpTo(_offsetFor(index));
    return KeyEventResult.handled;
  }

  /// The rows changed around a focused one (a fold opened or closed, alerts
  /// came or went): scroll it clear of the fades again, once, after the new
  /// layout. A focus change alone triggers that scroll, so a row that keeps
  /// focus through the change would otherwise stay where the fade is. Nothing
  /// moves when it is already clear, and only keyboard focus scrolls.
  void _keepFocusClear() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || !FocusRing.keyboardDriven) {
        return;
      }
      // A scroll still under way would take the row out of sight again.
      if (_focused != null && _controller.position.isScrollingNotifier.value) {
        _controller.jumpTo(_controller.offset);
      }
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused == null ||
          Scrollable.maybeOf(focused)?.position != _controller.position) {
        return;
      }
      scrollClearOfFade(focused, margin: _focusMargin);
    });
  }

  static double _heightOf(List<AlertScrollEntry> entries, double gap) {
    if (entries.isEmpty) return 0;
    return entries.fold<double>(0, (sum, e) => sum + e.height) +
        gap * (entries.length - 1);
  }

  double get _contentHeight => _heightOf(widget.entries, widget.gap);

  /// Rows whose top is below the visible bottom edge.
  int _hiddenBelow() {
    final bottom = _shown.offset + _shown.height - 8;
    var top = 0.0;
    var hidden = 0;
    for (final e in widget.entries) {
      if (top > bottom && e.counts) hidden++;
      top += e.height + widget.gap;
    }
    return hidden;
  }

  /// Room the "N more below" line takes under the list.
  static const double _moreLine = 18;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final limit = constraints.maxHeight < widget.maxHeight
          ? constraints.maxHeight
          : widget.maxHeight;
      final content = _contentHeight;
      // When it scrolls, the line below needs its room inside the limit.
      final viewport = content <= limit
          ? content
          : (limit - _moreLine).clamp(0.0, limit);
      return _build(context, content, viewport, constraints.maxWidth);
    },
  );

  /// The room a row's focus ring needs past the row: 2 px gap and 2 px stroke.
  static const double _ringRoom = 4;

  static const double _fadeTop = 28;
  static const double _fadeBottom = 36;

  /// What a focused row keeps free from the list's edges: the bottom fade,
  /// the ring and 4 px of air.
  static const double _focusMargin = _fadeBottom + _ringRoom + 4;

  Widget _build(
    BuildContext context,
    double content,
    double viewport,
    double width,
  ) {
    double offset = (_controller.hasClients ? _controller.offset : 0.0).clamp(
      0.0,
      max(0.0, content - viewport),
    );
    _shown = (offset: offset, height: viewport);
    if (_changed && FocusRing.keyboardDriven) {
      final focused = _focused;
      if (focused != null && !_inSight(focused, margin: _focusMargin)) {
        // Before the list lays out, so no frame is without the row.
        offset = _offsetFor(focused);
        _controller.position.correctPixels(offset);
        _shown = (offset: offset, height: viewport);
      }
    }
    _changed = false;
    final fadeTop = offset > 2;
    final fadeBottom = offset + viewport < content - 2;
    final below = fadeBottom ? _hiddenBelow() : 0;
    final children = max(0, 2 * widget.entries.length - 1);

    // The painted area is [_ringRoom] bigger on every side than the list, so
    // a focused row's ring is not cut by the viewport. The scroll view keeps
    // the list's own box (its scroll extents and scrollbar are the list's) and
    // does not clip; a clip around the mask cuts the paint at the bigger box
    // (a mask alone does not clip what lies outside it, the rows the viewport
    // keeps built past its edges), and the mask is fully transparent in the
    // extra room on a side that fades. The extra room is paint only: the
    // list's own size, and what a pointer reaches, are unchanged.
    final list = SizedBox(
      height: viewport,
      child: OverflowBox(
        minWidth: width + 2 * _ringRoom,
        maxWidth: width + 2 * _ringRoom,
        minHeight: viewport + 2 * _ringRoom,
        maxHeight: viewport + 2 * _ringRoom,
        child: ClipRect(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => alertListFade(
              height: rect.height,
              fadeTop: fadeTop,
              fadeBottom: fadeBottom,
            ).createShader(rect),
            child: Padding(
              padding: const EdgeInsets.all(_ringRoom),
              child: _AlertFocusClear(
                child: Focus(
                  focusNode: _list,
                  onKeyEvent: _onKey,
                  // `ListView.separated` (the odd children are the gaps) with
                  // known extents: they keep every scroll offset exact, also
                  // past the rows that are built.
                  child: ListView.custom(
                    controller: _controller,
                    clipBehavior: Clip.none,
                    padding: EdgeInsets.zero,
                    semanticChildCount: widget.entries.length,
                    itemExtentBuilder: (i, _) => i >= children
                        ? null
                        : i.isOdd
                        ? widget.gap
                        : widget.entries[i ~/ 2].height,
                    childrenDelegate: SliverChildBuilderDelegate(
                      (_, i) => i.isOdd
                          ? const SizedBox()
                          : _TabWhileLaidOut(
                              key: widget.entries[i ~/ 2].key,
                              child: widget.entries[i ~/ 2].child,
                            ),
                      childCount: children,
                      semanticIndexCallback: (_, i) => i.isOdd ? null : i ~/ 2,
                      // A row that moves to another index is found by its key,
                      // or the list would build it anew there and drop its
                      // focus.
                      findChildIndexCallback: (key) {
                        final i = widget.entries.indexWhere(
                          (e) => e.key == key,
                        );
                        return i < 0 ? null : i * 2;
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        list,
        // Kept, empty, at the end of the list too, so the panel's height
        // doesn't change while scrolling.
        if (content > viewport)
          SizedBox(
            height: _moreLine,
            child: Center(
              child: Text(
                below > 0 ? '$below more below' : '',
                style: AppText.of(context).caption.copyWith(height: 1.2),
              ),
            ),
          ),
      ],
    );
  }
}

/// The mask over the list and the room a focused row's ring needs around it,
/// [height] tall (the list's own height plus the room twice): fully opaque
/// inside, fading to nothing at the list's own top edge ([fadeTop]) and bottom
/// edge ([fadeBottom]), and fully transparent in the room past an edge that
/// fades. A side that does not fade stays opaque to the end of the room, so a
/// ring at the list's first or last row shows whole.
LinearGradient alertListFade({
  required double height,
  required bool fadeTop,
  required bool fadeBottom,
}) {
  const room = _AlertScrollAreaState._ringRoom;
  double at(double from) => (from / height).clamp(0, 0.5);
  final top = fadeTop ? Colors.transparent : Colors.black;
  final bottom = fadeBottom ? Colors.transparent : Colors.black;
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [top, top, Colors.black, Colors.black, bottom, bottom],
    stops: [
      0,
      at(room),
      at(room + _AlertScrollAreaState._fadeTop),
      1 - at(room + _AlertScrollAreaState._fadeBottom),
      1 - at(room),
      1,
    ],
  );
}

/// A row that Tab reaches only while the list lays it out. A row far outside
/// stays built while it has the focus and until its highlight has faded, but
/// has no place then: Flutter's scroll to it on Tab would throw.
class _TabWhileLaidOut extends StatefulWidget {
  const _TabWhileLaidOut({super.key, required this.child});

  final Widget child;

  @override
  State<_TabWhileLaidOut> createState() => _TabWhileLaidOutState();
}

class _TabWhileLaidOutState extends State<_TabWhileLaidOut> {
  final _node = _LaidOutNode();

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, includeSemantics: false, child: widget.child);
}

/// Asks the list itself each time, so it is right between two frames too.
class _LaidOutNode extends FocusNode {
  _LaidOutNode()
    : super(
        debugLabel: 'alert list row',
        canRequestFocus: false,
        skipTraversal: true,
      );

  @override
  bool get descendantsAreTraversable {
    var object = context?.findRenderObject();
    while (object != null) {
      if (object.parentData case final KeepAliveParentDataMixin data) {
        return !data.keptAlive;
      }
      object = object.parent;
    }
    return true;
  }
}

/// [FocusClearOfFade] for the list: a focused row is scrolled clear of the
/// bottom fade and of its ring.
class _AlertFocusClear extends FocusClearOfFade {
  const _AlertFocusClear({required super.child});

  @override
  double get margin => _AlertScrollAreaState._focusMargin;
}
