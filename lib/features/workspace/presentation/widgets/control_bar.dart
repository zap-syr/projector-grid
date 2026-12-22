import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'common/dialog_parts.dart';
import 'control_bar/answer_guard.dart' show dropHeldAnswerKeyRepeats;
import 'control_bar/control_bar_parts.dart';
import 'control_bar/control_bar_tab_row.dart';
import 'control_bar/general_tab.dart';
import 'control_bar/panel_edit_scope.dart';
import 'control_bar/panel_tab.dart';

export 'control_bar/control_bar_tab_row.dart' show ControlBarTab;

/// The 344 px panel right of the canvas: the General and Panel tabs whose
/// commands go to the selected projectors. The cards live in `control_bar/`,
/// one file each.
class ControlBar extends StatefulWidget {
  const ControlBar({super.key});

  @override
  State<ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends State<ControlBar> {
  ControlBarTab _tab = ControlBarTab.general;

  /// Edit mode of the Panel tab: this session only, never saved.
  bool _editing = false;

  /// The Edit panel / Done button. Starting Edit mode puts the focus on it, so
  /// a click that started it leaves Escape a key to end it with.
  final _editButton = FocusNode(debugLabel: 'edit panel button');

  @override
  void dispose() {
    _editButton.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The focus goes back to a button here once its question is answered; a
    // held Enter or Space that answered it must not press the button again.
    //
    // One traversal group in build order: Tab walks the tab strip, then the
    // cards top to bottom, whatever the bar's scroll offset has done to their
    // positions (reading order sorts by the scrolled positions, and a card
    // scrolled out of view then sorts before the canvas). The bar is a unit
    // among the screen's groups.
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Actions(
        // The page switcher takes Escape ahead of the focus tree and looks
        // for a dismiss action above it: in Edit mode that is this one, so
        // Escape there ends Edit mode like anywhere else in the bar.
        actions: {
          DismissIntent: _EndEditAction(
            isEditing: () => _editing,
            end: _endEditing,
          ),
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: _bar(context),
        ),
      ),
    );
  }

  /// Ends Edit mode as Done does: the focus goes to the Edit panel button,
  /// not to whatever the closing cards leave it on.
  void _endEditing() {
    setState(() => _editing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editButton.requestFocus();
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Escape that nothing nearer used (a name being edited, an open menu or
    // popover take theirs first) ends Edit mode, as Done does.
    if (_editing &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _endEditing();
      return KeyEventResult.handled;
    }
    return dropHeldAnswerKeyRepeats(node, event);
  }

  Widget _bar(BuildContext context) {
    return Container(
      width: ControlBarMetrics.width,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).body,
        border: Border(
          left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ControlBarMetrics.gutter,
              ControlBarMetrics.gutter,
              ControlBarMetrics.gutter,
              0,
            ),
            child: ControlBarTabRow(
              selected: _tab,
              onChanged: (tab) => setState(() {
                _tab = tab;
                // Edit mode belongs to the Panel tab: leaving it ends it.
                if (tab == ControlBarTab.general) _editing = false;
              }),
              editing: _editing,
              editFocusNode: _editButton,
              onEditingChanged: (editing) {
                setState(() {
                  _editing = editing;
                  // The pencil on General opens the Panel: that is what there
                  // is to edit.
                  if (editing) _tab = ControlBarTab.panel;
                });
                if (editing) _editButton.requestFocus();
              },
            ),
          ),
          // Every tab stays built, so picks in its dropdowns, the open Lens
          // setup and the scroll position survive a tab switch.
          Expanded(
            child: PanelEditScope(
              editing: _editing,
              child: IndexedStack(
                index: _tab.index,
                children: const [GeneralTab(), PanelTab()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dismiss, for the page switcher's Escape: it ends Edit mode, and is off
/// (so the switcher keeps its own way) when there is none to end.
class _EndEditAction extends Action<DismissIntent> {
  _EndEditAction({required this.isEditing, required this.end});

  final bool Function() isEditing;
  final VoidCallback end;

  @override
  bool isEnabled(DismissIntent intent) => isEditing();

  @override
  void invoke(DismissIntent intent) => end();
}
