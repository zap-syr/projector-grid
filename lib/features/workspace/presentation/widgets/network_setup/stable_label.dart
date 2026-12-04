import 'package:material_ui/material_ui.dart';

/// A button label that keeps the width of [widest]: the widest label laid out
/// invisibly under the real one sets the width, so a label change never
/// resizes the button or moves what sits beside it.
class StableLabel extends StatelessWidget {
  const StableLabel(this.label, {super.key, required this.widest});

  final String label;
  final String widest;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text(widest),
        ),
        Text(label),
      ],
    );
  }
}
