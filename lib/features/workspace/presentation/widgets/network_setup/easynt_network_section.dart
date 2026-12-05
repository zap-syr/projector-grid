import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_network_rules.dart';
import '../../../domain/easynt_network_summary.dart';
import '../common/dialog_parts.dart';
import 'configure_text_field.dart';
import 'field_message_popover.dart';
import 'field_message_summary.dart';

/// The `Network settings` card of Configure projector: a switch row that is
/// off until asked for (nothing about the network is sent while it is off),
/// and when on a `Use DHCP` row and the five address fields. The state lives
/// in the dialog; this only draws it.
///
/// The card keeps its place and size in the dialog's scrolling body. A field
/// with a problem shows it in its own border and icon, the words in a popover
/// over the field while it has the focus or the pointer, and a summary cell
/// next to DNS 2 counts them (and holds the help text while there are none),
/// so no field has a message line reserved under it and a message appearing
/// moves nothing.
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
    required this.ipChanged,
    required this.popovers,
    required this.summaryKey,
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

  /// The error to show for a field now, already filtered by what was
  /// visited.
  final Map<EasyntNetworkField, String?> errors;
  final Map<EasyntNetworkField, List<String>> warnings;

  /// False while a SET is out or once finished: every control is disabled.
  final bool enabled;

  /// The IP address differs from the one the unit has: the help text says the
  /// projector comes back on another address.
  final bool ipChanged;

  /// Decides which field's popover is open; the dialog owns it so Esc can
  /// close a popover before it closes the dialog.
  final FieldMessageController popovers;

  /// On the summary cell, so the dialog can scroll it into view.
  final GlobalKey summaryKey;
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

  /// The fields in the right column: their popover lines up on the right.
  static const _rightColumn = {
    EasyntNetworkField.mask,
    EasyntNetworkField.dns1,
  };

  /// The keys a test reaches the fields by; the message key is on the
  /// field's whole labeled box (label and input).
  static ValueKey<String> fieldKey(EasyntNetworkField field) =>
      ValueKey('configure-net-${field.name}');

  static ValueKey<String> messageKey(EasyntNetworkField field) =>
      ValueKey('configure-net-${field.name}-message');

  /// What a field says now: its error, else its warnings. Nothing with DHCP
  /// on, whose fields are dimmed and not checked.
  List<FieldMessage> _messagesOf(EasyntNetworkField field) {
    if (dhcp) return const [];
    final error = errors[field];
    if (error != null) return [FieldMessage(error, FieldMessageTone.error)];
    return [
      for (final w in warnings[field] ?? const <String>[])
        FieldMessage(w, FieldMessageTone.warning),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final surfaces = DialogSurfaces.of(context);
    final messages = {
      for (final f in EasyntNetworkField.values) f: _messagesOf(f),
    };
    final summary = dhcp
        ? null
        : summarizeProblems([
            for (final f in EasyntNetworkField.values)
              FieldProblems(
                _labels[f]!,
                error: errors[f],
                warnings: warnings[f] ?? const [],
              ),
          ]);
    return FieldMessageLayer(
      controller: popovers,
      messages: messages,
      child: DialogCard(
        key: const ValueKey('configure-network-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The two switch rows are as tall as the board draws them (68 and
            // 56), whatever the switch's own tap target is.
            Container(
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              child: Row(
                children: [
                  const DialogIconTile(Icons.language),
                  const SizedBox(width: 14),
                  Expanded(
                    // Only as tall as its two lines, so the row's own
                    // centring puts them level with the tile and switch.
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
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
                height: 56,
                color: surfaces.editor,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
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
                    _pair(
                      EasyntNetworkField.ip,
                      EasyntNetworkField.mask,
                      messages,
                    ),
                    const SizedBox(height: 12),
                    _pair(
                      EasyntNetworkField.gateway,
                      EasyntNetworkField.dns1,
                      messages,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _field(EasyntNetworkField.dns2, messages),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: FieldMessageSummary(
                            key: summaryKey,
                            summary: summary,
                            help: easyntNetworkHelpText(
                              dhcp: dhcp,
                              ipChanged: ipChanged,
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
      ),
    );
  }

  Widget _pair(
    EasyntNetworkField left,
    EasyntNetworkField right,
    Map<EasyntNetworkField, List<FieldMessage>> messages,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _field(left, messages)),
      const SizedBox(width: 16),
      Expanded(child: _field(right, messages)),
    ],
  );

  Widget _field(
    EasyntNetworkField field,
    Map<EasyntNetworkField, List<FieldMessage>> messages,
  ) {
    final error = errors[field];
    final active = enabled && !dhcp;
    final own = messages[field]!;
    return FieldMessageAnchor(
      key: messageKey(field),
      id: field,
      controller: popovers,
      focusNode: focus[field]!,
      messages: own,
      alignEnd: _rightColumn.contains(field),
      child: LabeledField(
        label: _labels[field]!,
        error: error != null && !dhcp,
        disabled: dhcp,
        child: ConfigureTextField(
          fieldKey: fieldKey(field),
          controller: controllers[field]!,
          focusNode: focus[field]!,
          enabled: active,
          hasError: error != null && !dhcp,
          mono: true,
          statusSlot: true,
          messages: own,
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
      ),
    );
  }
}
