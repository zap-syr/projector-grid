import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';

/// Field messages shown in a popover over the field instead of in a line
/// under it, so a form keeps its dense spacing and nothing moves when a
/// message comes or goes (UI-R-106).
///
/// The pieces: a [FieldMessageAnchor] around each field says where the field
/// is and reports hover and focus, a [FieldMessageLayer] around the whole form
/// draws the one popover that is open, and one [FieldMessageController] holds
/// what decides which. Written to be used by any form with a scrolling body;
/// only Configure projector uses it so far.

enum FieldMessageTone { warning, error }

/// One message of a field: a row of its popover.
@immutable
class FieldMessage {
  const FieldMessage(this.text, this.tone);

  final String text;
  final FieldMessageTone tone;

  @override
  bool operator ==(Object other) =>
      other is FieldMessage && other.text == text && other.tone == tone;

  @override
  int get hashCode => Object.hash(text, tone);
}

/// The colour a message's icon and a field's border take.
Color fieldMessageColor(BuildContext context, FieldMessageTone tone) =>
    switch (tone) {
      FieldMessageTone.warning => AppStatusColors.of(context).warning,
      FieldMessageTone.error => Theme.of(context).colorScheme.error,
    };

IconData fieldMessageIcon(FieldMessageTone tone) => switch (tone) {
  FieldMessageTone.warning => Icons.warning_amber_rounded,
  FieldMessageTone.error => Icons.error_outline,
};

/// The side of its field a popover opens on.
enum PopoverSide { above, below }

/// The gap between the popover and the field.
const double kPopoverGap = 6;

/// Where a popover for [field] goes, or null when it has no room.
///
/// Above the field's label when the popover fits inside [viewport] and covers
/// not [focused] (the focused field, when it is another one: a popover over
/// the text being typed in is worse than one on the other side); else below
/// the field when that fits; else nowhere. A popover of the focused field
/// itself ([ownFocus]) never gets nowhere: it takes the side with more room.
/// A field that is not in [viewport] at all has none either, so a popover
/// goes with its field when the body scrolls.
///
/// [alignEnd] lines the popover's right edge up with the field's, for a
/// field in the right column.
PopoverSide? choosePopoverSide({
  required Rect field,
  required Size popover,
  required Rect viewport,
  required bool alignEnd,
  Rect? focused,
  bool ownFocus = false,
  double gap = kPopoverGap,
}) {
  if (!field.overlaps(viewport)) return null;
  Rect rect(PopoverSide side) => Rect.fromLTWH(
    alignEnd ? field.right - popover.width : field.left,
    side == PopoverSide.above
        ? field.top - gap - popover.height
        : field.bottom + gap,
    popover.width,
    popover.height,
  );
  bool fits(Rect r) =>
      r.left >= viewport.left - 0.5 &&
      r.right <= viewport.right + 0.5 &&
      r.top >= viewport.top - 0.5 &&
      r.bottom <= viewport.bottom + 0.5 &&
      (focused == null || !r.overlaps(focused));
  if (fits(rect(PopoverSide.above))) return PopoverSide.above;
  if (fits(rect(PopoverSide.below))) return PopoverSide.below;
  if (!ownFocus) return null;
  final roomAbove = field.top - gap - viewport.top;
  final roomBelow = viewport.bottom - field.bottom - gap;
  return roomBelow > roomAbove ? PopoverSide.below : PopoverSide.above;
}

class _Entry {
  _Entry(this.focus, this.box, this.alignEnd);

  final FocusNode focus;
  final GlobalKey box;
  bool alignEnd;

  /// The field's size as its last layout set it. A box's own size may not be
  /// read from another box's layout, and the popover is placed in one.
  Size size = Size.zero;
  bool hadFocus = false;
  late final VoidCallback onFocus;
}

/// What decides which field's popover is open: focus, hover, and an Esc that
/// closed it. Owned by the form's state, so Esc can ask it first
/// ([dismissOpen]) before it closes the dialog.
///
/// * The focused field shows its popover while it has a message. Focus wins:
///   while it does, hover opens no other.
/// * A field with a message opens its popover after the pointer rested on it
///   for [hoverOpenDelay], and closes it [hoverCloseDelay] after the pointer
///   left.
/// * Esc closes the open popover; it stays closed until the field is focused
///   again or its message changes.
class FieldMessageController extends ChangeNotifier {
  static const hoverOpenDelay = Duration(milliseconds: 300);
  static const hoverCloseDelay = Duration(milliseconds: 100);

  final _entries = <Object, _Entry>{};

