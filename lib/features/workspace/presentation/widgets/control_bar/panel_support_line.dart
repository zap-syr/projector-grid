import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/library_support.dart';
import '../../../domain/panel_support.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'panel_cut_text.dart' show panelTextIsCut;

/// The amber line under a panel item that some selected projector does not
/// take, with those projectors in its tooltip. It is no Tab stop; a screen
/// reader hears the line and the whole tooltip.
class PanelSupportLine extends StatelessWidget {
  const PanelSupportLine({super.key, required this.note})
    : _top = topGap,
      _alignment = AlignmentDirectional.centerStart;

  /// The line at the right end of a field's label row instead of under a
  /// control (Scheduled Tasks).
  const PanelSupportLine.beside({super.key, required this.note})
    : _top = 0,
      _alignment = AlignmentDirectional.centerEnd;

  final PanelSupportNote note;
  final double _top;
  final AlignmentDirectional _alignment;

  /// Between the control and the line.
  static const double topGap = 6;
  static const double iconSize = 14;
  static const double iconGap = 6;
  static const double lineHeight = 16;

  static String _projector(PanelTarget t) =>
      projectorLabel(libraryModelLabel(t.model), t.address);

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final warning = AppStatusColors.of(context).warning;
    final style = t.caption.copyWith(
      color: warning,
      fontWeight: FontWeight.w600,
      height: lineHeight / t.caption.fontSize!,
    );
    final names = [
      for (final target in note.listed) _projector(target),
      if (note.more > 0) 'and ${note.more} more',
    ];
    return Padding(
      padding: EdgeInsets.only(top: _top),
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '${note.line}. ${note.heading} ${names.join(', ')}',
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cut = panelTextIsCut(
              context,
              note.line,
              style,
              constraints.maxWidth - iconSize - iconGap,
            );
            return Align(
              alignment: _alignment,
              child: CustomTooltip(
                // A shown tooltip is not redrawn for a new list, so a new
                // note gets a new one.
                key: ValueKey(note),
                message: cut ? note.line : note.heading,
                placement: TooltipPlacement.bottom,
                body: (context) =>
                    _List(heading: cut ? note.heading : null, names: names),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: iconSize,
                      color: warning,
                    ),
                    const SizedBox(width: iconGap),
                    Flexible(
                      child: Text(
                        note.line,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The projectors of the tooltip, one a line in mono. [heading] is set when
/// the tooltip's title had to be the cut line itself.
class _List extends StatelessWidget {
  const _List({required this.heading, required this.names});

  final String? heading;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (heading != null) Text(heading!, style: t.description),
        for (final name in names)
          Text(name, style: t.monoSmall.copyWith(height: 19 / 12)),
      ],
    );
  }
}
