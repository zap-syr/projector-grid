import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';

/// A unit as the setup tables show it: its name over its model and IP in
/// mono, so a run of one model still tells its rows apart. The two lines go
/// in a tooltip when the column cuts either.
class NetworkProjectorCell extends StatelessWidget {
  const NetworkProjectorCell({
    super.key,
    required this.name,
    required this.model,
    required this.ip,
    this.dim = false,
    this.extraDetail,
  });

  final String name;
  final String model;
  final String? ip;

  /// A third line for the tooltip only (the MAC, once its column is left out
  /// for room): the tooltip is then on whether or not the cell is cut.
  final String? extraDetail;

  /// A row that is not acted on (not set up, already in the project).
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final nameStyle = t.body.copyWith(
      fontWeight: dim ? FontWeight.w500 : FontWeight.w600,
      color: dim ? t.tertiary : null,
    );
    final detailStyle = dim
        ? t.monoSmall.copyWith(color: t.tertiary)
        : t.monoSmall;
    final address = ip;
    final detail = address == null ? model : '$model  $address';
    return LayoutBuilder(
      builder: (context, box) {
        bool cut(String text, TextStyle style) {
          final painter = TextPainter(
            // The ambient style first, as the Text below gets it.
            text: TextSpan(
              text: text,
              style: DefaultTextStyle.of(context).style.merge(style),
            ),
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: box.maxWidth);
          final exceeded = painter.didExceedMaxLines;
          painter.dispose();
          return exceeded;
        }

        return CustomTooltip(
          message: name,
          detail: extraDetail == null ? detail : '$detail\n$extraDetail',
          maxWidth: 340,
          enabled:
              extraDetail != null ||
              cut(name, nameStyle) ||
              cut(detail, detailStyle),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: nameStyle,
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detailStyle,
              ),
            ],
          ),
        );
      },
    );
  }
}
