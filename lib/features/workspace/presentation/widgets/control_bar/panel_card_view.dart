import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_search.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../panel/panel_icon_data.dart';
import 'control_bar_parts.dart';
import 'panel_cut_text.dart';
import 'panel_edit_card.dart';
import 'panel_edit_scope.dart';
import 'panel_item_view.dart';

/// A card of the panel as it looks outside Edit mode: the control bar's card
/// with the card's icon, its title and a fold chevron. A click on the header
/// folds it to that row (saved in the panel) and sends nothing.
///
/// A card the find bar found ([PanelCardView.found]) is the same card with the
/// page's name before its title, no fold chevron and only the items found.
class PanelCardView extends ConsumerWidget {
  const PanelCardView({super.key, required this.card}) : result = null;

  /// A card of the find bar's results.
  PanelCardView.found({super.key, required PanelSearchResult this.result})
    : card = result.card;

  final PanelCard card;
  final PanelSearchResult? result;

  /// The fold chevron is a 32 px circle in a 30 px header row.
  static const double chevronSize = 32;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = result;
    if (found != null) return _foundCard(context, found);
    if (PanelEditScope.of(context)) return PanelEditCard(card: card);
    final t = AppText.of(context);
    void toggle() => ref
        .read(commandPanelProvider.notifier)
        .edit((p) => setCardCollapsed(p, card.id, !card.collapsed));
    final count = card.items.length;
    return DialogCard(
      key: ValueKey('panel-card-${card.id}'),
      padding: const EdgeInsets.all(ControlBarMetrics.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The whole row folds; the chevron is the row's keyboard stop and
          // takes its own click first.
          _FoldHeader(
            key: ValueKey('panel-fold-${card.id}'),
            tintKey: ValueKey('panel-header-tint-${card.id}'),
            onTap: toggle,
            child: Row(
              children: [
                DialogIconTile(panelIconData(card.icon), size: 30),
                const SizedBox(width: 10),
                Expanded(child: PanelCutText(card.title, style: t.cardTitle)),
                if (card.collapsed) ...[
                  Text(
                    count == 1 ? '1 item' : '$count items',
                    style: t.caption,
                  ),
                  const SizedBox(width: 6),
                ],
                SizedBox(
                  width: chevronSize,
                  child: OverflowBox(
                    maxHeight: chevronSize,
                    child: PanelFoldButton(
                      key: ValueKey('panel-chevron-${card.id}'),
                      folded: card.collapsed,
                      onPressed: toggle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!card.collapsed) ...[
            const SizedBox(height: ControlBarMetrics.headerGap),
            if (card.items.isEmpty)
              Text(
                'No commands',
                key: ValueKey('panel-card-empty-${card.id}'),
                style: t.description,
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: ControlBarMetrics.settingGap,
                children: [
                  for (final item in card.items)
                    PanelItemView(
                      key: ValueKey('panel-item-${item.id}'),
                      item: item,
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// A card of the find bar's results: `Page / Card` in the header (the page in
/// the secondary colour, the title in the primary one), the found items below.
/// Its controls are the panel's own, so they send the same way.
Widget _foundCard(BuildContext context, PanelSearchResult found) {
  final t = AppText.of(context);
  final card = found.card;
  return DialogCard(
    key: ValueKey('panel-found-card-${card.id}'),
    padding: const EdgeInsets.all(ControlBarMetrics.cardPadding),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _FoldHeaderState._height,
          child: Row(
            children: [
              DialogIconTile(panelIconData(card.icon), size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: PanelCutText(
                  card.title,
                  key: ValueKey('panel-found-title-${card.id}'),
                  style: t.cardTitle,
                  // Above the first result it would cover the search field.
                  placement: TooltipPlacement.bottom,
                  lead: '${found.page.name} / ',
                  leadStyle: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: t.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: ControlBarMetrics.headerGap),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ControlBarMetrics.settingGap,
          children: [
            for (final item in found.items)
              PanelItemView(key: ValueKey('panel-item-${item.id}'), item: item),
          ],
        ),
      ],
    ),
  );
}

/// The 30 px header row of a card: a click anywhere on it folds the card, and
/// the whole row takes a hover and a press tint. The tint is a plain fill that
/// changes at once (no ink, no animation), so a rebuild never fades it in
/// from nothing.
class _FoldHeader extends StatefulWidget {
  const _FoldHeader({
    super.key,
    required this.tintKey,
    required this.onTap,
    required this.child,
  });

  final Key tintKey;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_FoldHeader> createState() => _FoldHeaderState();
}

class _FoldHeaderState extends State<_FoldHeader> {
  static const double _height = 30;
  static const double _radius = 8;

  var _hovered = false;
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final fill = _pressed
        ? onSurface.withValues(alpha: 0.12)
        : _hovered
        ? onSurface.withValues(alpha: 0.08)
        : Colors.transparent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: DecoratedBox(
          key: widget.tintKey,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(_radius),
          ),
          child: SizedBox(height: _height, child: widget.child),
        ),
      ),
    );
  }
}

/// The chevron at the right of a card header: up while the card is open,
/// turned down once it is folded.
class PanelFoldButton extends StatelessWidget {
  const PanelFoldButton({
    super.key,
    required this.folded,
    required this.onPressed,
  });

  final bool folded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return CustomTooltip(
      message: folded ? 'Expand' : 'Collapse',
      child: SizedBox.square(
        dimension: PanelCardView.chevronSize,
        child: RingFocus(
          radius: PanelCardView.chevronSize / 2,
          child: IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(
              width: PanelCardView.chevronSize,
              height: PanelCardView.chevronSize,
            ),
            visualDensity: VisualDensity.standard,
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: t.secondary,
              ),
            ),
            icon: Icon(folded ? Icons.expand_more : Icons.expand_less),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
