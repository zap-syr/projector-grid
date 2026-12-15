import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'common/key_caps.dart';

enum TooltipPlacement {
  top,
  bottom,

  /// Beside the anchor with no arrow, for a line of a menu: above or below
  /// it the bubble would cover the neighbouring lines.
  right,
}

/// The app's tooltip: a raised surface with an arrow to its anchor, a title
/// line, an optional [detail] line and an optional [shortcut] in key caps.
/// [warning] gives it an amber border and title with a warning icon.
///
/// Transparent to the mouse pointer via [IgnorePointer]. Placed above the
/// anchor by default, below with [TooltipPlacement.bottom], clamped to the
/// window horizontally. On the other side when the asked one has no room for
/// it and the other has more. [TooltipPlacement.right] goes to the anchor's
/// right, or its left when that side has more room.
class CustomTooltip extends StatefulWidget {
  final String message;
  final String? detail;

  /// Keys shown as caps right of the title, e.g. `['Ctrl', 'L']`.
  final List<String>? shortcut;
  final bool warning;
  final Widget child;
  final TooltipPlacement placement;

  /// Lines under [detail] (a list of projectors, a footer), built only
  /// while the tooltip is shown: a `Consumer` in it watches its providers
  /// only then.
  final WidgetBuilder? body;

  /// The widest the bubble gets; a table of keys needs more than the
  /// default.
  final double maxWidth;

  /// False hides the tooltip and keeps it from showing (a button whose menu
  /// is open: the tooltip would cover the menu).
  final bool enabled;

  /// True keeps the tooltip shown with no pointer over it: the button has
  /// keyboard focus and a keyboard has no hover.
  final bool pinned;

  /// True keeps the bubble inside the enclosing dialog's edges (a button at
  /// the dialog's edge), not just inside the window.
  final bool insideDialog;

  /// True hides the bubble on a pointer press and keeps it hidden until the
  /// pointer leaves the child (a button whose value the bubble would cover
  /// while it is held).
  final bool hideOnPress;

  /// True sets [message] in Plex Mono: it is a projector's model and address.
  final bool monoMessage;

  const CustomTooltip({
    super.key,
    required this.message,
    required this.child,
    this.detail,
    this.shortcut,
    this.warning = false,
    this.placement = TooltipPlacement.top,
    this.body,
    this.maxWidth = _maxBubbleWidth,
    this.enabled = true,
    this.pinned = false,
    this.insideDialog = false,
    this.hideOnPress = false,
    this.monoMessage = false,
  });

  @override
  State<CustomTooltip> createState() => _CustomTooltipState();
}

class _CustomTooltipState extends State<CustomTooltip> {
  final _key = GlobalKey();
  OverlayEntry? _entry;

  /// Whether the pointer is over the child.
  bool _hovering = false;

  /// A press hid the bubble ([CustomTooltip.hideOnPress]); it stays hidden
  /// until the pointer leaves.
  bool _pressed = false;

  void _show() {
    if (_entry != null || !mounted || !widget.enabled || _pressed) return;
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final position = box.localToGlobal(Offset.zero);
    final size = box.size;
    final bounds = widget.insideDialog ? _dialogBounds() : null;

    _entry = OverlayEntry(
      builder: (_) => CustomMultiChildLayout(
        delegate: _TooltipLayoutDelegate(
          anchorPosition: position,
          anchorSize: size,
          placement: widget.placement,
          bounds: bounds,
        ),
        children: [
          LayoutId(
            id: _TooltipSlot.bubble,
            child: IgnorePointer(
              child: TooltipBubble(
                message: widget.message,
                detail: widget.detail,
                shortcut: widget.shortcut,
                warning: widget.warning,
                body: widget.body,
                maxWidth: widget.maxWidth,
                monoMessage: widget.monoMessage,
              ),
            ),
          ),
          // Both arrows are built: the delegate sizes the one that fits the
          // side the bubble ends up on (it flips when there is no room) and
          // gives the other no size.
          LayoutId(
            id: _TooltipSlot.arrowDown,
            child: IgnorePointer(
              child: _TooltipArrow(pointsDown: true, warning: widget.warning),
            ),
          ),
          LayoutId(
            id: _TooltipSlot.arrowUp,
            child: IgnorePointer(
              child: _TooltipArrow(pointsDown: false, warning: widget.warning),
            ),
          ),
        ],
      ),
    );
    Overlay.of(context).insert(_entry!);
  }

  /// The global rect of the enclosing [Dialog]'s surface (its Material, not
  /// the inset around it), or null outside a dialog.
  Rect? _dialogBounds() {
    Element? dialog;
    context.visitAncestorElements((e) {
      if (e.widget is Dialog) {
        dialog = e;
        return false;
      }
      return true;
    });
    RenderBox? surface;
    void find(Element e) {
      if (surface != null) return;
      final ro = e.renderObject;
      if (e != dialog &&
          (ro is RenderPhysicalShape || ro is RenderPhysicalModel)) {
        surface = ro as RenderBox;
        return;
      }
      e.visitChildren(find);
    }

    final d = dialog;
    if (d == null) return null;
    d.visitChildren(find);
    final s = surface;
    if (s == null || !s.attached || !s.hasSize) return null;
    return s.localToGlobal(Offset.zero) & s.size;
  }

