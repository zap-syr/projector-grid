import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/dialog_parts.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'configure_text_field.dart';
import 'current_login_card.dart';
import 'easynt_bulk_result_dialog.dart';
import 'field_visits.dart';
import 'network_settings_row.dart';
import 'network_setup_columns.dart';
import 'new_account_fields.dart';
import 'press_lock.dart';
import 'stable_size.dart';

/// Tools, Projector Network Setup, `Configure (N)`: one name pattern and one
/// login for every ticked unit, with the name each unit would get listed
/// under the fields. Pressing Configure N writes nothing itself: it hands the
/// SETs to the result dialog, which sends them one unit at a time.
class EasyntBulkConfigureDialog extends StatefulWidget {
  const EasyntBulkConfigureDialog({super.key, required this.devices});

  /// The ticked units, in table order.
  final List<EasyntDevice> devices;

  /// Opens the form and, when Configure N is pressed, the result dialog on
  /// top of it; returns what the result dialog hands back, or null when the
  /// form was closed without sending. The barrier stays dismissible: a route
  /// whose barrier is not drops Escape too once a mouse click moved focus off
  /// the dialog. The dialog itself ignores a barrier click right after it
  /// opened.
  static Future<EasyntBulkResult?> run(
    BuildContext context, {
    required List<EasyntDevice> devices,
    required String interfaceAddress,
  }) async {
    final jobs = await showDialog<List<EasyntBulkJob>>(
      context: context,
      builder: (_) => EasyntBulkConfigureDialog(devices: devices),
    );
    if (jobs == null || !context.mounted) return null;
    return EasyntBulkResultDialog.show(
      context,
      jobs: jobs,
      interfaceAddress: interfaceAddress,
    );
  }

  @override
  State<EasyntBulkConfigureDialog> createState() =>
      _EasyntBulkConfigureDialogState();
}

class _EasyntBulkConfigureDialogState extends State<EasyntBulkConfigureDialog> {
  final _pattern = TextEditingController();
  final _start = TextEditingController(text: '1');
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _currentLogin = TextEditingController();
  final _currentPassword = TextEditingController();

  late final FieldVisits _visits;

  /// Locked for the double-click interval after Configure N was pressed.
  final _pressLock = PressLock();

  /// Locked for the double-click interval after the dialog opened: the second
  /// click of a double click on Configure (N) lands on this dialog's barrier,
  /// and must not close a dialog that is meant to hold typed credentials.
  final _openLock = PressLock(locked: true);

  List<EasyntDevice> get _devices => widget.devices;

  EasyntBulkCheck get _check => checkEasyntBulk(
    devices: _devices,
    pattern: _pattern.text,
    start: _start.text,
    login: _login.text,
    password: _password.text,
    currentLogin: _currentLogin.text,
    currentPassword: _currentPassword.text,
  );

  @override
  void initState() {
    super.initState();
    _visits = FieldVisits(
      fields: const [
        'pattern',
        'start',
        'login',
        'password',
        'currentLogin',
        'currentPassword',
      ],
      isActive: () => true,
      onChanged: () => setState(() {}),
    );
  }

  @override
  void dispose() {
    _visits.dispose();
    _openLock.dispose();
    _pressLock.dispose();
    _pattern.dispose();
    _start.dispose();
    _login.dispose();
    _password.dispose();
    _currentLogin.dispose();
    _currentPassword.dispose();
    super.dispose();
  }

  void _edited(String field) => setState(() => _visits.edited(field));

  /// Escape or a click on the barrier.
  void _onPopRequest() {
    if (_openLock.locked) return;
    _close();
  }

  void _close() => Navigator.of(context).pop();

  void _configure() {
    if (_pressLock.locked) return;
    final check = _check;
    if (!check.canConfigure) {
      setState(() => _visits.attempted = true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToFirstMessage(),
      );
      return;
    }
    _pressLock.lock();
    Navigator.of(context).pop(check.jobs);
  }

