import 'dart:math' as math;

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
import 'control_bar/panel_edit_bar.dart';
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

  /// Done, there only in Edit mode. Starting the mode puts the focus on it, so
  /// a click that started it leaves Escape a key to end it with.
  final _doneButton = FocusNode(debugLabel: 'panel edit done button');

  /// The panel menu's button: where the focus goes when Edit mode ends, and
  /// when the find bar closes with nothing better left.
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
    _doneButton.dispose();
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

  /// Starts Edit mode, on the Panel tab: that is what there is to edit. Search
  /// and Edit mode exclude each other, so the find bar closes first.
  void _startEditing() {
    // The Enter or Space that picked the menu row may be held: it must not
    // press Done, which takes the focus.
    swallowHeldAnswerKeys();
    _closeSearch(refocus: false);
    setState(() {
      _editing = true;
      _tab = ControlBarTab.panel;
    });
    // Once Done is there and the menu has given the focus back to its button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _doneButton.requestFocus();
    });
  }

  /// Whether the focus is outside the bar: on the canvas after a click there,
  /// which keeps its own keys working. Not when nothing has it.
  bool get _focusElsewhere {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return false;
    return focus.context?.findAncestorStateOfType<_ControlBarState>() != this;
  }

  /// Ends Edit mode: a focus in the bar goes to the panel menu's button, where
  /// the mode is started, not to whatever the closing cards and Done leave it
  /// on. A focus elsewhere stays: a click on Done does not take it.
  void _endEditing() {
    // The key that ended it may be held: it must not go on to press the menu's
    // button or leave Alignment mode.
    swallowHeldAnswerKeys();
    // Asked now: with Done gone the focus is back on what had it before.
    final stays = _focusElsewhere;
    setState(() => _editing = false);
    if (stays) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menuButton.requestFocus();
    });
  }

  void _showTab(ControlBarTab tab) {
    if (tab == ControlBarTab.general) {
      // The find bar and Edit mode belong to the Panel tab: leaving it ends
      // them (the click or key that left the find bar already moved the
      // focus).
      _closeSearch(refocus: false);
      if (_editing) _endEditing();
    }
    setState(() => _tab = tab);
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
              onChanged: _showTab,
              editing: _editing,
              menuFocusNode: _menuButton,
              onSearch: () => _openSearch(opener: _menuButton),
              onImported: _showImported,
              onEditingChanged: (editing) =>
                  editing ? _startEditing() : _endEditing(),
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
                  // With the event log drawn all the way up there is less left
                  // over the bar of Edit mode than the page row takes.
                  ClipRect(
                    child: CustomSingleChildLayout(
                      delegate: const _AtLeast(PanelTab.pageRowHeight),
                      child: PanelTab(
                        searching: _searching,
                        searchRequest: _searchRequest,
                        onCloseSearch: _closeSearch,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_editing)
            PanelEditBar(doneFocusNode: _doneButton, onDone: _endEditing),
        ],
      ),
    );
  }
}

/// Fills the space with the child, which gets [height] when there is less: its
/// lower end is then cut off instead of overflowing.
class _AtLeast extends SingleChildLayoutDelegate {
  const _AtLeast(this.height);

  final double height;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(
        width: constraints.maxWidth,
        height: math.max(constraints.maxHeight, height),
      );

  @override
  bool shouldRelayout(_AtLeast old) => height != old.height;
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
