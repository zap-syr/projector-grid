import 'package:material_ui/material_ui.dart';

/// A popover that looks like the panel's menus and holds a form: the card icon
/// picker, an item's Options. It opens from [builder]'s button through
/// [controller], closes on Escape or a click outside, and gives the focus back
/// to the button when a key closed it.
class PanelPopover extends StatelessWidget {
  const PanelPopover({
    super.key,
    required this.controller,
    required this.width,
    required this.content,
    required this.builder,
    this.alignmentOffset = Offset.zero,
    this.onOpen,
    this.onClose,
  });

  final MenuController controller;

  /// The width of the form; the menu adds its own 12 px of padding.
  final double width;
  final Widget content;
  final Widget Function(BuildContext context, MenuController controller)
  builder;

  /// From the anchor's bottom left.
  final Offset alignmentOffset;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  /// The padding the form keeps from the popover's edge.
  static const double padding = 12;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: controller,
      alignmentOffset: alignmentOffset,
      onOpen: onOpen,
      onClose: onClose,
      style: const MenuStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.all(padding)),
      ),
      menuChildren: [SizedBox(width: width, child: content)],
      builder: (context, controller, _) => builder(context, controller),
    );
  }
}
