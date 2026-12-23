import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/panel_open_edits_provider.dart';
import '../common/focus_clear_of_fade.dart';
import '../network_setup/activation_key_guard.dart';
import 'answer_guard.dart';
import 'control_bar_scroll.dart';
import 'panel_osc_form.dart';
import 'panel_popover.dart';

/// `OSC Address...` of a Library item: the popover with its OSC name, laid over
/// the item's more button and opened with [PanelOscPopoverState.open].
///
/// Enter keeps a name that can be used and closes; on any other it stays open
/// and says why. Escape closes and keeps the old name. Every other way to close
/// keeps a name that can be used and drops any other: a click elsewhere, the
/// window changing size or closing, and the item going away with its page, its
/// card or Edit mode.
class PanelOscPopover extends ConsumerStatefulWidget {
  const PanelOscPopover({
    super.key,
    required this.item,
    required this.moreFocus,
  });

  final PanelItem item;

  /// The item's more button: the focus goes back to it.
  final FocusNode moreFocus;

  @override
  ConsumerState<PanelOscPopover> createState() => PanelOscPopoverState();
}

class PanelOscPopoverState extends ConsumerState<PanelOscPopover> {
  final _menu = MenuController();
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'OSC name');
  final _guard = ActivationKeyGuard();

  // Kept for the dispose, where the ref is no longer there.
  late final CommandPanelNotifier _panel;
  late final PanelOpenEdits _openEdits;

  /// Measured as the popover opens; null until it first does.
  PanelOscLayout? _layout;

  /// Whether what was typed is kept or dropped already: true while closed.
  var _settled = true;

  /// Enter was pressed on the name as it stands: an unfinished one says so.
  var _asked = false;

  /// Whether the view the panel is in is the one shown.
  bool _shown = true;

  /// The bar's body while the popover keeps it from shrinking.
  ControlBarScrollState? _heldBody;

  @override
  void initState() {
    super.initState();
    _panel = ref.read(commandPanelProvider.notifier);
    _openEdits = ref.read(panelOpenEditsProvider);
    _guard.attach();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Monitoring takes the window by a shortcut: the bar is hidden then, not
    // removed, and the popover would stay over the other view.
    _shown = Visibility.of(context);
    if (!_shown && !_settled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_settled) _close();
      });
    }
  }

  @override
  void dispose() {
    _openEdits.remove(_close);
    _heldBody?.release();
    if (!_settled) {
      // The item went from under the popover, which tells nobody. After this
      // frame: a provider cannot change while the tree is torn down.
      final id = widget.item.id;
      final name = _text.text;
      final panel = _panel;
      scheduleMicrotask(() => panel.setOsc(id, name));
    }
    _guard.detach();
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  /// Opens the popover once the menu that asked for it has closed.
  void open() {
    setState(
      () =>
          _layout = PanelOscLayout.of(context, widget.item.libraryEntry!.kind),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open();
    });
  }

  void _onOpen() {
    final name = widget.item.osc!;
    _settled = false;
    _asked = false;
    _text.value = TextEditingValue(
      text: name,
      selection: TextSelection(baseOffset: 0, extentOffset: name.length),
    );
    _guard.record();
    _openEdits.add(_close);
    _heldBody = ControlBarScroll.maybeOf(context)?..hold();
  }

  /// Keeps the name when it can be used, else drops it.
  void _settle() {
    if (_settled) return;
    _settled = true;
    _panel.setOsc(widget.item.id, _text.text);
  }

  void _close() {
    _settle();
    _menu.close();
  }

  void _submit() {
    final issue = oscNameIssue(
      ref.read(commandPanelProvider),
      widget.item.id,
      _text.text,
    );
    if (issue != null) {
      setState(() => _asked = true);
      return;
    }
    // The focus goes back to the more button: the repeats of this Enter must
    // not press it.
    swallowHeldAnswerKeys();
    _close();
  }

  void _onEscape() {
    // Its repeats must not end Edit mode or leave Alignment mode.
    swallowHeldAnswerKeys();
    _settled = true;
  }

  void _onClose() {
    _settle();
    _openEdits.remove(_close);
    _heldBody?.release();
    _heldBody = null;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _giveFocusBack())
      ..ensureVisualUpdate();
  }

  /// To the more button, unless the click that closed the popover gave the
  /// focus to something, a dialog has opened over the panel or another view
  /// has taken its place.
  void _giveFocusBack() {
    if (!mounted || !_shown) return;
    if (Navigator.maybeOf(context)?.canPop() ?? false) return;
    final now = FocusManager.instance.primaryFocus;
    final lost =
        now == null ||
        now is FocusScopeNode ||
        now.context == null ||
        identical(now, _field);
    if (lost) restoreFocusInPlace(widget.moreFocus);
  }

  @override
  Widget build(BuildContext context) {
    final layout = _layout;
    const anchor = IgnorePointer(child: SizedBox.expand());
    if (layout == null) return anchor;
    return PanelPopover(
      controller: _menu,
      restoreFocus: widget.moreFocus,
      focusFirst: true,
      onOpen: _onOpen,
      onClose: _onClose,
      onEscape: _onEscape,
      width: PanelOscForm.width,
      height: layout.height,
      // Right aligned under the more button.
      placement: (more) => Offset(
        more.right - PanelOscForm.width - 2 * PanelPopover.padding,
        more.bottom + 4,
      ),
      content: PanelOscForm(
        itemId: widget.item.id,
        kind: widget.item.libraryEntry!.kind,
        layout: layout,
        text: _text,
        focusNode: _field,
        guard: _guard,
        asked: _asked,
        onChanged: () {
          if (_asked) setState(() => _asked = false);
        },
        onSubmit: _submit,
      ),
      builder: (context, _) => anchor,
    );
  }
}
