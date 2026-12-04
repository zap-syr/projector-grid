import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/dialog_parts.dart';
import 'configure_text_field.dart';

/// The login a set-up unit authenticates a change with. Required: a set-up
/// unit cannot be reached without it (the approved board shows it optional).
/// Shared by the single and the bulk Configure dialogs.
class CurrentLoginCard extends StatelessWidget {
  const CurrentLoginCard({
    super.key,
    required this.subtitle,
    required this.login,
    required this.password,
    required this.loginFocus,
    required this.passwordFocus,
    required this.loginError,
    required this.passwordError,
    required this.enabled,
    required this.onEdited,
    required this.onSubmitted,
  });

  /// `The login this projector uses now`, or the plural.
  final String subtitle;
  final TextEditingController login;
  final TextEditingController password;
  final FocusNode loginFocus;
  final FocusNode passwordFocus;

  /// The messages to show now, already filtered by what was visited.
  final String? loginError;
  final String? passwordError;
  final bool enabled;

  /// Called with `currentLogin` or `currentPassword` for the user's edits.
  final ValueChanged<String> onEdited;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final error = loginError ?? passwordError;
    return DialogCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                const DialogIconTile(Icons.lock_outline),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Current login', style: t.cardTitle),
                      Text(subtitle, style: t.description),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LabeledField(
                        label: 'Login',
                        error: loginError != null,
                        child: ConfigureTextField(
                          fieldKey: const ValueKey('configure-current-login'),
                          controller: login,
                          focusNode: loginFocus,
                          enabled: enabled,
                          hasError: loginError != null,
                          autofocus: true,
                          onChanged: () => onEdited('currentLogin'),
                          onSubmitted: onSubmitted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: LabeledField(
                        label: 'Password',
                        error: passwordError != null,
                        child: ConfigureTextField(
                          fieldKey: const ValueKey(
                            'configure-current-password',
                          ),
                          controller: password,
                          focusNode: passwordFocus,
                          enabled: enabled,
                          hasError: passwordError != null,
                          secret: true,
                          onChanged: () => onEdited('currentPassword'),
                          onSubmitted: onSubmitted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FieldHelp(
                  error ?? '',
                  tone: error == null
                      ? FieldHelpTone.muted
                      : FieldHelpTone.error,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
