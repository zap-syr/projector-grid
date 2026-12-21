import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';

/// A name edited where it stands: a card's title in Edit mode, an item's
/// label. Enter keeps what was typed and leaves the field, Escape puts the
/// old text back and leaves it, and so does a click elsewhere (it keeps what
/// was typed). A name that is empty after trimming is never kept: the old one
/// comes back.
class PanelInlineField extends StatefulWidget {
  const PanelInlineField({
    super.key,
    required this.text,
    required this.onCommit,
    required this.style,
    this.focusNode,
    this.autofocus = false,
    this.selectOnFocus = true,
    this.allowEmpty = false,
    this.onClosed,
    this.onKeyClosed,
  });

  /// The name as it is stored; the field follows it while it is not being
  /// edited.
  final String text;

  /// Called with the trimmed text when it differs from [text]; never empty
  /// unless [allowEmpty].
  final ValueChanged<String> onCommit;
  final TextStyle style;
  final FocusNode? focusNode;

  /// Takes the focus when the field is built.
  final bool autofocus;

  /// The whole text is selected whenever the field takes the focus, as a
  /// rename does.
  final bool selectOnFocus;

  /// An empty name is kept (an item then falls back to its entry's name)
  /// instead of the old one coming back.
  final bool allowEmpty;

  /// Called when the field is left, kept or not.
  final VoidCallback? onClosed;

  /// Called after Enter or Escape ended the edit (not after a click
  /// elsewhere, which puts the focus where it went): the caller puts the
  /// focus back on a control.
  final VoidCallback? onKeyClosed;

  /// The field's height: a card header's row is 30 px, so it is a little
  /// taller than the tile beside it, as the board draws it.
  static const double height = 32;

  /// The radius of a field of this height.
  static const double radius = 8;

  @override
  State<PanelInlineField> createState() => _PanelInlineFieldState();
}

class _PanelInlineFieldState extends State<PanelInlineField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.text,
  );
  FocusNode? _ownNode;

  FocusNode get _node =>
      widget.focusNode ?? (_ownNode ??= FocusNode(debugLabel: 'panel name'));

  /// Set while Escape is being handled, so the focus loss it causes does not
  /// keep the text that was just thrown away.
  var _cancelling = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _node.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(PanelInlineField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      (old.focusNode ?? _ownNode)?.removeListener(_onFocus);
      _node.addListener(_onFocus);
    }
    // A stored name that changed under the field (an undo, another window)
    // is shown unless it is being typed into.
    if (old.text != widget.text && !_node.hasFocus) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _node.removeListener(_onFocus);
    _ownNode?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_node.hasFocus) {
      if (widget.selectOnFocus) _selectAll();
      return;
    }
    if (_cancelling) return;
    _commit();
    widget.onClosed?.call();
  }

  void _selectAll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_node.hasFocus) return;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    });
  }

  void _commit() {
    final text = _controller.text.trim();
    if (text == widget.text || (text.isEmpty && !widget.allowEmpty)) {
      _controller.text = widget.text;
      return;
    }
    widget.onCommit(text);
  }

  void _cancel() {
    _cancelling = true;
    _controller.text = widget.text;
    _node.unfocus();
    _cancelling = false;
    widget.onClosed?.call();
    _keyClosed();
  }

  /// A key ended the edit: the focus goes to the control the caller names,
  /// not to nothing.
  void _keyClosed() {
    final done = widget.onKeyClosed;
    if (done == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => done());
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: PanelInlineField.height,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            _cancel();
            return KeyEventResult.handled;
          }
          // Enter keeps what was typed: leaving the field commits it.
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            _node.unfocus();
            _keyClosed();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        // The field fills its whole 32 px, so the text sits on the middle of
        // the box and not at the top of it.
        child: TextField(
          controller: _controller,
          focusNode: _node,
          style: widget.style,
          expands: true,
          maxLines: null,
          minLines: null,
          keyboardType: TextInputType.text,
          textAlignVertical: TextAlignVertical.center,
          decoration: panelFieldDecoration(context),
          // Enter keeps the text and leaves: the focus loss does the commit.
          onSubmitted: (_) => _node.unfocus(),
        ),
      ),
    );
  }
}

/// The 32 px, radius 8 field of Edit mode: a card title, an item's name, a
/// page's name in Manage Pages.
InputDecoration panelFieldDecoration(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(PanelInlineField.radius),
    borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: DialogSurfaces.of(context).field,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
    enabledBorder: border(dialogFieldNeutralBorder(cs), 1),
    focusedBorder: border(cs.primary, 2),
    border: border(dialogFieldNeutralBorder(cs), 1),
  );
}
