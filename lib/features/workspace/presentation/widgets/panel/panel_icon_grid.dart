import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/panel_icons.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import 'panel_icon_data.dart';

/// The curated icon set as a grid of round 40 px cells, six to a row: the
/// current icon sits in the primary container, every cell names its icon in a
/// tooltip, and a click or Enter / Space on a focused cell picks it. The arrow
/// keys move between the cells. Shared by the icon popover on a card and the
/// New Card form.
class PanelIconGrid extends StatefulWidget {
  const PanelIconGrid({
    super.key,
    required this.selected,
    required this.onPick,
    this.autofocus = false,
  });

  /// The key of the current icon; one the set does not hold marks no cell.
  final String selected;
  final ValueChanged<String> onPick;

  /// Puts the keyboard focus on the current cell when the grid appears and the
  /// keyboard is what is in use (a popover opened with a key); a mouse opens
  /// it with nothing focused.
  final bool autofocus;

  static const int columns = 6;
  static const double cell = 40;
  static const double gap = 4;

  /// The grid's width: six cells and five gaps.
  static const double width = columns * cell + (columns - 1) * gap;

  /// The grid's height for [count] icons.
  static double heightFor(int count) {
    final rows = (count / columns).ceil();
    return rows * cell + (rows - 1) * gap;
  }

  @override
  State<PanelIconGrid> createState() => _PanelIconGridState();
}

class _PanelIconGridState extends State<PanelIconGrid> {
  late final List<FocusNode> _nodes = [
    for (final i in kPanelIcons) FocusNode(debugLabel: 'panel icon ${i.key}'),
  ];

  @override
  void initState() {
    super.initState();
    if (!widget.autofocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !FocusRing.keyboardDriven) return;
      final at = kPanelIcons.indexWhere((i) => i.key == widget.selected);
      _nodes[at < 0 ? 0 : at].requestFocus();
    });
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final from = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (from < 0) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final step = key == LogicalKeyboardKey.arrowLeft
        ? -1
        : key == LogicalKeyboardKey.arrowRight
        ? 1
        : key == LogicalKeyboardKey.arrowUp
        ? -PanelIconGrid.columns
        : key == LogicalKeyboardKey.arrowDown
        ? PanelIconGrid.columns
        : 0;
    if (step == 0) return KeyEventResult.ignored;
    final to = from + step;
    // At an edge the key does nothing, and nothing leaves the grid.
    if (to >= 0 && to < _nodes.length) _nodes[to].requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final rows = (kPanelIcons.length / PanelIconGrid.columns).ceil();
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: SizedBox(
        width: PanelIconGrid.width,
        child: Column(
          spacing: PanelIconGrid.gap,
          children: [
            for (var r = 0; r < rows; r++)
              Row(
                spacing: PanelIconGrid.gap,
                children: [
                  for (
                    var c = 0;
                    c < PanelIconGrid.columns &&
                        r * PanelIconGrid.columns + c < kPanelIcons.length;
                    c++
                  )
                    _IconCell(
                      icon: kPanelIcons[r * PanelIconGrid.columns + c],
                      node: _nodes[r * PanelIconGrid.columns + c],
                      selected:
                          kPanelIcons[r * PanelIconGrid.columns + c].key ==
                          widget.selected,
                      onPick: widget.onPick,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _IconCell extends StatelessWidget {
  const _IconCell({
    required this.icon,
    required this.node,
    required this.selected,
    required this.onPick,
  });

  final PanelIconKey icon;
  final FocusNode node;
  final bool selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return CustomTooltip(
      message: icon.tooltip,
      // Beside the cell: above it the bubble would lie over the row above.
      placement: TooltipPlacement.right,
      child: SizedBox.square(
        dimension: PanelIconGrid.cell,
        child: RingFocus(
          radius: PanelIconGrid.cell / 2,
          outside: false,
          distance: 1,
          child: IconButton(
            key: ValueKey('panel-icon-${icon.key}'),
            focusNode: node,
            iconSize: 20,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(
              width: PanelIconGrid.cell,
              height: PanelIconGrid.cell,
            ),
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                backgroundColor: selected ? cs.primaryContainer : null,
                foregroundColor: selected ? cs.onPrimaryContainer : t.secondary,
              ),
            ),
            icon: Icon(panelIconData(icon.key)),
            onPressed: () => onPick(icon.key),
          ),
        ),
      ),
    );
  }
}
