import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/arrange_grid_plan.dart';
import '../../../domain/card_layout.dart';
import '../common/dialog_parts.dart';
import '../projector_card.dart' show projectorCardFill;

/// The live picture of the grid in the Arrange in Grid dialog: a frame that
/// never changes size and scales the grid down to fit it. [addressParts] is
/// the last part of each projector's address, in the order the grid fills.
class ArrangeGridPreview extends StatelessWidget {
  const ArrangeGridPreview({
    super.key,
    required this.plan,
    required this.addressParts,
  });

  final ArrangeGridPlan plan;
  final List<String> addressParts;

  @override
  Widget build(BuildContext context) {
    final scale = plan.previewScale;
    final labels = plan.previewLabels;
    final grid = plan.size;
    final cardW = kCardWidth * scale;
    final cardH = kCardHeight * scale;
    // Centred in the frame: the 8 px clear on every side is the fit area's.
    final left = (kPreviewFrame.width - grid.width * scale) / 2;
    final top = (kPreviewFrame.height - grid.height * scale) / 2;
    final stepX = (kCardWidth + plan.horizontalGap) * scale;
    final stepY = (kCardHeight + plan.verticalGap) * scale;
    return SizedBox(
      key: const ValueKey('arrange-preview-frame'),
      width: kPreviewFrame.width,
      height: kPreviewFrame.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DialogSurfaces.of(context).editor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            children: [
              for (var i = 0; i < plan.placed; i++)
                Positioned(
                  left: left + (i % plan.columns) * stepX,
                  top: top + (i ~/ plan.columns) * stepY,
                  width: cardW,
                  height: cardH,
                  child: _PreviewCard(
                    number: i + 1,
                    address: i < addressParts.length ? addressParts[i] : '',
                    labels: labels,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One card of the preview. The label sizes do not scale with the card.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.number,
    required this.address,
    required this.labels,
  });

  final int number;
  final String address;
  final PreviewLabels labels;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    // Light: the lightest card body, so a card stands off the frame, which
    // has the darker body's colour. Dark: the card's own body.
    final cardFill = projectorCardFill(cs);
    final fill = cs.brightness == Brightness.light
        ? cardFill.top
        : cardFill.bottom;
    if (labels == PreviewLabels.none) {
      // The cards' own border colour, so a wall of plain rectangles reads as
      // the same cards drawn small.
      return DecoratedBox(
        decoration: BoxDecoration(
          color: cs.outlineVariant,
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }
    final numberStyle = t.caption.copyWith(
      color: t.secondary,
      fontWeight: FontWeight.w600,
      height: 1,
    );
    if (labels == PreviewLabels.numberOnly) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: cs.outlineVariant),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Center(child: Text('$number', style: numberStyle)),
      );
    }
    final header = Color.alphaBlend(
      AppStatusColors.of(context).success.withValues(alpha: 0.16),
      fill,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(6),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 14,
              color: header,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.centerLeft,
              child: Text(
                '$number',
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: numberStyle,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(5, 0, 5, 4),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(
                    address,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: t.monoSmall.copyWith(color: t.primary, height: 1),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
