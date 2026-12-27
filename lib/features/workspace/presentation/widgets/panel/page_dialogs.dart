import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../control_bar/panel_dashed_button.dart';
import '../control_bar/panel_drag.dart';
import '../control_bar/panel_inline_field.dart';
import '../network_setup/press_lock.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'panel_delete_confirm.dart';
import 'panel_icon_data.dart';

/// Opens the small name form of New Page and Rename Page. Returns the trimmed
/// name, or null when it is cancelled.
Future<String?> showPageNameDialog(
  BuildContext context, {
  required String title,
  required String actionLabel,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _PageNameDialog(title: title, actionLabel: actionLabel, initial: initial),
);

class _PageNameDialog extends StatefulWidget {
  const _PageNameDialog({
    required this.title,
    required this.actionLabel,
    required this.initial,
  });

  final String title;
  final String actionLabel;
  final String initial;

  @override
  State<_PageNameDialog> createState() => _PageNameDialogState();
}

class _PageNameDialogState extends State<_PageNameDialog> {
  // The whole name is selected as the form opens (Rename Page), so typing
  // replaces it.
  late final TextEditingController _name =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty;

  void _submit() {
    if (_valid) Navigator.of(context).pop(_name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DialogTitleBar(icon: kPanelPageIcon, title: widget.title),
            Flexible(
              child: DialogScrollBody(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: LabeledField(
                  label: 'Name',
                  help: const FieldHelp(''),
                  child: TextField(
                    key: const ValueKey('page-name'),
                    controller: _name,
                    autofocus: true,
                    style: plainFieldStyle,
                    decoration: dialogFieldDecoration(context),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ),
            ),
            DialogFooter(
              actionLabel: widget.actionLabel,
              onAction: _valid ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens Manage Pages: every page with what it holds, rename, delete and
/// reorder, all saved the moment they are done.
Future<void> showManagePagesDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ManagePagesDialog(),
);

/// What a page's handle carries.
class PanelPageDrag {
  final String pageId;

  const PanelPageDrag(this.pageId);
}

class _ManagePagesDialog extends ConsumerStatefulWidget {
  const _ManagePagesDialog();

  @override
  ConsumerState<_ManagePagesDialog> createState() => _ManagePagesDialogState();
}

class _ManagePagesDialogState extends ConsumerState<_ManagePagesDialog> {
  /// The page whose name is being edited; null when none is.
  String? _renaming;

  /// What is typed for [_renaming]. Held here, so every way of leaving the
  /// field can keep it.
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Gives the page being renamed what is typed. An empty name keeps the old
  /// one.
  void _keepName() {
    final id = _renaming;
    final name = _name.text.trim();
    final changed = ref
        .read(commandPanelProvider)
        .pages
        .any((p) => p.id == id && p.name != name);
    if (id == null || name.isEmpty || !changed) return;
    ref
        .read(commandPanelProvider.notifier)
        .edit((p) => renamePage(p, id, name));
  }

  /// Puts [page] in rename mode, keeping the name of the one that was.
  void _startRename(String id, String name) {
    _keepName();
    _name.text = name;
    setState(() => _renaming = id);
  }

  void _addPage() {
    // Before the new name is chosen: the typed one may be it.
    _keepName();
    final notifier = ref.read(commandPanelProvider.notifier);
    final panel = ref.read(commandPanelProvider);
    final id = nextPanelId(panel, 'p');
    var n = panel.pages.length + 1;
    String name() => 'Page $n';
    while (panel.pages.any((p) => p.name == name())) {
      n++;
    }
    // The shown page stays the shown page: adding is not switching.
    notifier.edit((p) => addPage(p, name(), id: id).copyWith(page: p.page));
    _name.text = name();
    setState(() => _renaming = id);
  }

  Future<void> _delete(PanelPage page) async {
    final question = deletePageQuestion(page);
    if (question != null &&
        !await confirmPanelDelete(context, question, confirmLabel: 'Delete')) {
      return;
    }
    if (!mounted) return;
    ref.read(commandPanelProvider.notifier).edit((p) => deletePage(p, page.id));
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    // Done, the cross and a click outside all pop: the typed name is kept.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _keepName();
      },
      child: Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DialogTitleBar(icon: kPanelPageIcon, title: 'Manage Pages'),
              Flexible(
                child: DialogScrollBody(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DialogCard(
                        key: const ValueKey('manage-pages-list'),
                        padding: const EdgeInsets.all(6),
                        child: PanelDropZone<PanelPageDrag>(
                          gap: 0,
                          ids: [for (final p in panel.pages) p.id],
                          idOf: (d) => d.pageId,
                          onDrop: (d, index) =>
                              ref.read(commandPanelProvider.notifier).edit((p) {
                                final from = p.pages.indexWhere(
                                  (x) => x.id == d.pageId,
                                );
                                return movePage(p, from, index);
                              }),
                          builder: (context, keyFor, highlight) => Column(
                            children: [
                              for (var i = 0; i < panel.pages.length; i++)
                                KeyedSubtree(
                                  key: keyFor(panel.pages[i].id),
                                  child: Column(
                                    children: [
                                      if (i > 0)
                                        Divider(
                                          height: 1,
                                          color: cs.outlineVariant.withValues(
                                            alpha: 0.6,
                                          ),
                                        ),
                                      _PageRow(
                                        key: ValueKey(
                                          'manage-page-${panel.pages[i].id}',
                                        ),
                                        page: panel.pages[i],
                                        shown: panel.page == panel.pages[i].id,
                                        onlyPage: panel.pages.length == 1,
                                        renaming:
                                            _renaming == panel.pages[i].id,
                                        name: _name,
                                        onRenameStart: () => _startRename(
                                          panel.pages[i].id,
                                          panel.pages[i].name,
                                        ),
                                        onRenameEnd: (keep) {
                                          if (keep) _keepName();
                                          setState(() => _renaming = null);
                                        },
                                        onDelete: () => _delete(panel.pages[i]),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      PanelDashedButton(
                        key: const ValueKey('manage-page-new'),
                        label: 'New page',
                        icon: Icons.add,
                        height: 40,
                        onPressed: _addPage,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Drag the handles to reorder. A page that holds cards '
                        'asks before it is deleted; the last page cannot be '
                        'deleted.',
                        style: t.description,
                      ),
                    ],
                  ),
                ),
              ),
              DialogFooter(
                message: const SentRightAwayNote(
                  text: 'Changes are saved right away',
                ),
                actions: [
                  RingFocus(
                    radius: RingFocus.buttonRadius,
                    child: FilledButton(
                      key: const ValueKey('manage-pages-done'),
                      style: RingFocus.style(),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One page of Manage Pages: its handle, its name (with a `Shown` pill on the
/// page the panel shows) and what it holds, then rename and delete.
class _PageRow extends StatefulWidget {
  const _PageRow({
    super.key,
    required this.page,
    required this.shown,
    required this.onlyPage,
    required this.renaming,
    required this.name,
    required this.onRenameStart,
    required this.onRenameEnd,
    required this.onDelete,
  });

  final PanelPage page;
  final bool shown;
  final bool onlyPage;
  final bool renaming;

  /// The field's text while [renaming].
  final TextEditingController name;
  final VoidCallback onRenameStart;

  /// Whether the typed name is to be kept; else the rename was cancelled.
  final ValueChanged<bool> onRenameEnd;
  final VoidCallback onDelete;

  static const double height = 52;

  /// The row's own air inside the list card.
  static const EdgeInsets padding = EdgeInsets.only(left: 2, right: 4);

  @override
  State<_PageRow> createState() => _PageRowState();
}

class _PageRowState extends State<_PageRow> {
  final _focus = FocusNode(debugLabel: 'manage pages name');
  final _renameButton = FocusNode(debugLabel: 'manage pages rename');

  // Rename and Save sit on the same spot, as do Delete and Cancel: the second
  // click of a double click on one must not press the other.
  final _press = PressLock();
  var _ended = false;

  /// Whether the Escape that is down ended a rename: its repeats must not go
  /// on to close the dialog.
  var _escapeHeld = false;

  /// The dialog's own route: a question over it has its own Escape.
  ModalRoute<Object?>? _route;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onEscape);
    if (widget.renaming) _focusName();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(_PageRow old) {
    super.didUpdateWidget(old);
    if (widget.renaming && !old.renaming) {
      _ended = false;
      _focusName();
    }
  }

  void _focusName() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.renaming) return;
      _focus.requestFocus();
      widget.name.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.name.text.length,
      );
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onEscape);
    _press.dispose();
    _focus.dispose();
    _renameButton.dispose();
    super.dispose();
  }

  /// Escape drops the name wherever the focus is in the dialog; else it would
  /// close the dialog, which keeps the name. A mouse click on a blank spot
  /// leaves the focus above everything in the dialog, so this runs ahead of
  /// the focus tree.
  KeyEventResult _onEscape(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent) {
      return _escapeHeld ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    _escapeHeld =
        event is KeyDownEvent &&
        widget.renaming &&
        (_route?.isCurrent ?? false);
    if (!_escapeHeld) return KeyEventResult.ignored;
    _endRename(keep: false, byKey: true);
    return KeyEventResult.handled;
  }

  /// A click on one of the row's round buttons, unless it is the second click
  /// of a double click on the button that was there a moment ago.
  void _click(VoidCallback action) {
    if (_press.locked) return;
    action();
  }

  void _startRename() {
    _press.lock();
    widget.onRenameStart();
  }

  /// Ends the rename, with [keep] taking what is typed. A key that ended it
  /// puts the focus on the row's Rename button, which the row shows again.
  void _endRename({required bool keep, bool byKey = false}) {
    // Enter reaches here as a key and as the field's submit: once.
    if (_ended) return;
    _ended = true;
    _press.lock();
    widget.onRenameEnd(keep);
    if (!byKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _renameButton.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final page = widget.page;
    final handle = PanelDragHandle<PanelPageDrag>(
      key: ValueKey('manage-page-handle-${page.id}'),
      data: PanelPageDrag(page.id),
      label: page.name,
      height: _PageRow.height,
    );
    if (widget.renaming) {
      return Padding(
        padding: _PageRow.padding,
        child: SizedBox(
          height: _PageRow.height,
          child: Row(
            spacing: 6,
            children: [
              handle,
              Expanded(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, e) {
                    if (e is! KeyDownEvent) return KeyEventResult.ignored;
                    if (e.logicalKey == LogicalKeyboardKey.enter ||
                        e.logicalKey == LogicalKeyboardKey.numpadEnter) {
                      _endRename(keep: true, byKey: true);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: PanelFieldBox(
                    focusNode: _focus,
                    child: TextField(
                      key: ValueKey('manage-page-name-${page.id}'),
                      controller: widget.name,
                      focusNode: _focus,
                      style: plainFieldStyle,
                      maxLines: 1,
                      decoration: panelFieldTextDecoration,
                      onSubmitted: (_) => _endRename(keep: true, byKey: true),
                    ),
                  ),
                ),
              ),
              _IconAction(
                key: ValueKey('manage-page-save-${page.id}'),
                icon: Icons.check,
                tooltip: 'Save name',
                color: t.primary,
                onPressed: () => _click(() => _endRename(keep: true)),
              ),
              _IconAction(
                key: ValueKey('manage-page-cancel-${page.id}'),
                icon: Icons.close,
                tooltip: 'Cancel',
                onPressed: () => _click(() => _endRename(keep: false)),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: _PageRow.padding,
      child: SizedBox(
        height: _PageRow.height,
        child: Row(
          spacing: 6,
          children: [
            handle,
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          page.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (widget.shown) ...[
                        const SizedBox(width: 8),
                        Container(
                          key: ValueKey('manage-page-shown-${page.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: DialogSurfaces.of(context).soft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Shown',
                            style: t.caption.copyWith(
                              color: t.secondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(pageCountsText(page), style: t.caption),
                ],
              ),
            ),
            _IconAction(
              key: ValueKey('manage-page-edit-${page.id}'),
              focusNode: _renameButton,
              icon: Icons.edit_outlined,
              tooltip: 'Rename',
              onPressed: () => _click(_startRename),
            ),
            _IconAction(
              key: ValueKey('manage-page-delete-${page.id}'),
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              destructive: true,
              onPressed: widget.onlyPage ? null : () => _click(widget.onDelete),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.destructive = false,
    this.color,
    this.focusNode,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool destructive;

  /// The icon's colour when it is not the usual secondary one (Save).
  final Color? color;
  final FocusNode? focusNode;

  /// The round button's size.
  static const double size = 36;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return CustomTooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: size,
        child: RingFocus(
          radius: size / 2,
          child: IconButton(
            focusNode: focusNode,
            iconSize: 18,
            padding: EdgeInsets.zero,
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: destructive
                    ? Theme.of(context).colorScheme.error
                    : color ?? t.secondary,
                disabledForegroundColor: t.disabled,
              ),
            ),
            icon: Icon(icon),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
