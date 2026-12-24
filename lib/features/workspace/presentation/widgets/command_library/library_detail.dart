import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/custom_command.dart';
import '../../../domain/library_search.dart';
import '../../../domain/library_support.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../../domain/panel_send.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/scroll_fade.dart';
import '../common/segmented_tabs.dart';
import '../control_bar/control_bar_parts.dart';
import '../control_bar/panel_item_view.dart';
import 'library_show_as.dart';

/// The id of the throw-away item the preview draws.
const String kLibraryPreviewItemId = 'library-preview';

/// The item the preview draws for [entry]: what `Add to panel` would add, with
/// a number for a Value, and never stored.
PanelItem libraryPreviewItem(
  LibraryEntry entry,
  PanelShow show, [
  PanelSend send = PanelSend.withSet,
]) => isRawCommandEntry(entry)
    ? const PanelItem(
        id: kLibraryPreviewItemId,
        raw: CustomCommand(
          id: kLibraryPreviewItemId,
          name: 'Your command',
          command: 'Command text',
        ),
      )
    : PanelItem(
        id: kLibraryPreviewItemId,
        entry: entry.id,
        show: show,
        send: send,
        // A number, or a slider would have no thumb and not look like one.
        value: switch (entry.kind) {
          ValueKind(:final start) => start,
          _ => null,
        },
      );

/// The right pane: what the picked entry is, how the project and the panel
/// stand with it, `Show as` for a Choice or a Value, `Send` for a Value, and
/// the preview of the item as the panel would draw it.
class LibraryDetail extends StatelessWidget {
  const LibraryDetail({
    super.key,
    required this.entry,
    required this.support,
    required this.placements,
    required this.show,
    required this.onShow,
    required this.send,
    required this.onSend,
    required this.cardTitle,
    required this.cardIcon,
    this.width = boardWidth,
  });

  /// The pane's width in the 980 px dialog.
  static const double boardWidth = 352;

  final double width;

  /// What the pane keeps free around its content.
  static const EdgeInsets padding = EdgeInsets.fromLTRB(16, 18, 16, 12);

  /// Null while the list is empty.
  final LibraryEntry? entry;
  final LibrarySupport support;

  /// `Page / Card` for every card that holds the entry.
  final List<String> placements;
  final PanelShow show;
  final ValueChanged<PanelShow> onShow;
  final PanelSend send;
  final ValueChanged<PanelSend> onSend;

  /// The target card as the preview's header shows it.
  final String cardTitle;
  final IconData cardIcon;

  @override
  Widget build(BuildContext context) {
    final entry = this.entry;
    return Container(
      width: width,
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: entry == null
          ? Center(
              child: Text(
                'Pick a command to see it here',
                key: const ValueKey('library-detail-empty'),
                textAlign: TextAlign.center,
                style: AppText.of(context).description,
              ),
            )
          : ScrollFade(
              child: FocusClearOfFade(
                child: SingleChildScrollView(
                  padding: padding,
                  child: _body(context, entry),
                ),
              ),
            ),
    );
  }

