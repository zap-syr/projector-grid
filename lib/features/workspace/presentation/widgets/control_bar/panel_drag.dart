import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';

/// What a card's handle carries.
class PanelCardDrag {
  final String cardId;
  final String label;

  const PanelCardDrag(this.cardId, this.label);
}

/// What an item's handle carries.
class PanelItemDrag {
  final String itemId;
  final String label;

  const PanelItemDrag(this.itemId, this.label);
}

/// The grip of a card or an item in Edit mode: dragging it carries [data] to
/// a [PanelDropZone]. The handle is a mouse affordance; the keyboard moves
/// cards and items with their menus. The scroll view under it scrolls while
/// the pointer is near its edge.
class PanelDragHandle<T extends Object> extends StatefulWidget {
  const PanelDragHandle({
    super.key,
    required this.data,
    required this.label,
    required this.height,
    this.onDraggingChanged,
  });

  final T data;

  /// What the pointer carries: the name of the card or the item.
  final String label;
  final double height;

  /// Told when the drag starts and when it ends, however it ends.
  final ValueChanged<bool>? onDraggingChanged;

  /// The handle's width, the same in a card header and on an item.
  static const double width = 24;

  @override
  State<PanelDragHandle<T>> createState() => _PanelDragHandleState<T>();
}

class _PanelDragHandleState<T extends Object>
    extends State<PanelDragHandle<T>> {
  EdgeDraggingAutoScroller? _scroller;

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  void _start() {
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable != null) {
      _scroller = EdgeDraggingAutoScroller(scrollable, velocityScalar: 20);
    }
    widget.onDraggingChanged?.call(true);
  }

  /// How near an edge of the list the pointer starts it scrolling: the scroller
  /// scrolls when this rect crosses the edge, so it is the reach of the zone.
  static const double _scrollZone = 40;

  void _update(DragUpdateDetails details) {
    _scroller?.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: details.globalPosition,
        width: 24,
        height: 2 * _scrollZone,
      ),
    );
  }

  void _end() {
    _scroller?.stopAutoScroll();
    _scroller = null;
    if (mounted) widget.onDraggingChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final grip = SizedBox(
      width: PanelDragHandle.width,
      height: widget.height,
      child: Icon(Icons.drag_indicator, size: 16, color: t.tertiary),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Draggable<T>(
        data: widget.data,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        maxSimultaneousDrags: 1,
        onDragStarted: _start,
        onDragUpdate: _update,
        onDragEnd: (_) => _end(),
        feedback: _Feedback(label: widget.label),
        child: grip,
      ),
    );
  }
}

/// How strong the source of a drag is drawn while it is carried: in place, the
/// same rect, so the list shows it once on the pointer and a ghost where it
/// stands.
const double kDragSourceOpacity = 0.4;

