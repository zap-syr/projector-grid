import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/file_window_guard.dart';
import '../common/focus_clear_of_fade.dart';
import 'answer_guard.dart';

/// A popover that looks like the panel's menus and holds a form: the card icon
/// picker, an item's Options. It opens from [builder]'s button through
/// [controller], closes on Escape or a click outside, and keeps the window's
/// usual edge margin however close to an edge its anchor is.
class PanelPopover extends StatefulWidget {
  const PanelPopover({
    super.key,
    required this.controller,
    required this.width,
    required this.height,
    required this.content,
    required this.builder,
    required this.placement,
    this.targetKey,
    this.restoreFocus,
    this.focusFirst = false,
    this.onOpen,
    this.onClose,
    this.onEscape,
  });

  final MenuController controller;

  /// The width of the form; the menu adds its own 12 px of padding.
  final double width;

  /// The height of the form, as close as it is known: the popover is moved up
  /// to clear the window's bottom edge by it. The form never grows past it.
  final double height;
  final Widget content;
  final Widget Function(BuildContext context, MenuController controller)
  builder;

  /// Where the popover's top left goes, in window coordinates, given the
  /// rectangle of the target (the widget under [targetKey], or the anchor
  /// itself). The popover is then kept inside the window's margin.
  final Offset Function(Rect target) placement;

  /// A widget other than the anchor that the popover is placed against (the
  /// item's menu button, for Options).
  final GlobalKey? targetKey;

  /// Takes the focus back when Escape closes the popover.
  final FocusNode? restoreFocus;

  /// The focus goes to the form's first control as it opens, for a form that
  /// has no control that asks for it itself.
  final bool focusFirst;
  final VoidCallback? onOpen;
  final VoidCallback? onClose;

  /// Called when Escape is about to close the popover, before [onClose]: a
  /// form that keeps what was typed on any other close drops it here.
  final VoidCallback? onEscape;

  /// The padding the form keeps from the popover's edge.
  static const double padding = 12;

  /// The distance a popover keeps from the window's edge.
  static const double edgeMargin = 12;

  /// The window position of the top left of a popover, pulled inside the
  /// window's [edgeMargin] on every side.
  @visibleForTesting
  static Offset clamp(
    Offset topLeft,
    Size popover,
    Size window, {
    double margin = edgeMargin,
  }) {
    final maxX = math.max(margin, window.width - margin - popover.width);
    final maxY = math.max(margin, window.height - margin - popover.height);
    return Offset(
      topLeft.dx.clamp(margin, maxX),
      topLeft.dy.clamp(margin, maxY),
    );
  }

  @override
  State<PanelPopover> createState() => _PanelPopoverState();
}

class _PanelPopoverState extends State<PanelPopover> {
  final _contentKey = GlobalKey();
  var _offset = Offset.zero;

  Rect? _rectOf(BuildContext? context) {
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _open() {
    final own = _rectOf(context);
    if (own != null) {
      final target = _rectOf(widget.targetKey?.currentContext) ?? own;
      final size = Size(
        widget.width + 2 * PanelPopover.padding,
        widget.height + 2 * PanelPopover.padding,
      );
      final at = PanelPopover.clamp(
        widget.placement(target),
        size,
        MediaQuery.sizeOf(context),
      );
      // The menu hangs from the anchor's bottom left.
      _offset = Offset(at.dx - own.left, at.dy - own.bottom);
    }
    setState(() {});
    HardwareKeyboard.instance.addHandler(_onKey);
    // Opened from a menu row, whose place it may not cover.
    keepOpenUnderGuard(widget.controller);
    widget.onOpen?.call();
    if (widget.focusFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final form = _contentKey.currentContext;
        if (form == null || !widget.controller.isOpen) return;
        FocusScope.of(form).nextFocus();
      });
    }
  }

  // Escape is taken before the focus tree sees it, whatever has the focus:
  // with a mouse nothing in the popover may have it, and the key must still
  // close the popover and not go on to end Edit mode.
  // Not while a dialog is over the popover: that Escape is the dialog's.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        FileWindowGuard.holds(event) ||
        ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    widget.onEscape?.call();
    widget.controller.close();
    final back = widget.restoreFocus;
    if (back != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) restoreFocusInPlace(back);
      });
    }
    return true;
  }

  void _close() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    widget.onClose?.call();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: widget.controller,
      alignmentOffset: _offset,
      onOpen: _open,
      onClose: _close,
      style: const MenuStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.all(PanelPopover.padding)),
      ),
      menuChildren: [
        Focus(
          key: _contentKey,
          canRequestFocus: false,
          skipTraversal: true,
          // The Escape that closed a dialog over the popover may be held: its
          // repeats would be a dismiss for the menu around the form.
          onKeyEvent: (_, event) =>
              event is KeyRepeatEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
          child: SizedBox(width: widget.width, child: widget.content),
        ),
      ],
      builder: (context, controller, _) => widget.builder(context, controller),
    );
  }
}
