import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/panel_file.dart';
import '../../../domain/panel_import.dart';
import '../../../domain/panel_import_words.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/panel_file_provider.dart';
import '../../providers/project_provider.dart' show projectFileName;
import '../common/confirm_dialog.dart';
import '../common/dialog_parts.dart';
import '../common/mode_tile.dart';
import '../control_bar/panel_cut_text.dart';
import '../dialog_title_bar.dart';
import '../network_setup/activation_key_guard.dart';
import '../network_setup/press_lock.dart';
import 'panel_icon_data.dart';

/// The icons of the import and the export of the panel.
const IconData kPanelImportIcon = Icons.file_download_outlined;
const IconData kPanelExportIcon = Icons.file_upload_outlined;

/// Shows what is in [file], which was read from [path], and asks whether its
/// pages are added to the panel or replace it. True once one of them is done;
/// [at] names the copy a replace saves.
Future<bool> showPanelImportDialog(
  BuildContext context, {
  required String path,
  required PanelFile file,
  required DateTime at,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _PanelImportDialog(path: path, file: file, at: at),
    ) ??
    false;

enum _Way { add, replace }

class _PanelImportDialog extends ConsumerStatefulWidget {
  const _PanelImportDialog({
    required this.path,
    required this.file,
    required this.at,
  });

  final String path;
  final PanelFile file;
  final DateTime at;

  @override
  ConsumerState<_PanelImportDialog> createState() => _PanelImportDialogState();
}

class _PanelImportDialogState extends ConsumerState<_PanelImportDialog> {
  /// Always the one that takes nothing away, until the user picks.
  var _way = _Way.add;

  /// Why the last press of the button changed nothing.
  String? _failure;

  /// Runs from the moment of opening: the second click of a double click in
  /// the system's file window lands here. And again after each press.
  late final PressLock _lock;

  /// The Enter that chose the file may still be down.
  final _guard = ActivationKeyGuard();
  final _action = FocusNode(debugLabel: 'import panel button');
  final _scroll = ScrollController();

  /// One instance: a pick does not build every row of a big file again.
  late final Widget _contents = _FileContents(file: widget.file);

  /// Esc has answered; a second event before the route is gone pops nothing.
  var _escaped = false;

  @override
  void initState() {
    super.initState();
    _lock = PressLock(locked: true);
    _guard
      ..attach()
      ..record();
    _focusWithoutTiles();
  }

  @override
  void dispose() {
    _lock.dispose();
    _guard.detach();
    _action.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The selected tile has the focus as the dialog opens. With an empty panel
  /// there is none, or it is gone (the panel was emptied from somewhere else):
  /// then the button takes it.
  void _focusWithoutTiles() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !ref.read(commandPanelProvider).isBlank) return;
        // On another button it stays there.
        if (FocusScope.of(context).focusedChild == null) _action.requestFocus();
      });

  void _cancel() {
    if (_lock.locked) return;
    Navigator.of(context).pop(false);
  }

  void _pick(_Way way) {
    if (_lock.locked || way == _way) return;
    setState(() {
      _way = way;
      _failure = null;
    });
  }

  void _import() {
    if (_lock.locked) return;
    // A second click of the same double click does not try again.
    _lock.lock();
    final files = ref.read(panelFileProvider.notifier);
    final blank = ref.read(commandPanelProvider).isBlank;
    final result = blank || _way == _Way.add
        ? files.addPages(widget.path, widget.file)
        : files.replacePanel(widget.file, at: widget.at);
    if (result == PanelImportResult.done) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(
      () => _failure = switch (result) {
        PanelImportResult.copyNotSaved =>
          'The copy could not be saved,\nso your panel was not replaced',
        _ => 'The new panel could not be saved,\nso nothing was changed',
      },
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // Esc answers at once, also while the clicks wait: it changes nothing.
    if (event is KeyDownEvent && !_escaped) {
      _escaped = true;
      Navigator.of(context).pop(false);
    }
    return event is KeyUpEvent
        ? KeyEventResult.ignored
        : KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    ref.listen(
      commandPanelProvider.select((p) => p.isBlank),
      (_, _) => _focusWithoutTiles(),
    );
    final file = widget.file;
    final blank = panel.isBlank;
    final replacing = !blank && _way == _Way.replace;

    final content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 600, maxHeight: 720),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogTitleBar(
            icon: kPanelImportIcon,
            title: 'Import Panel',
            subtitle: projectFileName(widget.path),
            plainSubtitle: true,
            subtitleTooltip: widget.path,
            onClose: _cancel,
          ),
          Flexible(
            child: DialogScrollBody(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: _contents,
            ),
          ),
          if (!blank)
            _Choice(
              way: _way,
              onPicked: _pick,
              changes: {
                _Way.add: [
                  for (final (i, c) in addPagesChanges(
                    panel,
                    addPanelFile(panel, file),
                  ).indexed)
                    _change(_addIcons[i], c),
                ],
                _Way.replace: [
                  _change(Icons.delete_outline, replacePanelChange(panel)),
                  const ConfirmChange(
                    icon: Icons.save_outlined,
                    lead: 'A copy is saved first',
                    rest: 'in the settings folder, to import again:',
                  ),
                  ConfirmChange(
                    icon: null,
                    lead: ref
                        .read(panelFileProvider.notifier)
                        .copyName(widget.at),
                    monoLead: true,
                    oneLine: true,
                  ),
                ],
              },
            ),
          DialogFooter(
            actionLabel: replacing ? _replaceLabel : _addLabel,
            widestActionLabel: _replaceLabel,
            onAction: _import,
            actionFocusNode: _action,
            onCancel: _cancel,
            message: _FooterLine(
              failure: _failure,
              note: blank
                  ? 'Your panel is empty, these pages fill it'
                  : 'Nothing is sent to a projector',
            ),
          ),
        ],
      ),
    );

    return PopScope(
      canPop: false,
      // A click beside the dialog. Esc is answered in [_onKey].
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: ActivationKeyGuarded(
          guard: _guard,
          child: Dialog(
            clipBehavior: Clip.antiAlias,
            // Page Up and Page Down scroll the list while the focus is on a
            // tile or a button.
            child: PrimaryScrollController(
              controller: _scroll,
              automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  static const _addLabel = 'Add pages';
  static const _replaceLabel = 'Replace panel';

  /// One for each line of [addPagesChanges].
  static const _addIcons = [
    Icons.library_add_outlined,
    Icons.check_circle_outline,
    Icons.sensors,
  ];

  static ConfirmChange _change(IconData icon, PanelImportChange change) =>
      ConfirmChange(icon: icon, lead: change.lead, rest: change.rest);
}

/// The two ways of an import and what the picked one changes: a part of its
/// own under the list, so it stays in sight whatever the file holds.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.way,
    required this.onPicked,
    required this.changes,
  });

  final _Way way;
  final ValueChanged<_Way> onPicked;
  final Map<_Way, List<ConfirmChange>> changes;

  static const double _tileHeight = 54;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModeTileRow<_Way>(
            height: MediaQuery.textScalerOf(context)
                .scale(_tileHeight)
                .clamp(_tileHeight, double.infinity),
            horizontalPadding: 14,
            autofocus: true,
            selected: way,
            onSelected: onPicked,
            tiles: const [
              ModeTileData(
                value: _Way.add,
                icon: Icons.library_add_outlined,
                label: 'Add pages',
                detail: 'After your own pages',
              ),
              ModeTileData(
                value: _Way.replace,
                icon: Icons.swap_horiz,
                label: 'Replace panel',
                detail: 'Your own pages are removed',
              ),
            ],
          ),
          const SizedBox(height: 10),
          WhatChangesBox.choice(
            sets: [for (final w in _Way.values) changes[w]!],
            shown: way.index,
          ),
        ],
      ),
    );
  }
}