  /// After an attempt that shows messages: the first field with one, in the
  /// order the fields are on screen, is brought into view.
  void _scrollToFirstMessage() {
    if (!mounted) return;
    final check = _check;
    final fields = [
      if (check.anySetUp) ...[
        ('currentLogin', check.currentLoginError, _currentLogin),
        ('currentPassword', check.currentPasswordError, _currentPassword),
      ],
      ('pattern', check.patternError ?? check.nameProblem, _pattern),
      ('start', check.startError, _start),
      ('login', check.loginError, _login),
      ('password', check.passwordError, _password),
    ];
    for (final (field, error, controller) in fields) {
      if (!_visits.messageShows(field, error, controller)) continue;
      _visits.scrollIntoView(field);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          key: const ValueKey('easynt-bulk-dialog'),
          width: math.min(680, constraints.maxWidth),
          height: math.min(780, constraints.maxHeight),
          // Escape and a click on the barrier end here, whatever has focus
          // (with a mouse, focus is on the route's scope, above this
          // widget): every such pop is held back and decided in
          // [_onPopRequest]. The title bar cross and Cancel call [_close]
          // directly.
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _onPopRequest();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogTitleBar(
                  icon: Icons.tune,
                  title: easyntBulkTitle(_devices.length),
                  subtitle: easyntBulkSubtitle(_devices),
                  plainSubtitle: true,
                  onClose: _close,
                ),
                Expanded(
                  child: DialogScrollBody(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                    fillGap: 16,
                    fill: _PreviewCard(check: check),
                    child: _form(context, check),
                  ),
                ),
                _footer(context, check),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, EasyntBulkCheck check) {
    // "Add {n}" is a not-finished-yet message like "Enter a login": typing
    // alone does not show it, leaving the field or an attempt does. The
    // format messages (letters, length) stay immediate.
    final patternError =
        _visits.attempted || _visits.touched.contains('pattern')
        ? check.patternError
        : null;
    final patternHasError = patternError != null || check.nameProblem != null;
    final startError = _visits.shown('start', check.startError, _start);
    final problem = patternError ?? startError ?? check.nameProblem;
    // Names are kept when empty, and a pattern without {n} has no counting.
    final startEnabled = easyntPatternUsesStart(_pattern.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The login the set-up units answer to comes first, like the single
        // dialog's: the dialog opens at the top with its field in focus.
        if (check.anySetUp) ...[
          CurrentLoginCard(
            subtitle: easyntBulkLoginSubtitle(check.setUpCount),
            login: _currentLogin,
            password: _currentPassword,
            loginFocus: _visits.focus['currentLogin']!,
            passwordFocus: _visits.focus['currentPassword']!,
            loginError: _visits.shown(
              'currentLogin',
              check.currentLoginError,
              _currentLogin,
            ),
            passwordError: _visits.shown(
              'currentPassword',
              check.currentPasswordError,
              _currentPassword,
            ),
            enabled: true,
            onEdited: _edited,
            onSubmitted: _configure,
          ),
          const SizedBox(height: 16),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PatternField(
                controller: _pattern,
                focusNode: _visits.focus['pattern']!,
                hasError: patternHasError,
                // With no Current login card this is the first field.
                autofocus: !check.anySetUp,
                nameRules: easyntBulkNameRules(_devices),
                // Not [_edited]: typing is no visit, only leaving the field is.
                onChanged: () => setState(() {}),
                onSubmitted: _configure,
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 128,
              child: _labeled(
                'Start number',
                error: startError != null,
                enabled: startEnabled,
                child: ConfigureTextField(
                  fieldKey: const ValueKey('bulk-start'),
                  controller: _start,
                  focusNode: _visits.focus['start']!,
                  enabled: startEnabled,
                  hasError: startError != null,
                  mono: true,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: () => _edited('start'),
                  onSubmitted: _configure,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // The message replaces the example, and one line is all it gets: long
        // names would wrap it and move every field below.
        problem != null
            ? FieldHelp(problem, tone: FieldHelpTone.error, maxLines: 1)
            : FieldHelp(
                easyntBulkPatternHelp(
                  pattern: _pattern.text,
                  start: _start.text,
                  count: _devices.length,
                ),
                maxLines: 1,
              ),
        const SizedBox(height: 16),
        NewAccountFields(
          login: _login,
          password: _password,
          loginFocus: _visits.focus['login']!,
          passwordFocus: _visits.focus['password']!,
          loginError: _visits.shown('login', check.loginError, _login),
          passwordError: _visits.shown(
            'password',
            check.passwordError,
            _password,
          ),
          help: check.anyNotSetUp
              ? 'The projectors will require this login for NTCONTROL '
                    'afterwards.'
              : 'Leave both empty to keep the current login.',
          enabled: true,
          // Name pattern, above, is the first field when no unit is set up.
          autofocusLogin: false,
          onEdited: _edited,
          onSubmitted: _configure,
        ),
        const SizedBox(height: 16),
        const NetworkSettingsRow(
          title: 'Assign new IP addresses',
          subtitle: 'One address per projector, counting up',
          switchKey: ValueKey('bulk-network-switch'),
        ),
      ],
    );
  }

  Widget _footer(BuildContext context, EasyntBulkCheck check) {
    final t = AppText.of(context);
    return DialogFooter(
      minHeight: DialogFooter.heightWithButton,
      message: Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: t.secondary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Written to each projector over the network',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('bulk-cancel'),
          onPressed: _close,
          child: const Text('Cancel'),
        ),
        // The number counts the units that get a change, so it moves while
        // typing: the button keeps the width of the largest one.
        StableSize(
          widest: FilledButton(
            onPressed: null,
            child: Text('Configure ${_devices.length}'),
          ),
          child: FilledButton(
            key: const ValueKey('bulk-submit'),
            // No colour fade when the button turns on or off while typing: a
            // colour that animates is a flash.
            style: const ButtonStyle(animationDuration: Duration.zero),
            onPressed: check.canConfigure ? _configure : null,
            child: Text('Configure ${check.changeCount}'),
          ),
        ),
      ],
    );
  }
}

/// A label above a field, on the one line height the pattern's label (with
/// its info icon) has, so the two fields of the row line up. The label dims
/// with its field when [enabled] is false.
Widget _labeled(
  String label, {
  required Widget child,
  bool error = false,
  bool enabled = true,
}) => Builder(
  builder: (context) {
    final t = AppText.of(context);
    final style = error
        ? t.label.copyWith(color: Theme.of(context).colorScheme.error)
        : enabled
        ? t.label
        : t.label.copyWith(color: t.disabled);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _labelRowHeight,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(label, style: style),
          ),
        ),
        const SizedBox(height: 6),
        child,
      ],
    );
  },
);

