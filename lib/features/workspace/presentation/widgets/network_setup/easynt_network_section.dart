import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_network_rules.dart';
import '../common/dialog_parts.dart';
import 'configure_text_field.dart';

/// The `Network settings` card of Configure projector: a switch row that is
/// off until asked for (nothing about the network is sent while it is off),
/// and when on a `Use DHCP` row and the five address fields. The state lives
/// in the dialog; this only draws it.
///
/// The card keeps its place and size in the dialog's scrolling body; what
/// opens is below the switch row, and every message has a line reserved
/// under its field, so a message appearing moves nothing.
class EasyntNetworkSection extends StatelessWidget {
  const EasyntNetworkSection({
    super.key,
    required this.on,
    required this.dhcp,
    required this.controllers,
    required this.focus,
    required this.errors,
    required this.warnings,
    required this.enabled,
    required this.onToggle,
    required this.onDhcp,
    required this.onEdited,
    required this.onSubmitted,
  });

  /// `Network settings` is on: the section is open and will be sent.
  final bool on;

  /// `Use DHCP` is on: the static fields are dimmed and not sent.
  final bool dhcp;
  final Map<EasyntNetworkField, TextEditingController> controllers;
  final Map<EasyntNetworkField, FocusNode> focus;

  /// The error to show under a field now, already filtered by what was
  /// visited.
  final Map<EasyntNetworkField, String?> errors;
  final Map<EasyntNetworkField, List<String>> warnings;

  /// False while a SET is out or once finished: every control is disabled.
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onDhcp;
  final ValueChanged<EasyntNetworkField> onEdited;
  final VoidCallback onSubmitted;

  static const _labels = {
    EasyntNetworkField.ip: 'IP address',
    EasyntNetworkField.mask: 'Subnet mask',
    EasyntNetworkField.gateway: 'Gateway',
    EasyntNetworkField.dns1: 'DNS 1',
    EasyntNetworkField.dns2: 'DNS 2',
  };

  /// The fields that may stay empty (unset).
  static const _optional = {
    EasyntNetworkField.gateway,
    EasyntNetworkField.dns1,
    EasyntNetworkField.dns2,
  };

  /// The keys a test reaches the fields by.
  static ValueKey<String> fieldKey(EasyntNetworkField field) =>
      ValueKey('configure-net-${field.name}');

  static ValueKey<String> messageKey(EasyntNetworkField field) =>
      ValueKey('configure-net-${field.name}-message');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final surfaces = DialogSurfaces.of(context);
    return DialogCard(
      key: const ValueKey('configure-network-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const DialogIconTile(Icons.language),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Network settings', style: t.cardTitle),
                      Text(
                        'IP address, subnet, gateway, DNS',
                        style: t.description,
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: const ValueKey('configure-network-switch'),
                  value: on,
                  onChanged: enabled ? onToggle : null,
                ),
              ],
            ),
          ),
          if (on) ...[
            Container(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
            Container(
              color: surfaces.editor,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(child: Text('Use DHCP', style: t.label)),
                  Switch(
                    key: const ValueKey('configure-dhcp-switch'),
                    value: dhcp,
                    onChanged: enabled ? onDhcp : null,
                  ),
                ],
              ),
            ),
            Container(
              height: 1,
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _pair(EasyntNetworkField.ip, EasyntNetworkField.mask),
                  const SizedBox(height: 12),
                  _pair(EasyntNetworkField.gateway, EasyntNetworkField.dns1),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _field(EasyntNetworkField.dns2)),
                      const SizedBox(width: 16),
                      Expanded(
                        // Level with the DNS 2 input: the label above it is
                        // one line and 6 px of gap.
                        child: Padding(
                          padding: const EdgeInsets.only(top: 23),
                          child: Text(
                            dhcp
                                ? 'The address comes from the DHCP server. '
                                      'Discovery re-checks it by MAC.'
                                : 'The projector reconnects on the new '
                                      'address. Discovery re-checks it by '
                                      'MAC.',
                            style: t.description,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pair(EasyntNetworkField left, EasyntNetworkField right) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _field(left)),
      const SizedBox(width: 16),
      Expanded(child: _field(right)),
    ],
  );

  Widget _field(EasyntNetworkField field) {
    final error = errors[field];
    final active = enabled && !dhcp;
    return LabeledField(
      label: _labels[field]!,
      error: error != null && !dhcp,
      disabled: dhcp,
      help: _NoteSlot(
        key: messageKey(field),
        // The IP address can carry two warnings, and the other-subnet one is
        // long: it gets a third line.
        lines: field == EasyntNetworkField.ip ? 3 : 2,
        error: dhcp ? null : error,
        warnings: dhcp ? const [] : warnings[field] ?? const [],
      ),
      child: ConfigureTextField(
        fieldKey: fieldKey(field),
        controller: controllers[field]!,
        focusNode: focus[field]!,
        enabled: active,
        hasError: error != null && !dhcp,
        mono: true,
        // No input filter: a paste such as `192.168.0.1/24` must not lose
        // the `/` and read as another valid address. What is typed stays as
        // typed and the check says it is not an address.
        //
        // Gateway and both DNS are optional, and empty means unset.
        //
        // A disabled field (DHCP, sending, a result) shows none: its dimmed
        // values would read lighter than a placeholder in the tertiary
        // colour.
        hintText: _optional.contains(field) && active ? '0.0.0.0' : null,
        onChanged: () => onEdited(field),
        onSubmitted: onSubmitted,
      ),
    );
  }
}

/// The line or lines under a field that hold its message: an error, else its
/// warnings. The slot is [lines] lines tall whether it holds one message or
/// none, so a message appearing never moves the field below it; a message
/// longer than the slot is cut and gives its full text in a tooltip.
class _NoteSlot extends StatelessWidget {
  const _NoteSlot({
    super.key,
    required this.lines,
    required this.error,
    required this.warnings,
  });

  final int lines;
  final String? error;
  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    // One line each, the last taking what is left of the slot. More warnings
    // than lines (only with this PC's address, a duplicate, a link-local one
    // and another subnet at once) drop the least important ones.
    final notes = [
      if (error != null) (error!, FieldHelpTone.error),
      if (error == null)
        for (final w in warnings) (w, FieldHelpTone.warning),
    ].take(lines).toList();
    return Stack(
      children: [
        // The slot's height, laid out and never shown.
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Text(List.filled(lines, 'M').join('\n'), style: t.description),
        ),
        if (notes.isNotEmpty)
          Positioned.fill(
            child: ClipRect(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < notes.length; i++)
                    // Every line but the last takes one line, the last the
                    // rest of the slot.
                    FieldHelp(
                      notes[i].$1,
                      tone: notes[i].$2,
                      maxLines: i == notes.length - 1 ? lines - i : 1,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
