import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';

const _loginHint = 'Sent only if the projector is in protected mode';

// The heading row (lock tile, title, subtitle) is the same height in the
// full card and in Discover's one-row card, field-high with the same
// padding, so switching tabs moves neither the card's text nor what is
// under it.
// 12 + 40 + 12 + borders = 66: 8 px over the one-row card's old 58, which
// the 8 px smaller gap above it gives back, so Discover's list keeps its
// height.
const _headingPadding = EdgeInsets.fromLTRB(16, 12, 16, 12);

class _LoginHeading extends StatelessWidget {
  const _LoginHeading({required this.subtitle, this.subtitleIcon});

  final String subtitle;

  /// A small icon before [subtitle].
  final IconData? subtitleIcon;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Row(
      children: [
        const DialogIconTile(Icons.lock_outline),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Projector login',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.cardTitle,
              ),
              if (subtitleIcon == null)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.description,
                )
              else
                Row(
                  children: [
                    Icon(subtitleIcon, size: 14, color: t.secondary),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.description,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Projector login of Add Projectors and Edit Projector. There is no
/// "protected" switch: the projector says whether it wants a login when the
/// app connects, so the fields are always there and optional.
class ProjectorLoginCard extends StatelessWidget {
  const ProjectorLoginCard({
    super.key,
    required this.login,
    required this.password,
    this.lastUsed = false,
    this.wrongLogin = false,
    this.autofocusLogin = false,
    this.onSubmitted,
  });

  final TextEditingController login;
  final TextEditingController password;

  /// The fields still hold the login saved from the last add.
  final bool lastUsed;

  /// The projector rejected this login: warning border and a note.
  final bool wrongLogin;
  final bool autofocusLogin;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sc = AppStatusColors.of(context);
    final t = AppText.of(context);
    return DialogCard(
      borderColor: wrongLogin ? sc.warning.withValues(alpha: 0.7) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: _headingPadding,
            child: SizedBox(
              height: dialogFieldHeight,
              child: Row(
                children: [
                  const Expanded(child: _LoginHeading(subtitle: _loginHint)),
                  if (lastUsed) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.history, size: 14, color: t.secondary),
                    const SizedBox(width: 5),
                    Text(
                      'Last used',
                      style: t.caption.copyWith(color: t.secondary),
                    ),
                  ],
                  const SizedBox(width: 12),
                  const _OptionalPill(),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Login',
                    child: LoginField(
                      controller: login,
                      autofocus: autofocusLogin,
                      onSubmitted: onSubmitted,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: LabeledField(
                    label: 'Password',
                    child: PasswordField(
                      controller: password,
                      onSubmitted: onSubmitted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (wrongLogin)
            Container(
              color: sc.warningContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: sc.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'The projector rejected this login. '
                      'Check the login and password.',
                      style: t.label.copyWith(color: sc.warning),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The one-row variant (Discover, and Projector Network Setup's Add dialog):
/// the label goes inside each narrow field.
///
/// The defaults are Discover's. The options are for the Add dialog: its
/// subtitle (`Last used` with an icon), a card of a fixed [height] that
/// centres the row, the names of the fields kept in front of the value, the
/// login field focused on open, and Enter in either field.
class CompactProjectorLogin extends StatelessWidget {
  const CompactProjectorLogin({
    super.key,
    required this.login,
    required this.password,
    this.lastUsed = false,
    this.subtitle,
    this.subtitleIcon,
    this.fixedLabels = false,
    this.loginWidth = 180,
    this.passwordWidth = 200,
    this.height,
    this.autofocusLogin = false,
    this.onSubmitted,
  });

  final TextEditingController login;
  final TextEditingController password;
  final bool lastUsed;

  /// Replaces the words under the title (`Last used, optional` or
  /// `Optional`).
  final String? subtitle;
  final IconData? subtitleIcon;

  /// The names `Login` and `Password` stay in front of the value, in the
  /// tertiary colour, instead of a hint that goes once the field is filled
  /// or focused.
  final bool fixedLabels;

  /// The fields' widths: the names in front of the values take room.
  final double loginWidth;
  final double passwordWidth;

  /// The card's own height, with the row centred in it. Null: the row's own
  /// 40 px plus the padding.
  final double? height;
  final bool autofocusLogin;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final row = SizedBox(
      height: dialogFieldHeight,
      child: Row(
        children: [
          Expanded(
            child: _LoginHeading(
              subtitle:
                  subtitle ?? (lastUsed ? 'Last used, optional' : 'Optional'),
              subtitleIcon: subtitleIcon,
            ),
          ),
          const SizedBox(width: 12),
          // No labels in these narrow fields: a hint (or the fixed label)
          // names each one. Fixed widths, the heading takes the rest:
          // Flexible fields left their unused share empty at the right, so
          // Password stopped short of the card's padding.
          SizedBox(
            width: loginWidth,
            child: LoginField(
              controller: login,
              hintText: fixedLabels ? null : 'Login',
              fixedLabel: fixedLabels ? 'Login' : null,
              autofocus: autofocusLogin,
              onSubmitted: onSubmitted,
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: passwordWidth,
            child: PasswordField(
              controller: password,
              hintText: fixedLabels ? null : 'Password',
              fixedLabel: fixedLabels ? 'Password' : null,
              onSubmitted: onSubmitted,
            ),
          ),
        ],
      ),
    );
    final fixedHeight = height;
    return SizedBox(
      height: fixedHeight,
      child: DialogCard(
        child: fixedHeight == null
            ? Padding(padding: _headingPadding, child: row)
            : Padding(
                padding: _headingPadding.copyWith(top: 0, bottom: 0),
                child: Center(child: row),
              ),
      ),
    );
  }
}

/// The login field: a ✕ inside clears it, since it comes prefilled with
/// the last used login and a projector without protection needs none.
class LoginField extends StatefulWidget {
  const LoginField({
    super.key,
    required this.controller,
    this.hintText,
    this.fixedLabel,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;

  /// Names the field while it is empty and not focused (Discover, where
  /// the fields have no label above them).
  final String? hintText;

  /// Names the field for good, in front of the value (see [_FixedLabel]).
  final String? fixedLabel;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  @override
  State<LoginField> createState() => _LoginFieldState();
}

class _LoginFieldState extends State<LoginField> with _FocusHint {
  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey('projector-login'),
      controller: widget.controller,
      focusNode: focusNode,
      autofocus: widget.autofocus,
      style: plainFieldStyle,
      onSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: _FixedLabel.apply(
        widget.fixedLabel,
        dialogFieldDecoration(
          context,
          hintText: hintFor(widget.hintText),
          suffixIcon: _FieldActions(
            children: [
              _ClearButton(
                key: const ValueKey('clear-login'),
                controller: widget.controller,
                tooltip: 'Clear login',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A password field, hidden until the eye button shows it, with the same
/// ✕ as [LoginField].
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.hintText,
    this.fixedLabel,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hintText;
  final String? fixedLabel;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> with _FocusHint {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      key: const ValueKey('projector-password'),
      controller: widget.controller,
      focusNode: focusNode,
      obscureText: !_visible,
      style: plainFieldStyle,
      onSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: _FixedLabel.apply(
        widget.fixedLabel,
        dialogFieldDecoration(
          context,
          hintText: hintFor(widget.hintText),
          suffixIcon: _FieldActions(
            children: [
              _ClearButton(
                key: const ValueKey('clear-password'),
                controller: widget.controller,
                tooltip: 'Clear password',
              ),
              _SmallIconButton(
                tooltip: _visible ? 'Hide password' : 'Show password',
                icon: _visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: cs.onSurfaceVariant,
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A field's name kept in front of its value (the Add dialog's card, where the
/// board draws `Login operator`): tertiary like a hint, but always there.
class _FixedLabel extends StatelessWidget {
  const _FixedLabel(this.label);

  /// Draws [label] as the field's leading icon: a `prefix` is shown only
  /// while the field is focused or filled, so an empty field lost its name.
  /// The 12 px of the field's own padding are in the label, so the value
  /// starts where it did behind a prefix. Null: the decoration as it is.
  static InputDecoration apply(String? label, InputDecoration decoration) =>
      label == null
      ? decoration
      : decoration.copyWith(
          prefixIcon: _FixedLabel(label),
          prefixIconConstraints: const BoxConstraints(),
        );

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 8),
      child: Text(label, style: t.description.copyWith(color: t.tertiary)),
    );
  }
}

/// The field's own focus node, and its hint shown only while unfocused: a
/// hint here names the field, so it goes as soon as the user is in it.
mixin _FocusHint<T extends StatefulWidget> on State<T> {
  final focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    focusNode.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    focusNode.dispose();
    super.dispose();
  }

  String? hintFor(String? hint) => focusNode.hasFocus ? null : hint;
}

/// The buttons at the end of a field, in a fixed-width row so the ✕
/// appearing or going never changes the field's text area.
class _FieldActions extends StatelessWidget {
  const _FieldActions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// ✕ that empties [controller]; keeps its place while the field is empty.
class _ClearButton extends StatelessWidget {
  const _ClearButton({
    super.key,
    required this.controller,
    required this.tooltip,
  });

  final TextEditingController controller;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Visibility(
        visible: controller.text.isNotEmpty,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: _SmallIconButton(
          tooltip: tooltip,
          icon: Icons.close,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          onPressed: controller.clear,
        ),
      ),
    );
  }
}

/// 28 px, so it stays inside the field's 40 px: the default tap target
/// would make the field taller than the others.
class _SmallIconButton extends StatelessWidget {
  const _SmallIconButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return RingFocus(
      // The 28 px face is a circle.
      radius: 14,
      child: IconButton(
        tooltip: tooltip,
        iconSize: 16,
        color: color,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 28, height: 28),
        style: RingFocus.style(
          const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        ),
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }
}

class _OptionalPill extends StatelessWidget {
  const _OptionalPill();

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        'Optional',
        style: t.caption.copyWith(
          fontWeight: FontWeight.w600,
          color: t.secondary,
        ),
      ),
    );
  }
}