const double _labelRowHeight = 18;

/// `Name pattern` with its info icon, and the field.
class _PatternField extends StatelessWidget {
  const _PatternField({
    required this.controller,
    required this.focusNode,
    required this.hasError,
    required this.autofocus,
    required this.nameRules,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasError;
  final bool autofocus;

  /// What the projector takes as a name, shown in the info tooltip so the
  /// rules are known before an error says them.
  final String nameRules;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _labelRowHeight,
          child: Row(
            children: [
              Text(
                'Name pattern',
                style: hasError ? t.label.copyWith(color: cs.error) : t.label,
              ),
              const SizedBox(width: 6),
              CustomTooltip(
                message:
                    "Leave empty to keep each projector's current name. A "
                    'pattern like PJ{n} renames them; {n} counts up from the '
                    'start number.',
                detail: nameRules,
                maxWidth: 320,
                child: Icon(
                  Icons.info_outline,
                  key: const ValueKey('bulk-pattern-info'),
                  size: 16,
                  color: t.secondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        ConfigureTextField(
          fieldKey: const ValueKey('bulk-pattern'),
          controller: controller,
          focusNode: focusNode,
          hasError: hasError,
          autofocus: autofocus,
          hintText: 'Keep current names',
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      ],
    );
  }
}

/// The units and the name each would get, under the fields. Fills the rest of
/// the body; a long list scrolls the body.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.check});

  final EasyntBulkCheck check;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final count = check.units.length;
    return DialogCard(
      key: const ValueKey('bulk-preview'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
            ),
            child: Row(
              children: [
                Text(
                  count == 1 ? '1 projector' : '$count projectors',
                  style: t.cardTitle,
                ),
                const SizedBox(width: 10),
                Text('resulting name', style: t.description),
              ],
            ),
          ),
          for (var i = 0; i < count; i++)
            _PreviewRow(unit: check.units[i], last: i == count - 1),
        ],
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.unit, required this.last});

  final EasyntBulkUnit unit;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final error = unit.nameError;
    final device = unit.device;
    final row = Container(
      key: ValueKey('bulk-row-${device.mac}'),
      height: kNetworkRowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unit.resultingName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: error == null ? t.primary : cs.error,
                  ),
                ),
                Text(
                  device.model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 124,
            child: Text(
              device.serial,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.monoSmall,
            ),
          ),
          SizedBox(
            width: 152,
            child: Text(formatMac(device.mac), maxLines: 1, style: t.monoSmall),
          ),
        ],
      ),
    );
    return error == null
        ? row
        : CustomTooltip(
            message: error,
            placement: TooltipPlacement.bottom,
            child: row,
          );
  }
}
