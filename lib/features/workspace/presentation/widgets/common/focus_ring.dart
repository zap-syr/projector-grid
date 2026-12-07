import 'package:material_ui/material_ui.dart';

/// A 2 px `primary` ring painted over [child], inside its rect, while
/// [focused] and the keyboard is what moves focus (no ring after a mouse
/// click). It only paints: nothing is laid out or resized, so a control can
/// wear it without moving.
///
/// [radius] is the child's corner radius; [inset] moves the ring in from the
/// edge (a tile whose own border is `primary` too needs it to stay visible).
/// Pair it with a control whose own focus fill is switched off, so the ring is
/// the one focus look.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.focused,
    required this.radius,
    required this.child,
    this.inset = 0,
  });

  static const double width = 2;

  final bool focused;
  final double radius;
  final double inset;
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    super.dispose();
  }

  // A key pressed while a click left the focus here must bring the ring in.
  void _onHighlightMode(FocusHighlightMode mode) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final show =
        widget.focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    // Always a CustomPaint, painting nothing without a ring: a wrapper that
    // comes and goes would rebuild the child and drop its focus.
    return CustomPaint(
      foregroundPainter: show
          ? _RingPainter(
              color: Theme.of(context).colorScheme.primary,
              radius: widget.radius,
              inset: widget.inset,
            )
          : null,
      child: widget.child,
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.color,
    required this.radius,
    required this.inset,
  });

  final Color color;
  final double radius;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    // The stroke is centred on the path: half a width in keeps all of it
    // inside the rect.
    final d = inset + FocusRing.width / 2;
    final rect = (Offset.zero & size).deflate(d);
    final r = (radius - d).clamp(0.0, double.infinity);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(r)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = FocusRing.width,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.radius != radius || old.inset != inset;
}
