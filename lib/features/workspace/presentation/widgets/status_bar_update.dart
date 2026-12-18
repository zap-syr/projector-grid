import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/status_bar_view.dart';
import '../../domain/update_check.dart';
import '../providers/osc_provider.dart';
import '../providers/update_provider.dart';
import '../providers/web_server_provider.dart';
import 'custom_tooltip.dart';
import 'status_bar_item.dart';
import 'update_dialog.dart';

/// The status bar's update entry and the divider after it, while a version is
/// found (and not skipped): *Update 2.2.0 available*, *Downloading update 45%*
/// or *Update 2.2.0 ready to install*. Absent otherwise. Its divider shows
/// only while the OSC or the Web item does; without them the divider before
/// Updated is the only one. A click opens the Software Update dialog on the
/// current state.
///
/// It sits in a slot as wide as the longest of its labels, with the item at
/// the slot's right edge, so a label that changes (and the percentage that
/// counts up) never moves what is left of it, and OSC, Web and Updated on its
/// right never move at all.
class StatusBarUpdate extends ConsumerWidget {
  const StatusBarUpdate({super.key, this.narrow = false});

  /// The icon and the version (or percentage) only.
  final bool narrow;

  /// The item's padding on each side, as [StatusBarItem] sets it.
  static double _padding(bool narrow) => narrow ? 6 : 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(updateStatusEntryProvider);
    // Its divider only separates it from the OSC and Web items; without
    // them the divider before Updated is the one.
    final servicesShown = statusBarShowsServices(
      osc: ref.watch(oscProvider),
      webRunning: ref.watch(webServerProvider),
    );
    if (entry == null) return const SizedBox.shrink();
    final state = ref.watch(updateProvider);
    final running = state.currentVersion;
    final current = running == null ? '' : shownVersion(running);
    final t = AppText.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    final v = entry.version;
    final downloading = entry.phase == UpdatePhase.downloading;
    final percent = downloading
        ? '${updatePercent(entry.progress ?? 0)}%'
        : null;

    final (label, icon, message, detail, footer) = switch (entry.phase) {
      UpdatePhase.downloading => (
        _Label('Downloading update ', percent!, ''),
        null,
        'Downloading Projector Grid $v',
        _downloaded(state),
        'Click to see the progress',
      ),
      // Installing reads as ready: the entry does not change under the
      // unsaved changes question.
      UpdatePhase.ready || UpdatePhase.installing => (
        _Label('Update ', v, ' ready to install'),
        Icons.restart_alt,
        'Projector Grid $v is ready to install',
        'Downloaded and checked',
        'Click to install',
      ),
      // Available, or a failed download of an offered version: the update is
      // still there to take.
      _ => (
        _Label('Update ', v, ' available'),
        Icons.arrow_circle_up,
        'Projector Grid $v is available',
        'You have $current. Nothing is downloaded.',
        "Click to see what's new and install",
      ),
    };

    final slot = _slotWidth(context, v);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        SizedBox(
          key: const ValueKey('status-update-slot'),
          width: slot,
          child: Align(
            alignment: Alignment.centerRight,
            child: StatusBarItem(
              key: const ValueKey('status-update'),
              narrow: narrow,
              onTap: () => _open(context, ref, state),
              tooltip: message,
              tooltipDetail: detail,
              tooltipBody: (_) => TooltipFooter(footer),
              semanticLabel: label.text,
              children: [
                _Glyph(icon: icon, progress: entry.progress, color: primary),
                Text.rich(label.span(narrow, _boldStyle(t)), maxLines: 1),
              ],
            ),
          ),
        ),
        if (servicesShown) const StatusBarDivider(),
      ],
    );
  }

  /// Opens the dialog on the current state. After a failed install the file
  /// is checked first, so the dialog opens on Ready (or Available when the
  /// file is gone) and never shows the error card for a frame.
  static Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    UpdateState state,
  ) async {
    if (state.phase == UpdatePhase.error &&
        state.failure?.stage == UpdateStage.install) {
      final handled = await ref
          .read(updateProvider.notifier)
          .reopenAfterInstallError();
      // A second click while the first checks the file opens nothing.
      if (!handled || !context.mounted) return;
    }
    if (context.mounted) await showUpdateDialog(context);
  }

  /// `11.2 MB of 24.6 MB`, or the part alone when the size is not known.
  static String _downloaded(UpdateState state) {
    final total = state.total ?? state.offer?.asset.size;
    return total == null
        ? formatMegabytes(state.received)
        : '${formatMegabytes(state.received)} of ${formatMegabytes(total)}';
  }

  /// The version or the percentage, as the bar's counts are: `body`, w600,
  /// primary, tabular figures.
  static TextStyle _boldStyle(AppText t) => t.body.copyWith(
    fontWeight: FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// The width of the item with the longest label it ever has for [version]:
  /// the widest of the three labels (the narrow bar: the version or `100%`),
  /// measured from the same spans the label is drawn with, in the bar's own
  /// text style.
  double _slotWidth(BuildContext context, String version) {
    final style = DefaultTextStyle.of(context).style
        .merge(AppText.of(context).description);
    final bold = _boldStyle(AppText.of(context));
    double width(_Label label) {
      final painter = TextPainter(
        text: TextSpan(style: style, children: [label.span(narrow, bold)]),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    final widest = [
      _Label('Update ', version, ' available'),
      _Label('Downloading update ', '100%', ''),
      _Label('Update ', version, ' ready to install'),
    ];
    final text = widest.map(width).reduce((a, b) => a > b ? a : b);
    // Padding on both sides, the 14 px icon and the gap after it.
    return text + 2 * _padding(narrow) + 14 + 6;
  }
}

/// The entry's words around the one value that is bold: the version, or the
/// percentage. The narrow bar shows the value alone.
class _Label {
  const _Label(this.before, this.value, this.after);

  final String before;
  final String value;
  final String after;

  /// The full label as plain text, for the semantics.
  String get text => '$before$value$after';

  InlineSpan span(bool narrow, TextStyle bold) => narrow
      ? TextSpan(text: value, style: bold)
      : TextSpan(
          children: [
            TextSpan(text: before),
            TextSpan(text: value, style: bold),
            TextSpan(text: after),
          ],
        );
}

/// The 14 px icon of the entry, or while downloading a ring that shows the
/// value and nothing else: no spinning, no animation.
class _Glyph extends StatelessWidget {
  const _Glyph({
    required this.icon,
    required this.progress,
    required this.color,
  });

  final IconData? icon;
  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 14,
    child: icon == null
        ? Padding(
            padding: const EdgeInsets.all(1),
            child: CircularProgressIndicator(
              value: progress ?? 0,
              strokeWidth: 2,
              color: color,
              backgroundColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest,
            ),
          )
        : Icon(icon, size: 14, color: color),
  );
}
