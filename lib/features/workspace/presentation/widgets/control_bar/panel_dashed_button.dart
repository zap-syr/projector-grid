import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/dashed_border.dart';
import '../common/ring_focus.dart';

/// The dashed pill that adds something in Edit mode: `Add command` at the end
/// of a card, `New card` after the last one. Null [onPressed] shows it
/// disabled, in its final place.
class PanelDashedButton extends StatelessWidget {
  const PanelDashedButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.height = 36,
    this.radius,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double height;

  /// The corner radius; a full pill (half the height) unless given.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final radius = this.radius ?? height / 2;
    return DashedBorder(
      color: enabled ? cs.outline : cs.onSurface.withValues(alpha: 0.12),
      radius: radius,
      child: SizedBox(
        height: height,
        child: RingFocus(
          radius: radius,
          child: TextButton.icon(
            style: RingFocus.style(
              TextButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(radius),
                ),
                minimumSize: Size.fromHeight(height),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                textStyle: AppText.of(context).body
                    .copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
          ),
        ),
      ),
    );
  }
}