  void _hide() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void didUpdateWidget(CustomTooltip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pinned != oldWidget.pinned) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.pinned) {
          _show();
        } else if (!_hovering) {
          _hide();
        }
      });
    }
    if (!widget.enabled && _entry != null) {
      // Not while building: the overlay is rebuilt by the removal.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.enabled) _hide();
      });
    }
    // A tooltip that changes while shown (Copy's "Copied 42 events") is
    // redrawn with the new text instead of keeping the old one.
    if (_entry != null &&
        (oldWidget.message != widget.message ||
            oldWidget.detail != widget.detail)) {
      final entry = _entry!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_entry == entry) entry.markNeedsBuild();
      });
    }
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      key: _key,
      onEnter: (_) {
        _hovering = true;
        _show();
      },
      onExit: (_) {
        _hovering = false;
        _pressed = false;
        if (!widget.pinned) _hide();
      },
      child: widget.hideOnPress
          ? Listener(
              onPointerDown: (_) {
                _pressed = true;
                _hide();
              },
              child: widget.child,
            )
          : widget.child,
    );
  }
}

const double _maxBubbleWidth = 260;
const double _radius = 9;
const Size _arrowSize = Size(12, 6);

/// The tooltip's body without the arrow; public so other overlays (the
/// quick status popover) can share the surface.
class TooltipBubble extends StatelessWidget {
  const TooltipBubble({
    super.key,
    required this.message,
    this.detail,
    this.shortcut,
    this.warning = false,
    this.body,
    this.maxWidth = _maxBubbleWidth,
    this.monoMessage = false,
  });

  final String message;
  final String? detail;
  final List<String>? shortcut;
  final bool warning;
  final WidgetBuilder? body;
  final double maxWidth;
  final bool monoMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sc = AppStatusColors.of(context);
    final titleColor = warning ? sc.warning : cs.onSurface;
    final text = AppText.of(context);
    final title = Text(
      message,
      style: (monoMessage ? text.mono : text.label).copyWith(
        color: titleColor,
        height: 1.3,
      ),
    );
    final shortcut = this.shortcut;
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: sc.tooltipBackground,
          borderRadius: BorderRadius.circular(_radius),
          border: Border.all(color: warning ? sc.warning : sc.tooltipBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: theme.brightness == Brightness.light ? 0.14 : 0.35,
              ),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (warning) ...[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 14,
                    color: sc.warning,
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(child: title),
                if (shortcut != null && shortcut.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  KeyCaps(shortcut, small: true),
                ],
              ],
            ),
            if (detail != null) ...[
              const SizedBox(height: 2),
              Text(
                detail!,
                style: AppText.of(context).description.copyWith(height: 1.35),
              ),
            ],
            if (body case final body?) ...[
              const SizedBox(height: 2),
              Builder(builder: body),
            ],
          ],
        ),
      ),
    );
  }
}

/// A tooltip line with a value in mono and its name: `10.0.1.13  PT-RQ35K`
/// in the Offline list, `10.0.0.31  Operator` in the Web one.
class TooltipRow extends StatelessWidget {
  const TooltipRow({super.key, required this.mono, required this.text});

  final String mono;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          Text(mono, style: t.monoSmall.copyWith(color: t.primary)),
          Flexible(child: Text(text, style: t.description)),
        ],
      ),
    );
  }
}

/// A tooltip's quiet last line, such as what a click does.
class TooltipFooter extends StatelessWidget {
  const TooltipFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(text, style: t.description.copyWith(color: t.tertiary)),
    );
  }
}

class _TooltipArrow extends StatelessWidget {
  const _TooltipArrow({required this.pointsDown, required this.warning});

