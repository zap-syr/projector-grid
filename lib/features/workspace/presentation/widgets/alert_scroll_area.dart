import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'common/focus_clear_of_fade.dart';
import 'common/focus_ring.dart';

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

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AlertScrollArea old) {
    super.didUpdateWidget(old);
    if (_heightOf(old.entries, old.gap) != _contentHeight) _keepFocusClear();
  }

  /// The list grew or shrank under a focused row (a fold opened or closed):
  /// scroll it clear of the fades again, once, after the new layout. A focus
  /// change alone triggers that scroll, so a row that keeps focus through the
  /// change would otherwise stay where the fade is. Nothing moves when it is
  /// already clear, and only keyboard focus scrolls.
  void _keepFocusClear() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || !FocusRing.keyboardDriven) {
        return;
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
  int _hiddenBelow(double viewport) {
    final offset = _controller.hasClients ? _controller.offset : 0.0;
    final bottom = offset + viewport - 8;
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
    final offset = _controller.hasClients ? _controller.offset : 0.0;
    final fadeTop = offset > 2;
    final fadeBottom = offset + viewport < content - 2;
    final below = fadeBottom ? _hiddenBelow(viewport) : 0;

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
                child: ListView.separated(
                  controller: _controller,
                  clipBehavior: Clip.none,
                  padding: EdgeInsets.zero,
                  itemCount: widget.entries.length,
                  separatorBuilder: (_, _) => SizedBox(height: widget.gap),
                  // A row that moves to another index is found by its key, or
                  // the list would build it anew there and drop its focus.
                  findItemIndexCallback: (key) {
                    final i = widget.entries.indexWhere((e) => e.key == key);
                    return i < 0 ? null : i;
                  },
                  itemBuilder: (_, i) => SizedBox(
                    key: widget.entries[i].key,
                    height: widget.entries[i].height,
                    child: widget.entries[i].child,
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

/// [FocusClearOfFade] for the list: a focused row is scrolled clear of the
/// bottom fade and of its ring.
class _AlertFocusClear extends FocusClearOfFade {
  const _AlertFocusClear({required super.child});

  @override
  double get margin => _AlertScrollAreaState._focusMargin;
}