/// The standing note of the footer, or why the import did not happen. A screen
/// reader says the failure as it comes. It is always as high as the two lines
/// of a failure, which are more than the button with a large text.
class _FooterLine extends StatelessWidget {
  const _FooterLine({required this.failure, required this.note});

  final String? failure;
  final String note;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    final line = SentRightAwayNote(
      text: failure ?? note,
      tone: failure == null ? FooterTone.note : FooterTone.failed,
      maxLines: 2,
    );
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        const Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text('\n', maxLines: 2),
        ),
        Semantics(
          key: const ValueKey('panel-import-note'),
          container: true,
          liveRegion: failure != null,
          child: failure == null
              ? line
              : DefaultTextStyle.merge(
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  child: line,
                ),
        ),
      ],
    );
  }
}

/// What is in the file: first what is wrong with it, then its pages, then its
/// custom commands.
class _FileContents extends StatelessWidget {
  const _FileContents({required this.file});

  final PanelFile file;

  /// How many of the unreadable parts are named; the app log has them all.
  static const int _namedParts = 5;

  @override
  Widget build(BuildContext context) {
    final unread = file.unread;
    final unknown = file.unknown;
    final custom = file.customCommands;
    final more = unread.length - _namedParts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (unread.isNotEmpty)
          _ListCard(
            key: const ValueKey('panel-import-unread'),
            icon: Icons.warning_amber_rounded,
            warning: true,
            heading: unreadPartsHeading(unread.length),
            rows: [
              for (final p in unread.take(_namedParts)) (p.what, p.where),
              if (more > 0) ('and $more more', ''),
            ],
          ),
        if (unknown.isNotEmpty)
          _ListCard(
            key: const ValueKey('panel-import-unknown'),
            icon: Icons.warning_amber_rounded,
            warning: true,
            heading: unknownCommandsHeading(unknown.length),
            rows: [
              for (final u in unknown)
                (u.name, 'card ${u.card}, page ${u.page}'),
            ],
          ),
        _ListCard(
          key: const ValueKey('panel-import-pages'),
          icon: kPanelPageIcon,
          heading: (panelFileSummary(file), null),
          rows: [
            for (final p in file.panel.pages) (p.name, panelPageSummary(p)),
          ],
        ),
        if (custom.isNotEmpty)
          _ListCard(
            key: const ValueKey('panel-import-custom'),
            icon: Icons.code,
            heading: customCommandsHeading(custom.length),
            rows: [for (final c in custom) (c.name, c.command)],
            commands: true,
          ),
      ],
    );
  }
}

