import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';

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

  @override
  State<ConfigureTextField> createState() => _ConfigureTextFieldState();
}

class _ConfigureTextFieldState extends State<ConfigureTextField> {
  var _visible = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final decoration = dialogFieldDecoration(
      context,
      error: widget.hasError,
      hintText: widget.hintText,
      suffixIcon: widget.revealable
          ? Padding(
              padding: const EdgeInsets.only(right: 4),
              // 28 px, so it stays inside the field's 40.
              child: IconButton(
                tooltip: _visible ? 'Hide password' : 'Show password',
                iconSize: 16,
                color: cs.onSurfaceVariant,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                style: const ButtonStyle(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
            )
          : null,
    );
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      readOnly: !widget.enabled,
      autofocus: widget.autofocus,
      obscureText: widget.secret && !_visible,
      style: widget.mono ? monoFieldStyle : plainFieldStyle,
      inputFormatters: widget.inputFormatters,
      onChanged: (_) => widget.onChanged(),
      onSubmitted: (_) => widget.onSubmitted(),
      decoration: decoration.copyWith(
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: cs.onSurface.withValues(alpha: 0.12)),
        ),
      ),
    );
  }
}