  /// The field the pointer is over, and the one whose popover the hover has
  /// opened.
  Object? _hover;
  Object? _hoverOpen;
  Timer? _openTimer;
  Timer? _closeTimer;

  /// The fields Esc closed, by the messages they had then.
  final _dismissed = <Object, String>{};

  /// What the layer drew last: the popover Esc would close.
  Object? _shown;
  String? _shownSignature;

  var _disposed = false;

  static String signatureOf(List<FieldMessage> messages) =>
      messages.map((m) => '${m.tone.name}:${m.text}').join('\n');

  void _attach(Object id, _Entry entry) {
    _entries[id] = entry;
    entry.onFocus = () {
      final has = entry.focus.hasFocus;
      if (has && !entry.hadFocus) _dismissed.remove(id);
      entry.hadFocus = has;
      _changed();
    };
    entry.focus.addListener(entry.onFocus);
  }

  void _detach(Object id) {
    final entry = _entries.remove(id);
    if (entry == null) return;
    entry.focus.removeListener(entry.onFocus);
    if (_hover == id) _hover = null;
    if (_hoverOpen == id) _hoverOpen = null;
  }

  /// The field that has the focus, if it is one of ours.
  Object? get focusedId {
    for (final e in _entries.entries) {
      if (e.value.focus.hasFocus) return e.key;
    }
    return null;
  }

  /// The field whose popover is wanted now, given what each field says.
  Object? wanted(Map<Object, List<FieldMessage>> messages) {
    bool shows(Object? id) =>
        id != null &&
        (messages[id]?.isNotEmpty ?? false) &&
        _dismissed[id] != signatureOf(messages[id]!);
    final focused = focusedId;
    if (shows(focused)) return focused;
    return shows(_hoverOpen) ? _hoverOpen : null;
  }

  void _enter(Object id) {
    if (_hover == id) return;
    _hover = id;
    _openTimer?.cancel();
    if (_hoverOpen == id) {
      _closeTimer?.cancel();
      return;
    }
    _openTimer = Timer(hoverOpenDelay, () {
      if (_disposed || _hover != id) return;
      _closeTimer?.cancel();
      _hoverOpen = id;
      _changed();
    });
  }

  void _exit(Object id) {
    if (_hover != id) return;
    _hover = null;
    _openTimer?.cancel();
    if (_hoverOpen != id) return;
    _closeTimer?.cancel();
    _closeTimer = Timer(hoverCloseDelay, () {
      if (_disposed || _hoverOpen != id) return;
      _hoverOpen = null;
      _changed();
    });
  }

  /// Called by the layer with what it drew.
  void _setShown(Object? id, List<FieldMessage>? messages) {
    _shown = id;
    _shownSignature = messages == null ? null : signatureOf(messages);
  }

  /// Closes the open popover and says whether there was one: the first Esc
  /// does this, the next one closes the dialog.
  ///
  /// It also ends the hover that may be open behind a focused field's
  /// popover: left alone, the hovered field's popover would take the place of
  /// the closed one and Esc would look as if it only moved the box. A hover
  /// comes back only when the pointer enters a field again.
  bool dismissOpen() {
    final id = _shown;
    if (id == null) return false;
    _dismissed[id] = _shownSignature!;
    _shown = null;
    _hoverOpen = null;
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _changed();
    return true;
  }

  /// A change that may come while a frame is building (a field losing focus
  /// as it is disabled): told after the frame.
  void _changed() {
    if (_disposed) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _openTimer?.cancel();
    _closeTimer?.cancel();
    super.dispose();
  }
}

/// Wraps one labeled field: marks where its popover attaches, and reports the
/// pointer over it. [messages] are what the field says now (kept here for the
/// popover's layer and for tests); [alignEnd] for a field in the right
/// column.
class FieldMessageAnchor extends StatefulWidget {
  const FieldMessageAnchor({
    super.key,
    required this.id,
    required this.controller,
    required this.focusNode,
    required this.messages,
    required this.child,
    this.alignEnd = false,
  });

  final Object id;
  final FieldMessageController controller;
  final FocusNode focusNode;
  final List<FieldMessage> messages;
  final bool alignEnd;
  final Widget child;

  @override
  State<FieldMessageAnchor> createState() => _FieldMessageAnchorState();
}

