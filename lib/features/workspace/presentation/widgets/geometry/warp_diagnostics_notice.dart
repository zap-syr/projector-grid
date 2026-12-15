import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../providers/warp_diagnostics_provider.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';

/// Height of the strip in every state.
const double warpDiagnosticsNoticeHeight = 36;

const String _noticeText = 'Free Grid is not available for this model yet';
const String _saveLabel = 'Save diagnostics...';
const String _readingLabel = 'Reading';

/// The strip under the Geometry dialog's mode tiles for a model whose free
/// grid table format the app does not understand: says so and offers to save
/// what the projector's free grid memories hold, as a file for the developer.
/// Fills the width it is given.
class WarpDiagnosticsNotice extends ConsumerWidget {
  const WarpDiagnosticsNotice({super.key, required this.nodeId});

  final String nodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return WarpDiagnosticsStrip(
      state: ref.watch(warpDiagnosticsProvider(nodeId)),
      onSave: () => ref.read(warpDiagnosticsProvider(nodeId).notifier).save(),
    );
  }
}

/// The strip for a given state; [WarpDiagnosticsNotice] feeds it from the
/// provider.
class WarpDiagnosticsStrip extends StatelessWidget {
  const WarpDiagnosticsStrip({
    super.key,
    required this.state,
    required this.onSave,
  });

  final WarpDiagnosticsState state;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final failed = state is WarpDiagnosticsFailed;
    final reading = state is WarpDiagnosticsReading;
    // While the save dialog waits for the operator nothing is read: the
    // button is off with its own label, no spinner.
    final choosing = state is WarpDiagnosticsChoosing;
    // The reason stays; the result is added to it, so after a save the
    // operator still sees why the tile is missing. No full stop, as the
    // footers have none.
    final message = switch (state) {
      WarpDiagnosticsSaved(:final fileName) =>
        '$_noticeText, diagnostics saved to $fileName',
      WarpDiagnosticsFailed(:final message) =>
        '$_noticeText, could not save diagnostics: $message',
      _ => _noticeText,
    };
    final color = failed ? cs.error : t.secondary;
    final textStyle = t.description.copyWith(color: color);

    return SizedBox(
      height: warpDiagnosticsNoticeHeight,
      child: Row(
        children: [
          Icon(
            failed ? Icons.error_outline : Icons.info_outline,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final line = Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyle,
                );
                // Measured with the ambient style: the line is cut short
                // only when it does not fit, and then the whole text is in
                // a tooltip.
                final painter = TextPainter(
                  text: TextSpan(
                    text: message,
                    style: DefaultTextStyle.of(context).style.merge(textStyle),
                  ),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1,
                )..layout(maxWidth: constraints.maxWidth);
                final cut = painter.didExceedMaxLines;
                painter.dispose();
                return cut
                    ? CustomTooltip(
                        message: message,
                        placement: TooltipPlacement.top,
                        maxWidth: 420,
                        child: line,
                      )
                    : line;
              },
            ),
          ),
          const SizedBox(width: 8),
          RingFocus(
            // The theme's compact density takes 8 px off the 32: the face is
            // 24 px.
            radius: 12,
            child: TextButton(
              onPressed: reading || choosing ? null : onSave,
              style: RingFocus.style(
                TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  // No end padding: the label ends on the right edge of the
                  // mode tiles above and the cards below.
                  padding: const EdgeInsetsDirectional.only(start: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  splashFactory: NoSplash.splashFactory,
                ),
              ),
              // The longest label laid out invisibly under the real one sets
              // the width, so the button never changes size.
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: Text(_saveLabel),
                  ),
                  if (reading)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: t.disabled,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(_readingLabel),
                      ],
                    )
                  else
                    const Text(_saveLabel),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