  Widget _body(BuildContext context, LibraryEntry entry) {
    final t = AppText.of(context);
    final status = AppStatusColors.of(context);
    final raw = isRawCommandEntry(entry);
    final kind = libraryKindLabel(entry);
    // Nothing is known about a string the user types, so no project lines.
    final projectLine = raw ? null : support.projectLine;
    final notOn = raw ? null : support.notOnLine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          entry.name,
          key: const ValueKey('library-detail-name'),
          style: t.dialogTitle,
        ),
        const SizedBox(height: 2),
        Text(
          '${entry.category.label}, $kind',
          key: const ValueKey('library-detail-kind'),
          style: t.caption,
        ),
        const SizedBox(height: 8),
        Text(entry.description, style: t.description),
        if (entry.dangerous) ...[
          const SizedBox(height: 12),
          Container(
            key: const ValueKey('library-detail-danger'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: status.warning),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: status.warning,
                  ),
                ),
                Expanded(
                  child: Text(
                    'Always asks before sending: it changes the installation.',
                    style: t.description.copyWith(color: t.primary),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            // No check when no projector has it; the line below says which.
            if (projectLine != null)
              _Line(
                key: const ValueKey('library-detail-project'),
                icon: support.supported == 0
                    ? Icons.remove_circle_outline
                    : Icons.check_circle_outline,
                color: support.supported == 0 ? t.tertiary : status.success,
                text: projectLine,
              ),
            if (notOn != null)
              _Line(
                key: const ValueKey('library-detail-not-on'),
                icon: Icons.warning_amber_rounded,
                color: status.warning,
                text: notOn,
              ),
            // A raw command is added again and again, so "on the panel" has
            // no meaning for it.
            if (!raw)
              _Line(
                key: const ValueKey('library-detail-panel'),
                icon: Icons.info_outline,
                color: t.tertiary,
                text: placements.isEmpty
                    ? 'Not on the panel yet'
                    : 'On the panel: ${placements.join(', ')}',
              ),
          ],
        ),
        if (libraryLooks(context, entry) case final looks?) ...[
          const SizedBox(height: 14),
          Text('Show as', style: t.label),
          const SizedBox(height: 6),
          SegmentedTabs<PanelShow>(
            key: const ValueKey('library-show-as'),
            selected: show,
            onChanged: onShow,
            tabs: [
              SegmentedTab(value: looks.first.$1, label: looks.first.$2),
              SegmentedTab(
                value: looks.second.$1,
                label: looks.second.$2,
                enabled: looks.hint == null,
              ),
            ],
          ),
          const SizedBox(height: 6),
          _ReservedHint(
            id: 'library-show-as-hint',
            text: looks.hint,
            longest: kLibraryTooManyOptionsHint,
          ),
        ],
        if (panelAtOnceOffered(entry)) ...[
          const SizedBox(height: 14),
          Text('Send', style: t.label),
          const SizedBox(height: 6),
          SegmentedTabs<PanelSend>(
            key: const ValueKey('library-send'),
            selected: send,
            onChanged: onSend,
            tabs: const [
              SegmentedTab(value: PanelSend.withSet, label: 'With Set'),
              SegmentedTab(value: PanelSend.atOnce, label: 'At once'),
            ],
          ),
          const SizedBox(height: 6),
          _ReservedHint(
            id: 'library-send-hint',
            text: send == PanelSend.atOnce ? kAtOnceHint : null,
            longest: kAtOnceHint,
          ),
        ],
        const SizedBox(height: 14),
        Text('How it looks on the panel', style: t.label),
        const SizedBox(height: 6),
        ControlBarCard(
          key: const ValueKey('library-preview'),
          icon: cardIcon,
          title: cardTitle,
          trailing: SizedBox.square(
            dimension: 32,
            child: Icon(Icons.expand_less, size: 18, color: t.secondary),
          ),
          // Inert: nothing in it takes a click or the focus, so it sends
          // nothing and does not change the panel's picks.
          child: IgnorePointer(
            child: ExcludeFocus(
              child: ExcludeSemantics(
                child: PanelItemView(
                  item: libraryPreviewItem(entry, show, send),
                  narrow: width < boardWidth,
                  preview: true,
                ),
              ),
            ),
          ),
        ),
        // Last, so nothing above it moves with the picked entry.
        if (entry.hint != null) ...[
          const SizedBox(height: 12),
          _Line(
            key: const ValueKey('library-detail-hint'),
            icon: Icons.info_outline,
            color: t.tertiary,
            text: entry.hint!,
          ),
        ],
      ],
    );
  }
}

/// A line of the detail's list: a 16 px icon and the text beside it.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: color),
        ),
        Expanded(child: Text(text, style: AppText.of(context).description)),
      ],
    );
  }
}

/// The line under `Show as` (why the second look is off) or `Send` (what the
/// picked one means), else nothing, with the room of [longest] kept either way.
class _ReservedHint extends StatelessWidget {
  const _ReservedHint({
    required this.id,
    required this.text,
    required this.longest,
  });

  /// The key of the text.
  final String id;
  final String? text;
  final String longest;

  @override
  Widget build(BuildContext context) {
    final style = AppText.of(context).caption;
    return Stack(
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text(longest, style: style),
        ),
        if (text != null) Text(text!, key: ValueKey(id), style: style),
      ],
    );
  }
}
