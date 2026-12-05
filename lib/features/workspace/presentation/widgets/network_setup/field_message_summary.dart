import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_network_summary.dart';
import '../common/dialog_parts.dart';

/// The summary of a form's field problems, in a cell of fixed size (the
/// width it is given, 64 px high) that holds the form's help text while no
/// field has a problem: the same frame in every state, text at the bottom of
/// the cell, at most three lines, cut with a tooltip beyond that.
///
/// A screen reader hears it as one polite live region, so a new count is
/// announced once.
class FieldMessageSummary extends StatelessWidget {
  const FieldMessageSummary({
    super.key,
    required this.summary,
    required this.help,
  });

  /// The cell's height: the label, its gap and a field above it.
  static const double height = 64;

  final ProblemSummary? summary;

  /// What the cell says while [summary] is null.
  final String help;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final summary = this.summary;
    final Widget content;
    if (summary == null) {
      content = FieldHelp(help, maxLines: 3);
    } else {
      final color = summary.tone == ProblemSummaryTone.error
          ? cs.error
          : AppStatusColors.of(context).warning;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                summary.tone == ProblemSummaryTone.error
                    ? Icons.error_outline
                    : Icons.warning_amber_rounded,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  summary.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.label.copyWith(color: color),
                ),
              ),
            ],
          ),
          FieldHelp(summary.detail, maxLines: 2),
        ],
      );
    }
    return MergeSemantics(
      child: Semantics(
        liveRegion: true,
        child: SizedBox(
          key: const ValueKey('configure-net-summary'),
          height: height,
          child: Align(alignment: Alignment.bottomLeft, child: content),
        ),
      ),
    );
  }
}
