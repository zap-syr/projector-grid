import 'package:material_ui/material_ui.dart';

import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_support.dart';
import '../../../domain/scheduled_commands.dart';
import '../../../domain/task_draft.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/scroll_fade.dart';
import '../control_bar/answer_guard.dart';
import '../network_setup/activation_key_guard.dart';
import 'command_field.dart';
import 'command_picker.dart';
import 'task_parts.dart';
import 'value_slot.dart';

const _panelDuration = Duration(milliseconds: 200);

/// Section 1: the command field, the picker panel that opens under it, and
/// under both what the command is set to, or the Name + Command string fields
/// of a typed command in the same place. The panel grows inside the editor
/// (the editor body scrolls), not over it.
class CommandSection extends StatefulWidget {
  const CommandSection({
    super.key,
    required this.draft,
    required this.catalog,
    required this.models,
    required this.targets,
    required this.errors,
    required this.takeFocus,
    required this.onChanged,
  });

  final TaskDraft draft;
  final List<ScheduledCommand> catalog;

  /// The models of the project's projectors, one per projector.
  final List<String> models;

  /// The projectors the task would reach.
  final List<PanelTarget> targets;

  /// The draft's errors to show (empty until the first save attempt).
  final Set<DraftError> errors;

  /// Whether the command field takes the focus from where it is once built:
  /// the control that opened this task, or the last one's Delete.
  final bool takeFocus;
  final DraftEdit onChanged;

  @override
  State<CommandSection> createState() => _CommandSectionState();
}

class _CommandSectionState extends State<CommandSection> {
  late final _name = TextEditingController(text: widget.draft.stringName);
  late final _string = TextEditingController(text: widget.draft.stringCommand);
  final _fieldFocus = FocusNode(debugLabel: 'command field');
  final _nameFocus = FocusNode();
  final _numberFocus = FocusNode(debugLabel: 'task number');

  /// Around the control of *Set to*, to find what in it takes the focus.
  final _valueFocus = FocusNode(
    debugLabel: 'task value',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _open = false;

  /// The picker's switch, kept while the picker is closed.
  bool _onlySupported = true;

  /// The tile Enter would pick in the open picker.
  BuildContext? _litTile;

  @override
  void initState() {
    super.initState();
    if (!widget.takeFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _string.dispose();
    _fieldFocus.dispose();
    _nameFocus.dispose();
    _numberFocus.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  /// Closes the picker and moves the focus to [next] once it is built. The key
  /// that closed it is still down: its repeats must neither press what takes
  /// the focus nor close the dialog.
  void _closePicker(FocusNode Function() next) {
    swallowHeldAnswerKeys();
    setState(() => _open = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) next().requestFocus();
    });
  }

  void _cancelPicker() {
    swallowHeldAnswerKeys();
    setState(() => _open = false);
    restoreFocusInPlace(_fieldFocus);
  }

  void _pick(ScheduledCommand c) {
    widget.onChanged((d) => d.pick(c));
    _closePicker(
      () => c.entry?.kind is ValueKind
          ? _numberFocus
          : _valueFocus.traversalDescendants.firstOrNull ?? _fieldFocus,
    );
  }

  void _useString() {
    widget.onChanged((d) => d.copyWith(useCommandString: true));
    _closePicker(() => _nameFocus);
  }

  /// Brings the picker's lit tile clear of the editor's own fades: in a small
  /// window the picker is taller than what the editor shows of it.
  void _showTile(BuildContext tile) {
    _litTile = tile;
    scrollClearOfFade(
      tile,
      margin: ScrollFade.defaultExtent + 2,
      within: Scrollable.maybeOf(context),
    );
  }

  /// The picker is as tall as it gets, and the editor scrolls as far.
  void _onPanelSized() {
    final tile = _litTile;
    if (_open && tile != null && tile.mounted) _showTile(tile);
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    final errors = widget.errors;
    final nameError = errors.contains(DraftError.commandName);
    final stringError = errors.contains(DraftError.commandString);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TaskSectionHeader(
          number: 1,
          label: 'Command',
          error:
              errors.contains(DraftError.command) ||
              errors.any(DraftError.missingValue.contains) ||
              nameError ||
              stringError,
        ),
        const SizedBox(height: 10),
        OncePerPress(
          child: CommandField(
            command: draft.command,
            useCommandString: draft.useCommandString,
            open: _open,
            error: errors.contains(DraftError.command),
            focusNode: _fieldFocus,
            onTap: () => setState(() => _open = !_open),
          ),
        ),
        AnimatedSize(
          duration: _panelDuration,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          onEnd: _onPanelSized,
          child: _open
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: CommandPicker(
                    catalog: widget.catalog,
                    models: widget.models,
                    selected: draft.useCommandString ? null : draft.command,
                    onlySupported: _onlySupported,
                    onOnlySupported: (v) => setState(() => _onlySupported = v),
                    onPick: _pick,
                    onCommandString: _useString,
                    onClose: _cancelPicker,
                    onLit: _showTile,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (draft.useCommandString)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TaskValueField(
                  label: 'Name',
                  error: nameError,
                  help: nameError ? DraftError.commandName.message : '',
                  child: TextField(
                    key: const ValueKey('command-string-name'),
                    controller: _name,
                    focusNode: _nameFocus,
                    style: plainFieldStyle,
                    decoration: dialogFieldDecoration(
                      context,
                      error: nameError,
                    ),
                    onChanged: (v) =>
                        widget.onChanged((d) => d.copyWith(stringName: v)),
                  ),
                ),
              ),
              const SizedBox(width: taskFieldGap),
              Expanded(
                child: TaskValueField(
                  label: 'Command string',
                  error: stringError,
                  help: stringError ? DraftError.commandString.message : '',
                  child: TextField(
                    key: const ValueKey('command-string-value'),
                    controller: _string,
                    style: monoFieldStyle,
                    decoration: dialogFieldDecoration(
                      context,
                      hintText: 'OSH:1',
                      error: stringError,
                    ),
                    onChanged: (v) =>
                        widget.onChanged((d) => d.copyWith(stringCommand: v)),
                  ),
                ),
              ),
            ],
          )
        else
          Focus(
            focusNode: _valueFocus,
            child: TaskValueSlot(
              draft: draft,
              targets: widget.targets,
              errors: errors,
              numberFocus: _numberFocus,
              onChanged: widget.onChanged,
            ),
          ),
      ],
    );
  }
}