/// A card with a heading and one row for each thing it lists.
class _ListCard extends StatelessWidget {
  const _ListCard({
    super.key,
    required this.icon,
    required this.heading,
    required this.rows,
    this.warning = false,
    this.commands = false,
  });

  final IconData icon;

  /// The heading and the line under it.
  final (String, String?) heading;

  /// What each row names, and what it says about it at the right.
  final List<(String, String)> rows;

  /// An amber border and icon.
  final bool warning;

  /// The right side of the rows is a command string.
  final bool commands;

  static const double _tile = 30;
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final amber = warning ? AppStatusColors.of(context).warning : null;
    final (title, subtitle) = heading;
    return DialogCard(
      borderColor: amber,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                DialogIconTile(icon, size: _tile, iconColor: amber),
                const SizedBox(width: _gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.cardTitle.copyWith(height: 20 / 15)),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: t.description.copyWith(height: 17 / 12.5),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: _tile + _gap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, row) in rows.indexed)
                  _ListRow(
                    name: row.$1,
                    detail: row.$2,
                    detailStyle: commands ? t.mono : t.description,
                    command: commands,
                    line: i > 0,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `Show`, and at the right `3 cards, 9 commands`. Either can be any length:
/// what does not fit is cut and said in a tooltip.
class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.name,
    required this.detail,
    required this.detailStyle,
    required this.command,
    required this.line,
  });

  final String name;
  final String detail;
  final TextStyle detailStyle;
  final bool command;

  /// Draws a line above the row.
  final bool line;

  static const double _height = 28;
  static const double _gap = 12;

  /// What the detail may take of the row when the name wants more than the
  /// rest.
  static const double _detailShare = 0.6;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final nameStyle = t.body.copyWith(fontWeight: FontWeight.w500);
    return Container(
      height: MediaQuery.textScalerOf(context).scale(_height),
      decoration: line
          ? BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: 0.6),
                ),
              ),
            )
          : null,
      child: MergeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Rounded up: a text is laid out in whole pixels.
            final free =
                width -
                _gap -
                panelTextWidth(context, name, nameStyle).ceilToDouble();
            final share = width * _detailShare;
            return Row(
              children: [
                Expanded(
                  child: PanelCutText(name, style: nameStyle, marked: false),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(width: _gap),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: free > share ? free : share,
                    ),
                    child: PanelCutText(
                      detail,
                      style: detailStyle,
                      marked: false,
                      monoTooltip: command,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