/// What the pointer carries while a card or an item is dragged: its name on a
/// raised pill in the menu surface, level with the pointer and a little right
/// of it. Never below it: the pill would run off the window's bottom edge when
/// the pointer is down there to scroll the list.
class _Feedback extends StatelessWidget {
  const _Feedback({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return FractionalTranslation(
      // Half its own height up, whatever the label's line height makes it.
      translation: const Offset(0, -0.5),
      child: Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Material(
          color: cs.surfaceContainerHigh,
          elevation: 4,
          shadowColor: cs.shadow,
          // A pill: the radius is half the height, whatever the label.
          shape: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The place a list of cards or items takes drops: while a [T] is dragged over
/// it, a primary line shows where it would land (between two entries, or after
/// the last), and a drop calls [onDrop] with the place the entry takes in the
/// list once it is out of it. An entry dropped where it already stands does
/// nothing.
///
/// [builder] draws the list and gives each entry's GlobalKey from [keyFor]:
/// the zone finds the entries' rects through them, so the pointer anywhere in
/// the zone (a gap, the header, an Add button) means the nearest place. The
/// key keeps an entry's state when it moves. [highlight] is true while the
/// drag is over a zone that has no visible entry to draw a line against (an
/// empty or a folded card).
class PanelDropZone<T extends Object> extends StatefulWidget {
  const PanelDropZone({
    super.key,
    required this.ids,
    required this.idOf,
    required this.onDrop,
    required this.builder,
    this.gap = 12,
  });

  /// The ids of the entries the zone holds, in order.
  final List<String> ids;
  final String Function(T data) idOf;

  /// Called with the dragged data and the index it takes in the list once it
  /// is out of it.
  final void Function(T data, int index) onDrop;
  final Widget Function(
    BuildContext context,
    GlobalKey Function(String id) keyFor,
    bool highlight,
  )
  builder;

  /// The space between two entries: the line sits in the middle of it.
  final double gap;

  @override
  State<PanelDropZone<T>> createState() => _PanelDropZoneState<T>();
}

class _PanelDropZoneState<T extends Object> extends State<PanelDropZone<T>> {
  final Map<String, GlobalKey> _keys = {};
  final _zoneKey = GlobalKey();

  /// Where the line is drawn (an index into [PanelDropZone.ids]); null while
  /// nothing is over the zone.
  int? _index;

  GlobalKey _keyFor(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  RenderBox? _box(GlobalKey key) {
    final object = key.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize && object.attached
        ? object
        : null;
  }

  /// The index in the list the pointer at [global] stands for: before the
  /// first entry whose middle is below it, else after the last.
  int _indexAt(Offset global) {
    final ids = widget.ids;
    for (var i = 0; i < ids.length; i++) {
      final box = _box(_keyFor(ids[i]));
      if (box == null) continue;
      final middle = box.localToGlobal(Offset(0, box.size.height / 2)).dy;
      if (global.dy < middle) return i;
    }
    return ids.length;
  }

  /// The line's top, in the zone's own coordinates, or null with no visible
  /// entry to draw against.
  Rect? _lineRect(int index) {
    final zone = _box(_zoneKey);
    if (zone == null) return null;
    RenderBox? at(int i) =>
        i >= 0 && i < widget.ids.length ? _box(_keyFor(widget.ids[i])) : null;
    final next = at(index);
    final previous = at(index - 1);
    final double y;
    final Rect reference;
    if (next != null) {
      reference = next.localToGlobal(Offset.zero) & next.size;
      y = reference.top - widget.gap / 2;
    } else if (previous != null) {
      reference = previous.localToGlobal(Offset.zero) & previous.size;
      y = reference.bottom + widget.gap / 2;
    } else {
      return null;
    }
    final origin = zone.localToGlobal(Offset.zero);
    return Rect.fromLTWH(
      reference.left - origin.dx,
      y - origin.dy - 1,
      reference.width,
      2,
    );
  }

  void _move(DragTargetDetails<T> d) {
    final index = _indexAt(d.offset);
    if (index != _index) setState(() => _index = index);
  }

  void _drop(DragTargetDetails<T> d) {
    final index = _indexAt(d.offset);
    setState(() => _index = null);
    final from = widget.ids.indexOf(widget.idOf(d.data));
    final to = from >= 0 && from < index ? index - 1 : index;
    if (from == to) return;
    widget.onDrop(d.data, to);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Keys of entries that are gone are let go.
    _keys.removeWhere((id, _) => !widget.ids.contains(id));
    final index = _index;
    final line = index == null ? null : _lineRect(index);
    return DragTarget<T>(
      onWillAcceptWithDetails: (_) => true,
      onMove: _move,
      onLeave: (_) => setState(() => _index = null),
      onAcceptWithDetails: _drop,
      builder: (context, candidates, rejected) => Stack(
        key: _zoneKey,
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.builder(context, _keyFor, index != null && line == null),
          if (line != null)
            Positioned.fromRect(
              rect: line,
              child: IgnorePointer(
                child: DecoratedBox(
                  key: const ValueKey('panel-drop-line'),
                  decoration: BoxDecoration(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