class _FieldMessageAnchorState extends State<FieldMessageAnchor> {
  final _box = GlobalKey();
  late _Entry _entry;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _entry = _Entry(widget.focusNode, _box, widget.alignEnd);
    widget.controller._attach(widget.id, _entry);
  }

  @override
  void didUpdateWidget(FieldMessageAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.id != widget.id ||
        oldWidget.focusNode != widget.focusNode) {
      oldWidget.controller._detach(oldWidget.id);
      _attach();
    }
    _entry.alignEnd = widget.alignEnd;
  }

  @override
  void dispose() {
    widget.controller._detach(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => widget.controller._enter(widget.id),
      onExit: (_) => widget.controller._exit(widget.id),
      child: _SizeReporter(
        key: _box,
        onSize: (size) => _entry.size = size,
        child: widget.child,
      ),
    );
  }
}

/// Tells where it was laid out: the popover is placed during a layout pass,
/// where a box may not read another box's size, only where it is.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({super.key, required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) => renderObject.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);

  ValueChanged<Size> onSize;

  @override
  void performLayout() {
    super.performLayout();
    onSize(size);
  }
}

/// Wraps the form that holds the anchors and draws the open popover over it.
///
/// The popover sits in the form's own subtree, so the scrolling body clips it
/// (it never reaches the title bar or the footer) and it moves with its field
/// as the body scrolls; one that would be clipped goes on the other side of
/// its field ([choosePopoverSide]).
class FieldMessageLayer extends StatefulWidget {
  const FieldMessageLayer({
    super.key,
    required this.controller,
    required this.messages,
    required this.child,
  });

  final FieldMessageController controller;

  /// What every field says, by the field's id. A field with nothing to say is
  /// absent or empty.
  final Map<Object, List<FieldMessage>> messages;
  final Widget child;

  @override
  State<FieldMessageLayer> createState() => _FieldMessageLayerState();
}

class _FieldMessageLayerState extends State<FieldMessageLayer> {
  final _stackKey = GlobalKey();
  ScrollPosition? _position;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.removeListener(_changed);
    _position = Scrollable.maybeOf(context)?.position?..addListener(_changed);
  }

  @override
  void didUpdateWidget(FieldMessageLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _position?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  Rect? _rectOf(Object id) {
    final box = widget.controller._entries[id]?.box.currentContext
        ?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final id = controller.wanted(widget.messages);
    Widget? popover;
    if (id != null) {
      popover = _popover(context, id, widget.messages[id]!);
    }
    controller._setShown(
      popover == null ? null : id,
      popover == null ? null : widget.messages[id],
    );
    return Stack(
      key: _stackKey,
      // The popover sits outside the form's own box.
      clipBehavior: Clip.none,
      children: [widget.child, ?popover],
    );
  }

  Widget? _popover(
    BuildContext context,
    Object id,
    List<FieldMessage> messages,
  ) {
    final entry = widget.controller._entries[id]!;
    final field = _rectOf(id);
    if (field == null) return null;
    final scrollBox = Scrollable.maybeOf(context)?.context.findRenderObject();
    final viewport = scrollBox is RenderBox && scrollBox.hasSize
        ? scrollBox.localToGlobal(Offset.zero) & scrollBox.size
        : Offset.zero & MediaQuery.sizeOf(context);
    final focusedId = widget.controller.focusedId;
    final size = popoverSize(context, messages);
    final side = choosePopoverSide(
      field: field,
      popover: size,
      viewport: viewport,
      alignEnd: entry.alignEnd,
      focused: focusedId == null || focusedId == id ? null : _rectOf(focusedId),
      ownFocus: focusedId == id,
    );
    // Whether it opens at all is decided here, from where things are now; on
    // which side, and where, the layout pass below decides again from where
    // they are in that very pass, so no frame paints it on a side the body
    // has just scrolled away from.
    if (side == null) return null;
    final scrollable = Scrollable.maybeOf(context);
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _PopoverLayout(
          stack: _stackKey,
          field: entry,
          focused: focusedId == null || focusedId == id
              ? null
              : widget.controller._entries[focusedId],
          ownFocus: focusedId == id,
          scrollable: scrollable,
          width: size.width,
        ),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: _PopoverBubble(messages: messages, width: size.width),
          ),
        ),
      ),
    );
  }
}

