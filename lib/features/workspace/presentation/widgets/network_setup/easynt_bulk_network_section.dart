import 'package:material_ui/material_ui.dart';

import '../../../domain/easynt_bulk_network_rules.dart';
import '../../../domain/easynt_network_rules.dart';
import '../../../domain/easynt_network_summary.dart';
import '../common/dialog_parts.dart';
import 'field_message_popover.dart';
import 'field_message_summary.dart';
import 'network_field_cell.dart';

/// The `Assign new IP addresses` card of the bulk Configure dialog: a switch
/// row that is off until asked for (nothing about the network is sent while it
/// is off), and when on the starting IP, the subnet mask and the gateway, a
/// summary cell and the line that says which addresses they make. The state
/// lives in the dialog; this only draws it.
///
/// It is built like Configure projector's `Network settings`: a field with a
/// problem shows it in its own border and icon, the words in a popover over the
/// field while it has the focus or the pointer, and the summary cell counts
/// them (and holds the help text while there are none). Nothing under a field
/// is reserved, so a message coming or going moves nothing, and the card is as
/// tall in every state.
class EasyntBulkNetworkSection extends StatelessWidget {
  const EasyntBulkNetworkSection({
    super.key,
    required this.on,
    required this.controllers,
    required this.focus,
    required this.errors,
    required this.warnings,
    required this.rangeHelp,
    required this.popovers,
    required this.summaryKey,
    required this.onToggle,
    required this.onEdited,
    required this.onSubmitted,
  });

  /// The three fields, in the order they are on screen.
  static const fields = [
    EasyntNetworkField.ip,
    EasyntNetworkField.mask,
    EasyntNetworkField.gateway,
  ];

  /// `Assign new IP addresses` is on: the card is open and will be sent.
  final bool on;
  final Map<EasyntNetworkField, TextEditingController> controllers;
  final Map<EasyntNetworkField, FocusNode> focus;

  /// The error to show for a field now, already filtered by what was
  /// visited.
  final Map<EasyntNetworkField, String?> errors;
  final Map<EasyntNetworkField, List<String>> warnings;

  /// The line under the fields: the range the addresses make.
  final String rangeHelp;

  /// Decides which field's popover is open; the dialog owns it so Esc can
  /// close a popover before it closes the dialog.
  final FieldMessageController popovers;

  /// On the summary cell, so the dialog can scroll it into view.
  final GlobalKey summaryKey;
  final ValueChanged<bool> onToggle;
  final ValueChanged<EasyntNetworkField> onEdited;
  final VoidCallback onSubmitted;

  static const _labels = {
    EasyntNetworkField.ip: 'Starting IP',
    EasyntNetworkField.mask: 'Subnet mask',
    EasyntNetworkField.gateway: 'Gateway',
  };

  /// The keys a test reaches the fields by; the message key is on the field's
  /// whole labeled box (label and input).
  static ValueKey<String> fieldKey(EasyntNetworkField field) =>
      ValueKey('bulk-net-${field.name}');

  static ValueKey<String> messageKey(EasyntNetworkField field) =>
      ValueKey('bulk-net-${field.name}-message');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final messages = {
      for (final f in fields)
        f: fieldMessagesOf(errors[f], warnings[f] ?? const []),
    };
    final summary = summarizeProblems([
      for (final f in fields)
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
        key: const ValueKey('bulk-network-card'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NetworkSwitchHeader(
              title: 'Assign new IP addresses',
              subtitle: 'One address per projector, counting up',
              switchKey: const ValueKey('bulk-network-switch'),
              value: on,
              onChanged: onToggle,
            ),
            if (on) ...[
              Container(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _field(EasyntNetworkField.ip, messages),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _field(EasyntNetworkField.mask, messages),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _field(EasyntNetworkField.gateway, messages),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: FieldMessageSummary(
                            key: summaryKey,
                            summary: summary,
                            help: kEasyntBulkMovedHelp,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                child: SizedBox(
                  height: 18,
                  child: FieldHelp(
                    rangeHelp,
                    key: const ValueKey('bulk-net-range'),
                    maxLines: 1,
                    monoAddresses: true,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _field(
    EasyntNetworkField field,
    Map<EasyntNetworkField, List<FieldMessage>> messages,
  ) => NetworkFieldCell(
    anchorKey: messageKey(field),
    id: field,
    label: _labels[field]!,
    fieldKey: fieldKey(field),
    controller: controllers[field]!,
    focusNode: focus[field]!,
    popovers: popovers,
    messages: messages[field]!,
    hasError: errors[field] != null,
    enabled: true,
    dimmed: false,
    alignEnd: field == EasyntNetworkField.mask,
    // Empty keeps each unit's own gateway.
    hintText: field == EasyntNetworkField.gateway
        ? 'Keep current gateway'
        : null,
    onChanged: () => onEdited(field),
    onSubmitted: onSubmitted,
  );
}
