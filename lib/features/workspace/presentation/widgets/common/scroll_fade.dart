import 'package:material_ui/material_ui.dart';

/// Fades the top and bottom edges of a vertical scroll view while there is
/// more content past them, so a list that continues says so. Wrap the
/// scrollable directly: the fade follows its [ScrollNotification]s.
class ScrollFade extends StatefulWidget {
  const ScrollFade({
    super.key,
    required this.child,
    this.extent = defaultExtent,
    this.topSlack = 0,
    this.bottomSlack = 0,
    this.room = 0,
  });

  /// The fade's height unless a scroll view asks for another.
  static const double defaultExtent = 24;

  final Widget child;

  /// Room in px on every side of the scroll view for what a control in it
  /// paints past its box (a focus ring). The fade, the scroll extents and
  /// the scrollbar stay on the scroll view's own box: the room is paint
  /// only (it takes no layout and no pointer), fully transparent past an edge
  /// that fades, and cut off where it ends. The scroll view must not clip
  /// itself (`clipBehavior: Clip.none`) and needs bounded size from the
  /// parent. 0 adds nothing.
  final double room;

  /// Height of each fade.
  final double extent;

  /// How far the content may be scrolled before an edge fades: the scroll
  /// view's own padding on that side. Scrolling only empty padding out of
  /// view hides nothing, so it dims nothing.
  final double topSlack;
  final double bottomSlack;

  /// Each fade's share of a viewport [height]: [extent], but at most a sixth
  /// of the viewport, so a short list keeps rows that are not dimmed.
  @visibleForTesting
  static double fadeFraction(double extent, double height) =>
      (extent / (height == 0 ? 1.0 : height)).clamp(0.0, 1 / 6);

  @override
  State<ScrollFade> createState() => ScrollFadeState();
}

class ScrollFadeState extends State<ScrollFade> {
  bool _top = false;
  bool _bottom = false;

  /// Which edges are faded now, for tests.
  @visibleForTesting
  ({bool top, bool bottom}) get faded => (top: _top, bottom: _bottom);

  bool _onMetrics(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return false;
    final top = m.pixels > m.minScrollExtent + widget.topSlack + 0.5;
    final bottom = m.pixels < m.maxScrollExtent - widget.bottomSlack - 0.5;
    if (top != _top || bottom != _bottom) {
      setState(() {
        _top = top;
        _bottom = bottom;
      });
    }
    return false;
  }

  LinearGradient _gradient(double height) {
    final room = widget.room;
    // The fade is the scroll view's own, in the room's middle.
    final own = height - 2 * room;
    final f = ScrollFade.fadeFraction(widget.extent, own);
    final top = height == 0 ? 0.0 : room / height;
    final bottom = 1 - top;
    final fade = height == 0 ? f : f * own / height;
    // A side that fades is transparent in the room; one that does not stays
    // opaque to the end of the room, so a ring at the first or last row
    // shows whole.
    final edgeTop = _top ? Colors.transparent : Colors.black;
    final edgeBottom = _bottom ? Colors.transparent : Colors.black;
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        edgeTop,
        edgeTop,
        Colors.black,
        Colors.black,
        edgeBottom,
        edgeBottom,
      ],
      stops: [0, top, top + fade, bottom - fade, bottom, 1],
    );
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    Widget masked = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (rect) => _gradient(rect.height).createShader(rect),
      child: room == 0
          ? widget.child
          : Padding(padding: EdgeInsets.all(room), child: widget.child),
    );
    if (room > 0) {
      // A clip at the room's edge: the mask alone does not clip what lies
      // outside it (the rows a scroll view keeps built past its edges).
      masked = Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -room,
            top: -room,
            right: -room,
            bottom: -room,
            child: ClipRect(child: masked),
          ),
        ],
      );
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
        child: masked,
      ),
    );
  }
}
