import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import 'answer_guard.dart';
import 'control_bar_parts.dart';
import 'panel_cut_text.dart';

/// The bar under the cards while the panel is edited: why the buttons do not
/// send, and Done. It stands below the scrolling body, not over it, so the
/// last card, the fade and the zone that scrolls a drag all end above it.
class PanelEditBar extends StatefulWidget {
  const PanelEditBar({
    super.key,
    required this.doneFocusNode,
    required this.onDone,
  });

  /// Done has the focus as Edit mode starts.
  final FocusNode doneFocusNode;
  final VoidCallback onDone;

  static const double height = 56;

  @override
  State<PanelEditBar> createState() => _PanelEditBarState();
}

class _PanelEditBarState extends State<PanelEditBar> {
  /// Where Done was last pressed with the pointer.
  var _pressedAt = Offset.zero;

  void _done() {
    // The bar goes and a card that sends again takes its place: the second
    // click of a double click must not press what is there now.
    if (!FocusRing.keyboardDriven) absorbSecondClick(context, _pressedAt);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: SizedBox(
        height: PanelEditBar.height,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ControlBarMetrics.gutter,
          ),
          child: Row(
            children: [
              Expanded(
                // A screen reader's stop of its own, not a part of the panel.
                child: Semantics(
                  container: true,
                  child: PanelCutText(
                    'Nothing is sent while editing',
                    marked: false,
                    style: t.description,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Listener(
                onPointerDown: (event) => _pressedAt = event.position,
                child: RingFocus(
                  radius: commandButtonRadius,
                  child: FilledButton(
                    key: const ValueKey('panel-edit-done'),
                    focusNode: widget.doneFocusNode,
                    style: RingFocus.style(
                      sendButtonStyle(
                        context,
                        primary: true,
                        padding: const EdgeInsets.only(left: 14, right: 18),
                      ),
                    ),
                    onPressed: _done,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check),
                        SizedBox(width: 6),
                        Text(
                          'Done',
                          maxLines: 1,
                          semanticsLabel: 'Done editing the panel',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
