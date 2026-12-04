import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';

/// A field of Configure projector: the dialog's usual outlined field, which
/// can go read only while a SET is out, show an error border, and hide its
/// text behind an eye button.
///
/// Not [LoginField] / [PasswordField]: those clear themselves with a cross,
/// keep fixed keys and have no read-only or error state, and this dialog
/// needs two of each kind.
class ConfigureTextField extends StatefulWidget {
  const ConfigureTextField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.onChanged,
    required this.onSubmitted,
    this.readOnly = false,
    this.hasError = false,
    this.autofocus = false,
    this.secret = false,
    this.revealable = false,
  });

  /// The key of the [TextField] itself, so a test reaches the field.
  final Key fieldKey;
  final TextEditingController controller;

  /// Called for the user's own edits only, never for a prefilled value.
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final bool readOnly;
  final bool hasError;
  final bool autofocus;

  /// Hides the text.
  final bool secret;

  /// Adds the show/hide eye button (only with [secret]).
  final bool revealable;

  @override
  State<ConfigureTextField> createState() => _ConfigureTextFieldState();
}

class _ConfigureTextFieldState extends State<ConfigureTextField> {
  var _visible = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      readOnly: widget.readOnly,
      autofocus: widget.autofocus,
      obscureText: widget.secret && !_visible,
      style: plainFieldStyle,
      onChanged: (_) => widget.onChanged(),
      onSubmitted: (_) => widget.onSubmitted(),
      decoration: dialogFieldDecoration(
        context,
        error: widget.hasError,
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
                  onPressed: () => setState(() => _visible = !_visible),
                ),
              )
            : null,
      ),
    );
  }
}
