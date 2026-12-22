import 'package:material_ui/material_ui.dart';

/// Whether the Panel tab is in Edit mode. The mode belongs to the control bar
/// (it is session state, never saved), and the cards and items below read it
/// from here instead of passing a flag through every constructor.
class PanelEditScope extends InheritedWidget {
  const PanelEditScope({
    super.key,
    required this.editing,
    required super.child,
  });

  final bool editing;

  /// True while the panel is being edited; false outside the bar too.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PanelEditScope>()?.editing ??
      false;

  @override
  bool updateShouldNotify(PanelEditScope old) => editing != old.editing;
}
