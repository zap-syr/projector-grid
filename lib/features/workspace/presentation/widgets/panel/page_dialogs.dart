import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dashed_border.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../control_bar/panel_drag.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'panel_delete_confirm.dart';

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
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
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
            DialogTitleBar(icon: Icons.layers_outlined, title: widget.title),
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

  /// A page just made opens in rename mode with its name selected.
  var _selectName = false;

  void _addPage() {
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
    setState(() {
      _renaming = id;
      _selectName = true;
    });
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
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DialogTitleBar(
              icon: Icons.layers_outlined,
              title: 'Manage Pages',
            ),
            Flexible(
              child: DialogScrollBody(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DialogCard(
                      key: const ValueKey('manage-pages-list'),
                      padding: EdgeInsets.zero,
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
                                        color: cs.outlineVariant,
                                      ),
                                    _PageRow(
                                      key: ValueKey(
                                        'manage-page-${panel.pages[i].id}',
                                      ),
                                      page: panel.pages[i],
                                      shown: panel.page == panel.pages[i].id,
                                      onlyPage: panel.pages.length == 1,
                                      renaming: _renaming == panel.pages[i].id,
                                      selectName: _selectName,
                                      onRenameStart: () => setState(() {
                                        _renaming = panel.pages[i].id;
                                        _selectName = false;
                                      }),
                                      onRenameEnd: (name) {
                                        if (name != null &&
                                            name.isNotEmpty &&
                                            name != panel.pages[i].name) {
                                          ref
                                              .read(
                                                commandPanelProvider.notifier,
                                              )
                                              .edit(
                                                (p) => renamePage(
                                                  p,
                                                  panel.pages[i].id,
                                                  name,
                                                ),
                                              );
                                        }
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
                    _NewPageRow(onPressed: _addPage),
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
    required this.selectName,
    required this.onRenameStart,
    required this.onRenameEnd,
    required this.onDelete,
  });

  final PanelPage page;
  final bool shown;
  final bool onlyPage;
  final bool renaming;
  final bool selectName;
  final VoidCallback onRenameStart;

  /// The typed name, or null when the rename was cancelled.
  final ValueChanged<String?> onRenameEnd;
  final VoidCallback onDelete;

  static const double height = 52;

  @override
  State<_PageRow> createState() => _PageRowState();
}

class _PageRowState extends State<_PageRow> {
  late final TextEditingController _name = TextEditingController(
    text: widget.page.name,
  );
  final _focus = FocusNode(debugLabel: 'manage pages name');

  @override
  void initState() {
    super.initState();
    if (widget.renaming) _focusName();
  }

  @override
  void didUpdateWidget(_PageRow old) {
    super.didUpdateWidget(old);
    if (widget.renaming && !old.renaming) {
      _name.text = widget.page.name;
      _focusName();
    }
  }

  void _focusName() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _name.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _name.text.length,
      );
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final page = widget.page;
    final handle = PanelDragHandle<PanelPageDrag>(
      key: ValueKey('manage-page-handle-${page.id}'),
      data: PanelPageDrag(page.id),
      label: page.name,
      height: _PageRow.height,
    );
    if (widget.renaming) {
      return SizedBox(
        height: _PageRow.height,
        child: Row(
          children: [
            handle,
            Expanded(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, e) {
                  if (e is KeyDownEvent &&
                      e.logicalKey == LogicalKeyboardKey.escape) {
                    widget.onRenameEnd(null);
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    key: ValueKey('manage-page-name-${page.id}'),
                    controller: _name,
                    focusNode: _focus,
                    style: plainFieldStyle,
                    decoration: dialogFieldDecoration(context).copyWith(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                    ),
                    onSubmitted: (v) => widget.onRenameEnd(v.trim()),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            _IconAction(
              key: ValueKey('manage-page-save-${page.id}'),
              icon: Icons.check,
              tooltip: 'Save name',
              onPressed: () => widget.onRenameEnd(_name.text.trim()),
            ),
            _IconAction(
              key: ValueKey('manage-page-cancel-${page.id}'),
              icon: Icons.close,
              tooltip: 'Cancel',
              onPressed: () => widget.onRenameEnd(null),
            ),
            const SizedBox(width: 8),
          ],
        ),
      );
    }
    return SizedBox(
      height: _PageRow.height,
      child: Row(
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
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'Shown',
                          style: t.caption.copyWith(
                            color: cs.onPrimaryContainer,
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
            icon: Icons.edit_outlined,
            tooltip: 'Rename',
            onPressed: widget.onRenameStart,
          ),
          _IconAction(
            key: ValueKey('manage-page-delete-${page.id}'),
            icon: Icons.delete_outline,
            tooltip: 'Delete',
            destructive: true,
            onPressed: widget.onlyPage ? null : widget.onDelete,
          ),
          const SizedBox(width: 8),
        ],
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
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return CustomTooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: 32,
        child: RingFocus(
          radius: 16,
          child: IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            style: RingFocus.style(
              IconButton.styleFrom(
                shape: const CircleBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: destructive
                    ? Theme.of(context).colorScheme.error
                    : t.secondary,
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

/// The dashed row at the end of the list that adds a page.
class _NewPageRow extends StatelessWidget {
  const _NewPageRow({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DashedBorder(
      color: cs.outline,
      radius: 10,
      child: SizedBox(
        height: 40,
        child: RingFocus(
          radius: 10,
          child: TextButton.icon(
            key: const ValueKey('manage-page-new'),
            style: RingFocus.style(
              TextButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                minimumSize: const Size.fromHeight(40),
              ),
            ),
            onPressed: onPressed,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('New page'),
          ),
        ),
      ),
    );
  }
}
