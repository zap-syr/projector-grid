import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/arrange_rules.dart';
import '../../providers/arrange_availability_provider.dart';
import '../../providers/selection_provider.dart';
import '../../providers/workspace_provider.dart';
import '../custom_tooltip.dart';
import 'arrange_grid_dialog.dart';

/// The icon of [command] in the Windows menu and the card menu.
IconData arrangeIcon(ArrangeCommand command) => switch (command) {
  ArrangeCommand.alignLeft => Icons.align_horizontal_left,
  ArrangeCommand.alignHorizontalCenters => Icons.align_horizontal_center,
  ArrangeCommand.alignRight => Icons.align_horizontal_right,
  ArrangeCommand.alignTop => Icons.align_vertical_top,
  ArrangeCommand.alignVerticalCenters => Icons.align_vertical_center,
  ArrangeCommand.alignBottom => Icons.align_vertical_bottom,
  ArrangeCommand.distributeHorizontally => Icons.horizontal_distribute,
  ArrangeCommand.distributeVertically => Icons.vertical_distribute,
  ArrangeCommand.arrangeInGrid => Icons.grid_view,
};

/// Runs [command] on the selected projectors: the Align and Distribute
/// commands at once, one undo step each, Arrange in Grid by opening its
/// dialog. Does nothing when the command is not available now, so a menu
/// that was built a moment ago cannot act on a state it no longer matches.
void runArrangeCommand(
  BuildContext context,
  WidgetRef ref,
  ArrangeCommand command,
) {
  if (ref.read(arrangeAvailabilityProvider).reasonFor(command) != null) return;
  final selected = ref.read(selectionProvider);
  if (command == ArrangeCommand.arrangeInGrid) {
    showArrangeGridDialog(context, selected);
    return;
  }
  ref.read(workspaceProvider.notifier).arrangeCards(selected, command);
}

/// The width of the label of an Arrange item, so the menu is as wide as the
/// longest command.
const double _kItemLabelWidth = 200;

/// The nine commands as menu items in their groups, [divider] between the
/// groups. An item that cannot run is disabled, and its tooltip says why.
/// [leadingIcon] draws the item's icon: the gutter of the menu bar's menus
/// and the card menu's own icon slot differ in size.
List<Widget> arrangeMenuItems({
  required ArrangeAvailability availability,
  required ValueChanged<ArrangeCommand> onRun,
  required Widget Function(IconData icon) leadingIcon,
  required Widget Function() divider,
}) {
  Widget item(ArrangeCommand command) {
    final reason = availability.reasonFor(command);
    return CustomTooltip(
      message: reason ?? '',
      // Beside the line, so it covers no other line of the menu.
      placement: TooltipPlacement.right,
      enabled: reason != null,
      child: MenuItemButton(
        leadingIcon: leadingIcon(arrangeIcon(command)),
        onPressed: reason == null ? () => onRun(command) : null,
        child: SizedBox(width: _kItemLabelWidth, child: Text(command.label)),
      ),
    );
  }

  return [
    for (var i = 0; i < arrangeMenuGroups.length; i++) ...[
      if (i > 0) divider(),
      for (final command in arrangeMenuGroups[i]) item(command),
    ],
  ];
}
