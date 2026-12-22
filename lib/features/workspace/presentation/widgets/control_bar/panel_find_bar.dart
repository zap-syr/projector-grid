import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/ambient_text_width.dart';
import '../common/dialog_parts.dart';
import 'control_bar_parts.dart';

/// The find bar's field: a 36 px pill under the tab row, in a 44 px band (8 px
/// of air above it). The count sits inside the field before the close button;
/// its slot is as wide as the widest label, so the text room does not change
/// as the count does.
class PanelFindBar extends StatelessWidget {
  const PanelFindBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.count,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// `2 results`; null while the query is empty.
  final String? count;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  /// The band: 8 px of air and the field.
  static const double height = 44;
  static const double fieldHeight = 36;
  static const double _topGap = 8;

  /// The search icon's slot, and the close button's round face (icons are 18).
  static const double iconSlot = 39;
  static const double closeFace = 32;

  /// The longest label the count can take, for the slot's width: a four digit
  /// count is as far as a panel goes.
  static const _widest = ['No results', '8888 results'];

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final slotWidth = [
      for (final label in _widest) ambientTextWidth(context, label, t.caption),
    ].reduce((a, b) => a > b ? a : b);
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ControlBarMetrics.gutter,
          _topGap,
          ControlBarMetrics.gutter,
          0,
        ),
        child: FocusTraversalGroup(
          policy: WidgetOrderTraversalPolicy(),
          child: TextField(
            key: const ValueKey('panel-find-field'),
            controller: controller,
            focusNode: focusNode,
            style: plainFieldStyle,
            onChanged: onChanged,
            decoration: dialogFieldDecoration(
              context,
              hintText: 'Search all pages',
              prefixIcon: Icons.search,
              pill: true,
              height: fieldHeight,
              prefixSlotWidth: iconSlot,
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: slotWidth,
                      child: Text(
                        count ?? '',
                        key: const ValueKey('panel-find-count'),
                        maxLines: 1,
                        textAlign: TextAlign.end,
                        style: t.caption,
                      ),
                    ),
                    const SizedBox(width: 2),
                    FieldSlotButton(
                      key: const ValueKey('panel-find-close'),
                      tooltip: 'Close search',
                      icon: Icons.close,
                      iconSize: 18,
                      faceSize: closeFace,
                      ringInside: true,
                      slotWidth: closeFace,
                      slotHeight: fieldHeight,
                      onPressed: onClose,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Holds the find bar's band: it grows from nothing to the bar's 44 px, the
/// bar sliding in from the top, and pushes what is below it down; closing
/// does the same backwards. Nothing above it moves. Closed, the bar is not in
/// the tree, so it has no focus stop.
class PanelFindSlot extends StatefulWidget {
  const PanelFindSlot({
    super.key,
    required this.open,
    required this.child,
    this.onClosed,
  });

  final bool open;

  /// Called once the band has slid shut.
  final VoidCallback? onClosed;
  final Widget child;

  /// How long the band takes to open or close.
  static const Duration duration = Duration(milliseconds: 180);

  @override
  State<PanelFindSlot> createState() => _PanelFindSlotState();
}

class _PanelFindSlotState extends State<PanelFindSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: PanelFindSlot.duration,
    value: widget.open ? 1 : 0,
  );
  late final Animation<double> _size = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      // The bar leaves the tree once it has closed, and its semantics come
      // back once it is whole.
      final settled =
          status == AnimationStatus.dismissed ||
          status == AnimationStatus.completed;
      if (settled && mounted) setState(() {});
      if (status == AnimationStatus.dismissed && mounted) {
        widget.onClosed?.call();
      }
    });
  }

  @override
  void didUpdateWidget(PanelFindSlot old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    widget.open ? _controller.forward() : _controller.reverse();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.open && _controller.isDismissed) return const SizedBox.shrink();
    return SizeTransition(
      sizeFactor: _size,
      // The bar is aligned to the bottom of the growing band, so it appears
      // to slide down from the top.
      alignment: Alignment.bottomCenter,
      // Clipped while it grows, the field's parts are outside what shows: not
      // for a screen reader until the band is whole.
      child: ExcludeSemantics(
        excluding: !_controller.isCompleted,
        child: widget.child,
      ),
    );
  }
}
