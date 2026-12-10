/// The Arrange commands and when each is available. One rule for every place
/// that offers them (the Windows menu bar, the macOS menu bar and the card
/// menu), so an item is never enabled in one and disabled in another.
library;

enum ArrangeCommand {
  alignLeft('Align Left'),
  alignHorizontalCenters('Align Horizontal Centers'),
  alignRight('Align Right'),
  alignTop('Align Top'),
  alignVerticalCenters('Align Vertical Centers'),
  alignBottom('Align Bottom'),
  distributeHorizontally('Distribute Horizontally'),
  distributeVertically('Distribute Vertically'),
  arrangeInGrid('Arrange in Grid...');

  const ArrangeCommand(this.label);

  final String label;

  /// How many projectors must be selected: Distribute needs a card between
  /// the two that stay.
  int get minSelected => switch (this) {
    distributeHorizontally || distributeVertically => 3,
    _ => 2,
  };
}

/// The commands as the menus group them, with a divider between groups.
const arrangeMenuGroups = <List<ArrangeCommand>>[
  [
    ArrangeCommand.alignLeft,
    ArrangeCommand.alignHorizontalCenters,
    ArrangeCommand.alignRight,
  ],
  [
    ArrangeCommand.alignTop,
    ArrangeCommand.alignVerticalCenters,
    ArrangeCommand.alignBottom,
  ],
  [ArrangeCommand.distributeHorizontally, ArrangeCommand.distributeVertically],
  [ArrangeCommand.arrangeInGrid],
];

const arrangeOnlyInControlsTip = 'Only in the Controls view';
const arrangeNotInAlignmentTip = 'Not available in Alignment mode';

/// Why [command] cannot run now, in the words of its tooltip, or null when it
/// can. The first reason that applies wins: the view, then Alignment mode,
/// then the size of the selection.
String? arrangeDisabledReason(
  ArrangeCommand command, {
  required bool monitoringView,
  required bool alignmentActive,
  required int selectedCount,
}) {
  if (monitoringView) return arrangeOnlyInControlsTip;
  if (alignmentActive) return arrangeNotInAlignmentTip;
  if (selectedCount < command.minSelected) {
    return 'Select ${command.minSelected} or more projectors';
  }
  return null;
}

/// What the Arrange menus depend on, compared by value so a menu rebuilds
/// only when one of the three changes.
class ArrangeAvailability {
  const ArrangeAvailability({
    required this.monitoringView,
    required this.alignmentActive,
    required this.selectedCount,
  });

  final bool monitoringView;
  final bool alignmentActive;
  final int selectedCount;

  String? reasonFor(ArrangeCommand command) => arrangeDisabledReason(
    command,
    monitoringView: monitoringView,
    alignmentActive: alignmentActive,
    selectedCount: selectedCount,
  );

  @override
  bool operator ==(Object other) =>
      other is ArrangeAvailability &&
      other.monitoringView == monitoringView &&
      other.alignmentActive == alignmentActive &&
      other.selectedCount == selectedCount;

  @override
  int get hashCode =>
      Object.hash(monitoringView, alignmentActive, selectedCount);
}
