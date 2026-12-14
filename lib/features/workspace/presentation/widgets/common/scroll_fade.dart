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
  });

  /// The fade's height unless a scroll view asks for another.
  static const double defaultExtent = 24;

  final Widget child;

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

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) {
            final f = ScrollFade.fadeFraction(widget.extent, rect.height);
            return LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                _top ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                _bottom ? Colors.transparent : Colors.black,
              ],
              stops: [0, f, 1 - f, 1],
            ).createShader(rect);
          },
          child: widget.child,
        ),
      ),
    );
  }
}
