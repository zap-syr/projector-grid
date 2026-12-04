import 'package:material_ui/material_ui.dart';

/// A button label that keeps the width of [widest]: the widest label laid out
/// invisibly under the real one sets the width, so a label change never
/// resizes the button or moves what sits beside it. The label starts at the
/// start of that width, so a short one stays next to the button's icon.
class StableLabel extends StatelessWidget {
  const StableLabel(this.label, {super.key, required this.widest});

  final String label;
  final String widest;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: AlignmentDirectional.centerStart,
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
