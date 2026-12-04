import 'package:material_ui/material_ui.dart';

/// Gives [child] the size of [widest], so a button whose label changes keeps
/// one rect in every state and its icon and word stay together in the middle
/// of it. The widest state is laid out invisibly and sets the size; [child]
/// is stretched over it, and a button centres its own content.
class StableSize extends StatelessWidget {
  const StableSize({super.key, required this.widest, required this.child});

  /// The widest state of [child], never shown or reached.
  final Widget widest;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: widest,
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}
