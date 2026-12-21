import 'package:material_ui/material_ui.dart';

import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_button_layout.dart';
import '../control_bar/control_bar_parts.dart';
import '../control_bar/panel_choice_buttons.dart';

/// The line under `Show as` that says why Buttons is not offered; the line is
/// always reserved, so the preview below it never moves.
const String kLibraryTooManyOptionsHint =
    'Too many options for buttons: add it as a dropdown, then pick fewer in '
    'the item\'s Options.';

/// Whether `Show as` may be Buttons for [entry]: only a Choice, and only when
/// all its options fit the panel's button rule at the bar's card width. The
/// panel's Options field narrows the picked options later.
bool libraryButtonsOffered(BuildContext context, LibraryEntry entry) {
  final kind = entry.kind;
  if (kind is! ChoiceKind) return false;
  final labels = [for (final o in kind.options) panelButtonLabel(o.label)];
  return panelButtonsOffered(
    labels.length,
    // At the width a card gives its items on the bar, so Buttons is offered
    // exactly when the panel could lay them out.
    measuredPanelButtonsPerRow(
      context,
      labels,
      ControlBarMetrics.cardContentWidth,
    ),
  );
}
