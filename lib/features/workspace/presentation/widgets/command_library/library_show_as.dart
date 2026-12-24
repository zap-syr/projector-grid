import 'package:material_ui/material_ui.dart';

import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/panel_button_layout.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../../domain/panel_send.dart';
import '../control_bar/control_bar_parts.dart';
import '../control_bar/panel_choice_buttons.dart';

/// The line under `Show as` that says why Buttons is not offered; the line is
/// always reserved (one caption line), so the preview below it never moves.
const String kLibraryTooManyOptionsHint = 'Too many options for buttons.';

/// What `Show as` offers for an entry: the first look always, the second while
/// there is no [hint] that says why not.
typedef LibraryLooks = ({
  (PanelShow, String) first,
  (PanelShow, String) second,
  String? hint,
});

/// The looks of [entry]; null for one without a choice.
LibraryLooks? libraryLooks(BuildContext context, LibraryEntry entry) =>
    switch (entry.kind) {
      final ChoiceKind kind => (
        first: (PanelShow.dropdown, 'Dropdown'),
        second: (PanelShow.buttons, 'Buttons'),
        hint: _buttonsOffered(context, kind)
            ? null
            : kLibraryTooManyOptionsHint,
      ),
      final ValueKind kind => (
        first: (PanelShow.number, 'Number'),
        second: (PanelShow.slider, 'Slider'),
        hint: panelSliderOffered(kind) ? null : kSliderRangeHint,
      ),
      _ => null,
    };

/// The look [entry] is previewed and added in when the user picked [wanted].
PanelShow libraryShow(
  BuildContext context,
  LibraryEntry entry,
  PanelShow wanted,
) {
  final looks = libraryLooks(context, entry);
  if (looks == null) return PanelShow.dropdown;
  return looks.hint == null && wanted == looks.second.$1
      ? wanted
      : looks.first.$1;
}

/// When [entry] sends in the preview and once added, if the user picked
/// [wanted]: with Set where there is no choice.
PanelSend librarySend(LibraryEntry entry, PanelSend wanted) =>
    panelAtOnceOffered(entry) ? wanted : PanelSend.withSet;

/// Whether a Choice may be shown as Buttons: only when all its options fit the
/// panel's button rule at the bar's card width. The panel's Options field
/// narrows the picked options later.
bool _buttonsOffered(BuildContext context, ChoiceKind kind) {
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
