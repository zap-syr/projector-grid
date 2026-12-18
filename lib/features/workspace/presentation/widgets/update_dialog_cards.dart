import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/external_links.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/update_check.dart';
import '../providers/update_provider.dart';
import 'about_dialog.dart';
import 'common/dialog_parts.dart';
import 'common/ring_focus.dart';

/// The headline and the one line under it in the update dialog's state line.
class UpdateSummary {
  const UpdateSummary(this.headline, this.line, {this.isError = false});

  final String headline;
  final String line;

  /// The line is the reason of a failure, in the error colour.
  final bool isError;
}

/// What the state line says for [phase]. [current] is the running version
/// without its build number, null while it is not known yet.
UpdateSummary updateSummary(
  UpdateState state,
  UpdatePhase phase,
  String? current,
) {
  final offer = state.offer;
  final size = offer?.asset.size;
  switch (phase) {
    case UpdatePhase.idle:
    case UpdatePhase.checking:
      return UpdateSummary(
        'Checking for updates',
        current == null ? '' : 'You have Projector Grid $current',
      );
    case UpdatePhase.upToDate:
      return UpdateSummary(
        'Projector Grid is up to date',
        '$current is the latest version',
      );
    case UpdatePhase.available:
      return UpdateSummary(
        'Projector Grid ${offer!.version} is available',
        'You have $current.'
            '${size == null ? '' : ' Download size ${formatMegabytes(size)}.'}',
      );
    case UpdatePhase.downloading:
      return UpdateSummary(
        'Downloading ${offer!.version}',
        'You can keep working, the app installs nothing yet',
      );
    // Installing keeps the words of ready: the unsaved changes question can
    // still send it back, and the line must not flicker.
    case UpdatePhase.ready:
    case UpdatePhase.installing:
      return UpdateSummary(
        'Ready to install ${offer!.version}',
        'Downloaded and checked${size == null ? '' : ', ${formatMegabytes(size)}'}',
      );
    case UpdatePhase.error:
      final failure = state.failure!;
      return UpdateSummary(
        switch (failure.stage) {
          UpdateStage.check => 'Could not check for updates',
          UpdateStage.download =>
            offer == null
                ? 'Could not download the update'
                : 'Could not download ${offer.version}',
          UpdateStage.install =>
            offer == null
                ? 'Could not install the update'
                : 'Could not install ${offer.version}',
        },
        updateFailureSentence(failure),
        isError: true,
      );
  }
}

/// The update dialog's card for [phase]: the [DialogCard] and its content.
/// Only the content changes between states, the card's frame is the dialog's.
class UpdateCardBody extends StatelessWidget {
  const UpdateCardBody({
    super.key,
    required this.state,
    required this.phase,
    required this.current,
  });

  final UpdateState state;
  final UpdatePhase phase;
  final String? current;

  @override
  Widget build(BuildContext context) => switch (phase) {
    // Its own card: the focus ring goes around it, outside its clip.
    UpdatePhase.available => _AvailableCard(state.offer!),
    _ => DialogCard(child: _content()),
  };

  Widget _content() => switch (phase) {
    UpdatePhase.idle || UpdatePhase.checking => const _CheckingCard(),
    UpdatePhase.upToDate => _UpToDateCard(
      current: current!,
      checkedAt: state.lastCheckedAt,
    ),
    UpdatePhase.available => throw StateError('built by the card itself'),
    UpdatePhase.downloading => _DownloadingCard(state),
    UpdatePhase.ready || UpdatePhase.installing => const _ReadyCard(),
    UpdatePhase.error => _ErrorCard(
      current: current!,
      dmgFallback: state.failure?.reason == UpdateFailureReason.notWritable,
    ),
  };
}

class _CheckingCard extends StatelessWidget {
  const _CheckingCard();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        const SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        Text(
          'Asking GitHub for the latest release',
          style: AppText.of(context).description,
        ),
      ],
    ),
  );
}

class _UpToDateCard extends StatelessWidget {
  const _UpToDateCard({required this.current, required this.checkedAt});