/// Puts the popover next to its field in the form's own coordinates, choosing
/// the side with the field's, the focused field's and the visible body's
/// places of this layout pass ([choosePopoverSide]). Only places are read,
/// never sizes: a box's size is its parent's to read while a layout runs, so
/// the sizes the fields reported at their own layout stand in for them.
class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout({
    required this.stack,
    required this.field,
    required this.focused,
    required this.ownFocus,
    required this.scrollable,
    required this.width,
  });

  final GlobalKey stack;
  final _Entry field;
  final _Entry? focused;
  final bool ownFocus;
  final ScrollableState? scrollable;
  final double width;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth: width, maxWidth: width);

  /// [entry]'s box in the stack's coordinates, or null while it is not there.
  Rect? _rectIn(RenderBox stackBox, _Entry entry) {
    final box = entry.box.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(stackBox),
      Offset.zero & entry.size,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final stackBox = stack.currentContext?.findRenderObject();
    final own = stackBox is RenderBox ? _rectIn(stackBox, field) : null;
    if (stackBox is! RenderBox || own == null) return Offset.zero;
    // The visible body: from where its scrolling box starts to the length of
    // its viewport, as wide as it takes (the form never reaches its sides).
    // The viewport itself, not the scrollable around it: nothing but offsets
    // lies between it and the form.
    final RenderObject? body = RenderAbstractViewport.maybeOf(stackBox);
    final top = body is RenderBox && body.attached
        ? MatrixUtils.transformPoint(
            body.getTransformTo(stackBox),
            Offset.zero,
          ).dy
        : own.top - 1e5;
    final viewport = Rect.fromLTWH(
      -1e5,
      top,
      2e5,
      scrollable?.position.viewportDimension ?? 2e5,
    );
    final side =
        choosePopoverSide(
          field: own,
          popover: childSize,
          viewport: viewport,
          alignEnd: field.alignEnd,
          focused: focused == null ? null : _rectIn(stackBox, focused!),
          ownFocus: ownFocus,
        ) ??
        PopoverSide.above;
    return Offset(
      field.alignEnd ? own.right - childSize.width : own.left,
      side == PopoverSide.above
          ? own.top - kPopoverGap - childSize.height
          : own.bottom + kPopoverGap,
    );
  }

  // The geometry it reads lives in render objects, so there is nothing
  // cheaper to compare.
  @override
  bool shouldRelayout(_PopoverLayout oldDelegate) => true;
}

/// A row of the popover: 16 px icon, 8 px gap, the text.
const double _iconSize = 16;
const double _iconGap = 8;
const double _padX = 12;
const double _padY = 8;
const double _rowGap = 4;
const double _border = 1;

/// The width the popover takes beside its text: border, padding, icon, gap.
const double _chrome = 2 * _border + 2 * _padX + _iconSize + _iconGap;

/// Line height of the rows: 12.5 on 18, as in the mockup.
const double _lineHeight = 18;

TextStyle _rowStyle(BuildContext context) => AppText.of(context).description
    .copyWith(
      color: Theme.of(context).colorScheme.onSurface,
      height: _lineHeight / 12.5,
    );

/// The size of the popover for [messages]: as wide as the longest message
/// needs between the field's 231 px and 320, every row whole.
///
/// Measured here, with the ambient style as the rows get it, because the
/// side it opens on depends on its height before it is built.
Size popoverSize(BuildContext context, List<FieldMessage> messages) {
  final style = DefaultTextStyle.of(context).style.merge(_rowStyle(context));
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  TextPainter painter(String text) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: scaler,
  );
  var wanted = 0.0;
  for (final m in messages) {
    final p = painter(m.text)..layout();
    wanted = math.max(wanted, p.width);
    p.dispose();
  }
  final width = (wanted.ceilToDouble() + _chrome).clamp(231.0, 320.0);
  var height = 2 * _border + 2 * _padY + _rowGap * (messages.length - 1);
  for (final m in messages) {
    final p = painter(m.text)..layout(maxWidth: width - _chrome);
    // The icon (1 px down, 16 high) is shorter than a line.
    height += math.max(p.height, _iconSize + 1);
    p.dispose();
  }
  return Size(width, height);
}

class _PopoverBubble extends StatelessWidget {
  const _PopoverBubble({required this.messages, required this.width});

  final List<FieldMessage> messages;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sc = AppStatusColors.of(context);
    final style = _rowStyle(context);
    return Container(
      key: const ValueKey('field-message-popover'),
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: _padX, vertical: _padY),
      decoration: BoxDecoration(
        color: sc.tooltipBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: sc.tooltipBorder, width: _border),
        boxShadow: [
          BoxShadow(
            // The theme's shadow colour, as the add dialog's popover uses
            // (UI-R-97): no fixed black.
            color: theme.colorScheme.shadow.withValues(
              alpha: theme.brightness == Brightness.light ? 0.14 : 0.35,
            ),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: _rowGap,
        children: [
          for (final m in messages)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    fieldMessageIcon(m.tone),
                    size: _iconSize,
                    color: fieldMessageColor(context, m.tone),
                  ),
                ),
                const SizedBox(width: _iconGap),
                Expanded(child: Text(m.text, style: style)),
              ],
            ),
        ],
      ),
    );
  }
}
