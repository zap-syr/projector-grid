import 'package:material_ui/material_ui.dart';

/// A placeholder block shown where a value is still being read from the
/// projector, so a dialog opens at its final layout instead of a spinner.
/// All blocks under one [SkeletonPulse] breathe together.
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A pulsing bar that stands in for one line of text in [style]: the box is as
/// high as that line, the bar centred in it, so a card keeps its height when
/// the text arrives (a bar of its own height is shorter than a line).
class TextLineSkeleton extends StatelessWidget {
  const TextLineSkeleton({
    super.key,
    required this.style,
    this.width = 160,
    this.barHeight = 12,
  });

  final TextStyle style;
  final double width;
  final double barHeight;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.centerLeft,
    children: [
      // The line the text will take, laid out and not drawn.
      Visibility(
        visible: false,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: Text(' ', maxLines: 1, style: style),
      ),
      SkeletonPulse(
        child: Skeleton(width: width, height: barHeight),
      ),
    ],
  );
}

/// Pulses the opacity of its subtree (one animation for all [Skeleton]s in
/// it, not one per block).
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  late final _opacity = Tween(
    begin: 0.55,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}