  final String current;
  final DateTime? checkedAt;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DialogIconTile(
            Icons.check,
            iconColor: AppStatusColors.of(context).success,
          ),
          const SizedBox(height: 12),
          Text(
            'You have the latest version',
            style: t.body.copyWith(fontWeight: FontWeight.w600),
          ),
          if (checkedAt != null) ...[
            const SizedBox(height: 2),
            Text(
              'Checked today at ${formatClock(checkedAt!)}',
              style: t.caption,
            ),
          ],
          const SizedBox(height: 10),
          RingFocus(
            radius: RingFocus.buttonRadius,
            child: TextButton.icon(
              style: RingFocus.style(),
              iconAlignment: IconAlignment.end,
              onPressed: () =>
                  openInBrowser(AppAboutDialog.releaseNotesUrl(current)),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text("What's new in $current"),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvailableCard extends StatefulWidget {
  const _AvailableCard(this.offer);

  final UpdateOffer offer;

  @override
  State<_AvailableCard> createState() => _AvailableCardState();
}

class _AvailableCardState extends State<_AvailableCard> {
  /// The notes' own, so the keyboard scrolls them from the card's one Tab
  /// stop.
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'release notes');

  /// Whether the notes are longer than their viewport, from the body.
  var _overflows = false;

  /// How far an arrow key moves the notes: about two lines.
  static const double _lineStep = 48;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Arrows, Page Up and Down, Home and End scroll the notes, which no
  /// widget in them takes focus to do.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if ((event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final position = _scroll.position;
    final page = position.viewportDimension * 0.9;
    final key = event.logicalKey;
    final target = key == LogicalKeyboardKey.arrowDown
        ? position.pixels + _lineStep
        : key == LogicalKeyboardKey.arrowUp
        ? position.pixels - _lineStep
        : key == LogicalKeyboardKey.pageDown
        ? position.pixels + page
        : key == LogicalKeyboardKey.pageUp
        ? position.pixels - page
        : key == LogicalKeyboardKey.home
        ? position.minScrollExtent
        : key == LogicalKeyboardKey.end
        ? position.maxScrollExtent
        : null;
    if (target == null) return KeyEventResult.ignored;
    position.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offer;
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final published = offer.release.publishedAt;
    // One Tab stop for the whole card, ringed on its outer edge (clear of
    // the scrollbar), and only while there is something to scroll.
    return RingFocus(
      radius: DialogCard.radius,
      child: Focus(
        focusNode: _focus,
        canRequestFocus: _overflows,
        skipTraversal: !_overflows,
        onKeyEvent: _onKey,
        child: DialogCard(child: _card(t, cs, offer, published)),
      ),
    );
  }

  Widget _card(
    AppText t,
    ColorScheme cs,
    UpdateOffer offer,
    DateTime? published,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "What's new in ${offer.version}",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.label,
                  ),
                ),
                if (published != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    'Released ${formatReleaseDate(published)}',
                    style: t.caption,
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
        Expanded(
          child: DialogScrollBody(
            controller: _scroll,
            onOverflowChanged: (overflows) =>
                setState(() => _overflows = overflows),
            padding: const EdgeInsets.all(16),
            child: offer.notes.isEmpty
                ? Text('This release has no notes.', style: t.description)
                : _Notes(offer.notes),
          ),
        ),
      ],
    );
  }
}

/// The release notes as plain blocks: a heading, a bullet with a hanging dot
/// and a paragraph each, as the feed's Markdown reads without its markers.
class _Notes extends StatelessWidget {
  const _Notes(this.blocks);

  final List<ReleaseNoteBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        for (final (i, block) in blocks.indexed)
          switch (block.kind) {
            ReleaseNoteKind.heading => Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: Text(
                block.text,
                style: t.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            ReleaseNoteKind.bullet => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A drawn dot, level with the first line of the text.
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 10, left: 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cs.onSurfaceVariant,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 4),
                  ),
                ),
                Expanded(child: Text(block.text, style: t.body)),
              ],
            ),
            ReleaseNoteKind.paragraph => Text(block.text, style: t.body),
          },
      ],
    );
  }
}

class _DownloadingCard extends StatelessWidget {
  const _DownloadingCard(this.state);

  final UpdateState state;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final asset = state.offer!.asset;
    final progress = state.progress;
    final total = state.total ?? asset.size;
    final tabular = t.description.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    asset.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.monoSmall,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  progress == null ? '' : '${updatePercent(progress)}%',
                  style: t.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: cs.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              total == null
                  ? formatMegabytes(state.received)
                  : '${formatMegabytes(state.received)} of '
                        '${formatMegabytes(total)}',
              style: tabular,
            ),
            const SizedBox(height: 14),
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
            const SizedBox(height: 14),
            Text(
              'Checked against its SHA-256 checksum when the download ends.',
              style: t.caption,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadyCard extends StatelessWidget {
  const _ReadyCard();

  /// The height of each row of what the install does.
  static const double rowHeight = 60;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rows = [
      (
        Icons.restart_alt,
        'The app closes, installs and starts again',
        'Unsaved changes are asked about first',
      ),
      (
        // The icon the app uses for a projector everywhere.
        Icons.videocam_outlined,
        'Projectors keep running',
        'Nothing is sent to them during the update',
      ),
      (
        Icons.pause_circle_outline,
        'Polling, OSC and Web Access stop',
        'Until Projector Grid is back, about a minute',
      ),
      if (defaultTargetPlatform != TargetPlatform.macOS)
        (
          Icons.shield_outlined,
          'Windows asks for permission',
          'Accept the prompt, or nothing is installed',
        ),
    ];
    return DialogScrollBody(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            _ReadyRow(icon: row.$1, title: row.$2, description: row.$3),
          ],
        ],
      ),
    );
  }
}

class _ReadyRow extends StatelessWidget {
  const _ReadyRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return SizedBox(
      height: _ReadyCard.rowHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            DialogIconTile(icon, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(fontWeight: FontWeight.w500),
                  ),
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.description,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.current, required this.dmgFallback});

  final String current;

  /// The app cannot replace itself here: the card says to drag it in from
  /// the downloaded disk image.
  final bool dmgFallback;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DialogIconTile(Icons.cloud_off, muted: true),
            const SizedBox(height: 12),
            Text(
              'Nothing has changed',
              style: t.body.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              dmgFallback
                  ? 'Projector Grid $current keeps running. Open the '
                        'downloaded DMG and drag the app to Applications.'
                  : 'Projector Grid $current keeps running. The release page '
                        'on GitHub has the installers too.',
              textAlign: TextAlign.center,
              style: t.description,
            ),
          ],
        ),
      ),
    );
  }
}
