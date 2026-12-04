import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import 'configure_text_field.dart';

/// `New login` and `New password` side by side with one help line under
/// them, which an error replaces so the row never grows. Shared by the single
/// and the bulk Configure dialogs.
class NewAccountFields extends StatelessWidget {
  const NewAccountFields({
    super.key,
    required this.login,
    required this.password,
    required this.loginFocus,
    required this.passwordFocus,
    required this.loginError,
    required this.passwordError,
    required this.help,
    required this.enabled,
    required this.autofocusLogin,
    required this.onEdited,
    required this.onSubmitted,
  });

  final TextEditingController login;
  final TextEditingController password;
  final FocusNode loginFocus;
  final FocusNode passwordFocus;

  /// The messages to show now, already filtered by what was visited.
  final String? loginError;
  final String? passwordError;

  /// The standing line while there is no error.
  final String help;
  final bool enabled;
  final bool autofocusLogin;

  /// Called with `login` or `password` for the user's own edits.
  final ValueChanged<String> onEdited;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final error = loginError ?? passwordError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LabeledField(
                label: 'New login',
                error: loginError != null,
                child: ConfigureTextField(
                  fieldKey: const ValueKey('configure-login'),
                  controller: login,
                  focusNode: loginFocus,
                  enabled: enabled,
                  hasError: loginError != null,
                  autofocus: autofocusLogin,
                  onChanged: () => onEdited('login'),
                  onSubmitted: onSubmitted,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: LabeledField(
                label: 'New password',
                error: passwordError != null,
                child: ConfigureTextField(
                  fieldKey: const ValueKey('configure-password'),
                  controller: password,
                  focusNode: passwordFocus,
                  enabled: enabled,
                  hasError: passwordError != null,
                  secret: true,
                  revealable: true,
                  onChanged: () => onEdited('password'),
                  onSubmitted: onSubmitted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // The message replaces the help line, so the row never grows.
        FieldHelp(
          error ?? help,
          tone: error == null ? FieldHelpTone.muted : FieldHelpTone.error,
        ),
      ],
    );
  }
}