  final bool pointsDown;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final sc = AppStatusColors.of(context);
    return CustomPaint(
      size: _arrowSize,
      painter: _ArrowPainter(
        pointsDown: pointsDown,
        fill: sc.tooltipBackground,
        border: warning ? sc.warning : sc.tooltipBorder,
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter({
    required this.pointsDown,
    required this.fill,
    required this.border,
  });

  final bool pointsDown;
  final Color fill;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    // The arrow overlaps the bubble's 1 px border so the fill hides it there
    // and only the two slanted sides carry the border colour.
    final w = size.width;
    final h = size.height;
    final tipY = pointsDown ? h : 0.0;
    final baseY = pointsDown ? -1.0 : h + 1;
    final path = Path()
      ..moveTo(0, baseY)
      ..lineTo(w / 2, tipY)
      ..lineTo(w, baseY)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    final edge = Path()
      ..moveTo(0, baseY)
      ..lineTo(w / 2, tipY)
      ..lineTo(w, baseY);
    canvas.drawPath(
      edge,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.pointsDown != pointsDown || old.fill != fill || old.border != border;
}

// ── Layout delegate ───────────────────────────────────────────────────────────

enum _TooltipSlot { bubble, arrowDown, arrowUp }

/// Lays out bubble and arrow together: once the bubble is clamped to the
/// window edge, the arrow still has to point at the anchor's centre, which a
/// single-child layout can't hand to its child. The bubble goes to the other
/// side of the anchor when the asked side has no room for it and the other
/// has more.
class _TooltipLayoutDelegate extends MultiChildLayoutDelegate {
  final Offset anchorPosition;
  final Size anchorSize;
  final TooltipPlacement placement;

  static const double _margin = 8.0;
  static const double _gap = 4.0;

  // Beside a menu line: past the menu's own inset and border.
  static const double _sideGap = 12.0;

  /// The dialog surface the bubble stays inside horizontally; null clamps to
  /// the window only. Not used by [TooltipPlacement.right].
  final Rect? bounds;

  _TooltipLayoutDelegate({
    required this.anchorPosition,
    required this.anchorSize,
    required this.placement,
    this.bounds,
  });

  @override
  void performLayout(Size size) {
    final bubble = layoutChild(
      _TooltipSlot.bubble,
      BoxConstraints(maxWidth: (bounds?.width ?? size.width) - _margin * 2),
    );

    if (placement == TooltipPlacement.right) {
      // No arrow beside the anchor.
      for (final slot in [_TooltipSlot.arrowDown, _TooltipSlot.arrowUp]) {
        layoutChild(slot, BoxConstraints.tight(Size.zero));
        positionChild(slot, Offset.zero);
      }
      final roomRight =
          size.width - (anchorPosition.dx + anchorSize.width) - _sideGap;
      final roomLeft = anchorPosition.dx - _sideGap;
      final toRight = roomRight >= bubble.width || roomRight >= roomLeft;
      final x = toRight
          ? anchorPosition.dx + anchorSize.width + _sideGap
          : anchorPosition.dx - _sideGap - bubble.width;
      final y = anchorPosition.dy + anchorSize.height / 2 - bubble.height / 2;
      positionChild(
        _TooltipSlot.bubble,
        Offset(
          x.clamp(
            _margin,
            (size.width - bubble.width - _margin).clamp(
              _margin,
              double.infinity,
            ),
          ),
          y.clamp(
            _margin,
            (size.height - bubble.height - _margin).clamp(
              _margin,
              double.infinity,
            ),
          ),
        ),
      );
      return;
    }

    final centerX = anchorPosition.dx + anchorSize.width / 2;
    final minLeft = (bounds?.left ?? 0) + _margin;
    final maxLeft = (bounds?.right ?? size.width) - bubble.width - _margin;
    final left = (centerX - bubble.width / 2).clamp(
      minLeft,
      maxLeft < minLeft ? minLeft : maxLeft,
    );
    // The room each side of the anchor has for the arrow and the bubble.
    final roomAbove = anchorPosition.dy - _gap - _arrowSize.height - _margin;
    final roomBelow =
        size.height -
        (anchorPosition.dy + anchorSize.height) -
        _gap -
        _arrowSize.height -
        _margin;
    var above = placement == TooltipPlacement.top;
    final asked = above ? roomAbove : roomBelow;
    final other = above ? roomBelow : roomAbove;
    if (bubble.height > asked && other > asked) above = !above;
    final arrow = above ? _TooltipSlot.arrowDown : _TooltipSlot.arrowUp;
    layoutChild(arrow, BoxConstraints.tight(_arrowSize));
    final unused = above ? _TooltipSlot.arrowUp : _TooltipSlot.arrowDown;
    layoutChild(unused, BoxConstraints.tight(Size.zero));
    positionChild(unused, Offset.zero);
    final arrowTop = above
        ? anchorPosition.dy - _gap - _arrowSize.height
        : anchorPosition.dy + anchorSize.height + _gap;
    var bubbleTop = above
        ? arrowTop - bubble.height
        : arrowTop + _arrowSize.height;
    // When neither side has the room, the bubble at least stays in the window.
    bubbleTop = bubbleTop.clamp(
      _margin,
      (size.height - bubble.height - _margin).clamp(_margin, double.infinity),
    );
    positionChild(_TooltipSlot.bubble, Offset(left, bubbleTop));

    // Keep the arrow off the bubble's rounded corners.
    final minArrow = left + _radius;
    final arrowLeft = (centerX - _arrowSize.width / 2).clamp(
      minArrow,
      (left + bubble.width - _radius - _arrowSize.width).clamp(
        minArrow,
        double.infinity,
      ),
    );
    positionChild(arrow, Offset(arrowLeft, arrowTop));
  }

  @override
  bool shouldRelayout(_TooltipLayoutDelegate old) =>
      old.anchorPosition != anchorPosition ||
      old.anchorSize != anchorSize ||
      old.placement != placement ||
      old.bounds != bounds;
}
