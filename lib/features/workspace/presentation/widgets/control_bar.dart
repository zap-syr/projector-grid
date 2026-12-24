import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/keyboard/primary_shortcut.dart';
import '../providers/command_panel_provider.dart';
import '../providers/panel_search_request_provider.dart';
import 'common/dialog_parts.dart';
import 'common/focus_clear_of_fade.dart';
import 'common/focus_hold.dart';
import 'control_bar/answer_guard.dart'
    show dropHeldAnswerKeyRepeats, swallowHeldAnswerKeys;
import 'control_bar/control_bar_parts.dart';
import 'control_bar/control_bar_tab_row.dart';
import 'control_bar/general_tab.dart';
import 'control_bar/panel_edit_scope.dart';
import 'control_bar/panel_tab.dart';

export 'control_bar/control_bar_tab_row.dart' show ControlBarTab;

/// The 344 px panel right of the canvas: the General and Panel tabs whose
/// commands go to the selected projectors. The cards live in `control_bar/`,
/// one file each.
class ControlBar extends ConsumerStatefulWidget {
  const ControlBar({super.key});

  @override
  ConsumerState<ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends ConsumerState<ControlBar> {
  ControlBarTab _tab = ControlBarTab.general;

  /// Edit mode of the Panel tab: this session only, never saved.
  bool _editing = false;

  /// Whether the find bar is open. It and Edit mode exclude each other, and
  /// it belongs to the Panel tab as Edit mode does.
  bool _searching = false;

  /// Counts the asks to open the bar; a new one while it is open refocuses it.
  int _searchRequest = 0;

  /// What had the focus when the bar opened: it gets it back when the bar
  /// closes, if it can still take it.
  FocusNode? _searchOpener;

  /// The Edit panel / Done button. Starting Edit mode puts the focus on it, so
  /// a click that started it leaves Escape a key to end it with.
  final _editButton = FocusNode(debugLabel: 'edit panel button');

  /// The panel menu's button: where the find bar's focus goes back to when
  /// nothing better is left.
  final _menuButton = FocusNode(debugLabel: 'panel menu button');

  /// Whether the newest Escape event is a repeat of one held down: an action
  /// is not told.
  var _escapeRepeats = false;

  bool _noteEscape(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _escapeRepeats = event is KeyRepeatEvent;
    }
    // Only watching: the key still goes to the focused widget.
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_noteEscape);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_noteEscape);
    _editButton.dispose();
    _menuButton.dispose();
    super.dispose();
  }

  bool get _panelHasCards =>
      ref.read(commandPanelProvider).pages.any((p) => p.cards.isNotEmpty);

  /// Opens the find bar, on the Panel tab; open already, it takes the focus
  /// and selects the query. Nothing in Edit mode or with an empty panel.
  void _openSearch({FocusNode? opener}) {
    if (_editing || !_panelHasCards) return;
    final wasOpen = _searching;
    setState(() {
      _tab = ControlBarTab.panel;
      _searching = true;
      _searchRequest++;
    });
    if (!wasOpen) {
      _searchOpener = opener ?? FocusManager.instance.primaryFocus;
    }
  }

  /// Closes the find bar and gives the focus back to what opened it (to its
  /// panel item if that control is off now), else to the panel menu's button;
  /// the Controls shortcuts need a focus somewhere.
  void _closeSearch({bool refocus = true}) {
    if (!_searching) return;
    final opener = _searchOpener;
    _searchOpener = null;
    setState(() => _searching = false);
    if (!refocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final back = opener == null ? null : FocusHold.returnTarget(opener);
      restoreFocusInPlace(back ?? _menuButton);
    });
  }

  /// Shows the page an import put in view: the tab can have changed while the
  /// system's file window was open, and the results of the find bar would lie
  /// over it.
  void _showImported() {
    if (!mounted) return;
    _closeSearch();
    setState(() => _tab = ControlBarTab.panel);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(panelSearchRequestProvider, (_, _) => _openSearch());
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
      child: Shortcuts(
        // A held Ctrl+F opens the bar once.
        shortcuts: {
          primaryShortcut(LogicalKeyboardKey.keyF, includeRepeats: false):
              const OpenPanelSearchIntent(),
        },
        child: Actions(
          // The page switcher takes Escape ahead of the focus tree and looks
          // for a dismiss action above it: in Edit mode that is this one, so
          // Escape there ends Edit mode like anywhere else in the bar, and
          // with the find bar open it closes the bar.
          actions: {
            DismissIntent: _EscapeAction(
              isActive: () => _editing || _searching,
              // The Escape that closed a dialog of the panel menu may still
              // be down as the focus comes back to the menu's button.
              run: () {
                if (!_escapeRepeats) _escape();
              },
            ),
            OpenPanelSearchIntent: CallbackAction<OpenPanelSearchIntent>(
              onInvoke: (_) {
                _openSearch();
                return null;
              },
            ),
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: _bar(context),
          ),
        ),
      ),
    );
  }

  /// What Escape does here once nothing nearer took it: ends Edit mode, or
  /// closes the find bar.
  void _escape() {
    if (_editing) {
      _endEditing();
    } else {
      // The key is down now: its repeats must not do the next thing (leave
      // Alignment mode, press the button the focus goes back to).
      swallowHeldAnswerKeys();
      _closeSearch();
    }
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
    // popover take theirs first) ends Edit mode, as Done does, or closes the
    // find bar.
    if ((_editing || _searching) &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _escape();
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
              onChanged: (tab) {
                // The find bar belongs to the Panel tab: leaving it closes it
                // (the click or key that left already moved the focus).
                if (tab == ControlBarTab.general) _closeSearch(refocus: false);
                setState(() {
                  _tab = tab;
                  // Edit mode belongs to the Panel tab: leaving it ends it.
                  if (tab == ControlBarTab.general) _editing = false;
                });
              },
              editing: _editing,
              editFocusNode: _editButton,
              menuFocusNode: _menuButton,
              onSearch: () => _openSearch(opener: _menuButton),
              onImported: _showImported,
              onEditingChanged: (editing) {
                // Search and Edit mode exclude each other: the bar closes
                // first, and the focus goes to the Done button below.
                if (editing) _closeSearch(refocus: false);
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
                children: [
                  const GeneralTab(),
                  PanelTab(
                    searching: _searching,
                    searchRequest: _searchRequest,
                    onCloseSearch: _closeSearch,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dismiss, for the page switcher's Escape: it ends Edit mode or closes the
/// find bar, and is off (so the switcher keeps its own way) when there is
/// neither to end.
class _EscapeAction extends Action<DismissIntent> {
  _EscapeAction({required this.isActive, required this.run});

  final bool Function() isActive;
  final VoidCallback run;

  @override
  bool isEnabled(DismissIntent intent) => isActive();

  @override
  void invoke(DismissIntent intent) => run();
}
