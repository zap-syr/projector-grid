import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import 'field_message_popover.dart';

/// Lets a dialog decide that a press outside its fields is not meant to take
/// the focus off the field that has it: [handler] gets the press and returns
/// true to keep the focus. Configure projector uses it for a press on the
/// modal barrier, which closes the dialog, so a half-typed address must not
/// be judged as left for the frames the dialog takes to go.
class FieldTapOutsidePolicy extends InheritedWidget {
  const FieldTapOutsidePolicy({
    super.key,
    required this.handler,
    required super.child,
  });

  final bool Function(PointerDownEvent event) handler;

  static FieldTapOutsidePolicy? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FieldTapOutsidePolicy>();

  @override
  bool updateShouldNotify(FieldTapOutsidePolicy oldWidget) =>
      handler != oldWidget.handler;
}

/// A field of Configure projector: the dialog's usual outlined field, which
/// can go disabled while a SET is out, show an error border, and hide its
/// text behind an eye button.
///
/// Not [LoginField] / [PasswordField]: those clear themselves with a cross,
/// keep fixed keys and have no disabled or error state, and this dialog
/// needs two of each kind.
class ConfigureTextField extends StatefulWidget {
  const ConfigureTextField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    this.enabled = true,
    this.hasError = false,
    this.autofocus = false,
    this.secret = false,
    this.revealable = false,
    this.hintText,
    this.mono = false,
    this.inputFormatters,
    this.statusSlot = false,
    this.messages = const [],
  });

  /// The key of the [TextField] itself, so a test reaches the field.
  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;

  /// Called for the user's own edits only, never for a prefilled value.
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  /// False draws the field disabled (text and border) and takes it out of
  /// editing and focus; its size does not change.
  final bool enabled;
  final bool hasError;
  final bool autofocus;

  /// Hides the text.
  final bool secret;

  /// Adds the show/hide eye button (only with [secret]).
  final bool revealable;

  /// The placeholder, in the field's own font.
  final String? hintText;

  /// Types the value in the mono font (a number, an address).
  final bool mono;
  final List<TextInputFormatter>? inputFormatters;

  /// Reserves an 18 px slot at the right end of the field, empty until a
  /// message shows an icon there, so the value never moves when one comes. A
  /// field with a slot also carries its messages to a screen reader.
  final bool statusSlot;

  /// What the field says now (see `FieldMessageAnchor`): an error gives it a
  /// red border and icon, warnings an amber border (2 px with the focus) and
  /// icon. Only with [statusSlot].
  final List<FieldMessage> messages;

  @override
  State<ConfigureTextField> createState() => _ConfigureTextFieldState();
}

class _ConfigureTextFieldState extends State<ConfigureTextField> {
  var _visible = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final messages = widget.messages;
    final isError =
        widget.hasError ||
        messages.any((m) => m.tone == FieldMessageTone.error);
    final isWarning = !isError && messages.isNotEmpty;
    final decoration = dialogFieldDecoration(
      context,
      error: isError,
      hintText: widget.hintText,
      suffixIcon: widget.statusSlot
          ? _statusSlot(
              context,
              isError
                  ? FieldMessageTone.error
                  : isWarning
                  ? FieldMessageTone.warning
                  : null,
            )
          : widget.revealable
          ? Padding(
              padding: const EdgeInsets.only(right: 4),
              // 28 px, so it stays inside the field's 40.
              child: RingFocus(
                // The field's own suffix slot makes the face 32 x 40 px, a
                // pill as high as the field.
                radius: 16,
                child: IconButton(
                  tooltip: _visible ? 'Hide password' : 'Show password',
                  iconSize: 16,
                  color: cs.onSurfaceVariant,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  style: RingFocus.style(
                    const ButtonStyle(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                  icon: Icon(
                    _visible
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: widget.enabled
                      ? () => setState(() => _visible = !_visible)
                      : null,
                ),
              ),
            )
          : null,
    );
    OutlineInputBorder warningBorder(double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(
        color: fieldMessageColor(context, FieldMessageTone.warning),
        width: width,
      ),
    );
    final field = TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      readOnly: !widget.enabled,
      autofocus: widget.autofocus,
      obscureText: widget.secret && !_visible,
      style: widget.mono ? monoFieldStyle : plainFieldStyle,
      inputFormatters: widget.inputFormatters,
      onTapOutside: (event) {
        final policy = FieldTapOutsidePolicy.maybeOf(context);
        if (policy != null && policy.handler(event)) return;
        // What a text field does on desktop without this callback.
        widget.focusNode.unfocus();
      },
      onChanged: (_) => widget.onChanged(),
      onSubmitted: (_) => widget.onSubmitted(),
      decoration: decoration.copyWith(
        enabledBorder: isWarning ? warningBorder(1) : null,
        focusedBorder: isWarning ? warningBorder(2) : null,
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: cs.onSurface.withValues(alpha: 0.12)),
        ),
      ),
    );
    if (!widget.statusSlot) return field;
    // The field says its message itself, as a hint (an error also marks it
    // invalid), because its popover is not read. The wrapper is there whether
    // or not a message is, so the field's state is never rebuilt around it.
    final hint = messages.isEmpty
        ? null
        : isError
        ? messages.firstWhere((m) => m.tone == FieldMessageTone.error).text
        : messages.map((m) => 'Warning: ${m.text}').join('. ');
    return MergeSemantics(
      child: Semantics(
        hint: hint,
        validationResult: isError
            ? SemanticsValidationResult.invalid
            : SemanticsValidationResult.none,
        child: field,
      ),
    );
  }

  /// The 18 px icon slot at the right end of the field, 8 px from its text.
  Widget _statusSlot(BuildContext context, FieldMessageTone? tone) => Padding(
    padding: const EdgeInsets.only(left: 8, right: 12),
    child: SizedBox.square(
      dimension: 18,
      child: tone == null
          ? null
          : ExcludeSemantics(
              child: Icon(
                fieldMessageIcon(tone),
                size: 18,
                color: fieldMessageColor(context, tone),
              ),
            ),
    ),
  );
}
