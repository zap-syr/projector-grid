import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/panel_send.dart';
import '../../../domain/panel_support.dart';
import '../../../domain/task_draft.dart';
import '../../../domain/task_support.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import '../common/focus_hold.dart';
import '../common/segmented_tabs.dart';
import '../control_bar/panel_support_line.dart';
import 'number_field.dart';
import 'task_parts.dart';

/// One field of the place under the command field: its label, the control and
/// a line under it. The place is 100 px high with every command (12, the
/// label's 18, 6, the control's 40, 6 and the line's 18), so another command,
/// a line that comes or an error never moves Target and When. A typed command
/// has two of these side by side.
class TaskValueField extends StatelessWidget {
  const TaskValueField({
    super.key,
    required this.label,
    required this.child,
    this.error = false,
    this.disabled = false,
    this.beside,
    this.help = '',
    this.helpTone = FieldHelpTone.error,
  });

  /// Above the label.
  static const double topGap = 12;
  static const double _lineHeight = 18;

  final String label;
  final Widget child;
  final bool error;
  final bool disabled;

  /// At the right end of the label's row.
  final Widget? beside;

  /// The line under the control, cut with a tooltip when it is too long.
  final String help;
  final FieldHelpTone helpTone;

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(_lineHeight);
    final beside = this.beside;
    return Padding(
      padding: const EdgeInsets.only(top: topGap),
      child: LabeledField(
        label: label,
        error: error,
        disabled: disabled,
        labelBuilder: (label, style) => SizedBox(
          height: line,
          child: Row(
            children: [
              Text(label, style: style),
              if (beside != null) ...[
                const SizedBox(width: 12),
                Expanded(child: beside),
              ],
            ],
          ),
        ),
        help: SizedBox(
          height: line,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FieldHelp(
              help,
              tone: help.isEmpty ? FieldHelpTone.muted : helpTone,
              maxLines: 1,
            ),
          ),
        ),
        child: SizedBox(height: dialogFieldHeight, child: child),
      ),
    );
  }
}

/// *Set to*: what a picked Command Library entry is set to, as its kind asks:
/// a dropdown, On / Off or a number. For every other command, and while none
/// is picked, the same place with *Nothing to set*, off.
class TaskValueSlot extends StatelessWidget {
  const TaskValueSlot({
    super.key,
    required this.draft,
    required this.targets,
    required this.errors,
    required this.numberFocus,
    required this.onChanged,
  });

  final TaskDraft draft;

  /// The projectors the task would reach.
  final List<PanelTarget> targets;
  final Set<DraftError> errors;
  final FocusNode numberFocus;
  final DraftEdit onChanged;

  /// The dropdown is as wide as the Name field of a typed command, and in a
  /// narrow editor no narrower than that is on the board.
  static const double _minDropdown = 266;
  static const double _onOffTab = 72;
  static const double _onOffWidth =
      2 * _onOffTab + SegmentedTabs.gap + 2 * (SegmentedTabs.inset + 1);

  @override
  Widget build(BuildContext context) {
    final entry = draft.entry;
    final missing = errors.intersection(DraftError.missingValue).firstOrNull;
    final note = taskSupportNote(draft, targets);
    final risk = taskRiskLine(draft, targets.length);
    final kind = entry?.kind;
    final Widget? control = switch (kind) {
      ChoiceKind() => _choice(entry!, kind, missing != null),
      ToggleKind() => _onOff(context, missing != null),
      ValueKind() => TaskNumberField(
        key: ValueKey('task-number-${entry!.id}'),
        name: entry.name,
        kind: kind,
        value: draft.number,
        error: missing != null,
        focusNode: numberFocus,
        onChanged: (n) => onChanged(
          (d) =>
              n == null ? d.copyWith(clearValue: true) : d.copyWith(number: n),
        ),
      ),
      ActionKind() || StepKind() || null => null,
    };
    return TaskValueField(
      key: const ValueKey('task-value'),
      label: 'Set to',
      error: missing != null,
      disabled: control == null,
      beside: note == null ? null : PanelSupportLine.beside(note: note),
      // A missing value takes the red line's place until it is set.
      help: missing != null ? draft.messageOf(missing) : risk ?? '',
      helpTone: missing != null ? FieldHelpTone.error : FieldHelpTone.danger,
      child: control ?? _dropdownWidth(_nothing(context)),
    );
  }

  Widget _dropdownWidth(Widget child, {Key? key}) => LayoutBuilder(
    key: key,
    builder: (context, box) => Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: math.min(
          box.maxWidth,
          math.max((box.maxWidth - taskFieldGap) / 2, _minDropdown),
        ),
        child: child,
      ),
    ),
  );

  Widget _choice(LibraryEntry entry, ChoiceKind kind, bool missing) {
    final options = taskOptions(entry, kind, draft.optionId, targets);
    return _dropdownWidth(
      key: ValueKey('task-option-${entry.id}'),
      AppDropdown<String>(
        key: const ValueKey('task-option'),
        items: [
          for (final o in options) AppDropdownItem(value: o.id, label: o.label),
        ],
        value: draft.optionId,
        hintText: 'Select option',
        error: missing,
        onChanged: (id) => onChanged((d) => d.copyWith(optionId: id)),
      ),
    );
  }

  Widget _onOff(BuildContext context, bool missing) => Align(
    alignment: Alignment.centerLeft,
    // The picked half takes no key any more: the strip keeps the focus.
    child: FocusHold(
      change: draft.optionId ?? '',
      radius: dialogFieldHeight / 2,
      child: Container(
        width: _onOffWidth,
        // Over the strip's own border, so nothing in it moves.
        foregroundDecoration: missing
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(dialogFieldHeight / 2),
                border: Border.all(
                  color: Theme.of(context).colorScheme.error,
                  width: 2,
                ),
              )
            : null,
        child: SegmentedTabs<String?>(
          key: const ValueKey('task-on-off'),
          selected: draft.optionId,
          onChanged: (id) => onChanged((d) => d.copyWith(optionId: id)),
          tabs: const [
            SegmentedTab(value: kToggleOn, label: 'On'),
            SegmentedTab(value: kToggleOff, label: 'Off'),
          ],
        ),
      ),
    ),
  );

  Widget _nothing(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final disabled = AppText.of(context).disabled;
    return TextField(
      key: const ValueKey('task-nothing-to-set'),
      enabled: false,
      style: plainFieldStyle,
      decoration: dialogFieldDecoration(context, hintText: 'Nothing to set')
          .copyWith(
            hintStyle: TextStyle(color: disabled),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(dialogFieldRadius),
              borderSide: BorderSide(color: cs.outline.withValues(alpha: 0.22)),
            ),
          ),
    );
  }
}
