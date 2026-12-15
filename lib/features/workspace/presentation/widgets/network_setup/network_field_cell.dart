import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/app_switch.dart';
import '../common/dialog_parts.dart';
import 'activation_key_guard.dart';
import 'configure_text_field.dart';
import 'field_message_popover.dart';

/// What a field says: its error alone (a field has at most one, and it
/// outranks the warnings), else its warnings in the check's order.
List<FieldMessage> fieldMessagesOf(String? error, List<String> warnings) {
  if (error != null) return [FieldMessage(error, FieldMessageTone.error)];
  return [for (final w in warnings) FieldMessage(w, FieldMessageTone.warning)];
}

/// The head of a network card: an icon tile, a title and a subtitle, and the
/// card's switch, 68 px high as the boards draw it whatever the switch's own
/// tap target is. Shared by the single dialog's `Network settings` and the bulk
/// dialog's `Assign new IP addresses`.
///
/// A held Space or Enter on the switch toggles it once per press, never with
/// every key repeat, and a click on it gives it the focus (a click on a switch
/// does not, so the focus would fall to the dialog and the next Tab would
/// start again from its top).
class NetworkSwitchHeader extends StatefulWidget {
  const NetworkSwitchHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.switchKey,
    required this.value,
    required this.onChanged,
  });

  /// The head's height.
  static const double height = 68;

  final String title;
  final String subtitle;
  final Key switchKey;
  final bool value;

  /// Null draws the switch disabled.
  final ValueChanged<bool>? onChanged;

  @override
  State<NetworkSwitchHeader> createState() => _NetworkSwitchHeaderState();
}

class _NetworkSwitchHeaderState extends State<NetworkSwitchHeader> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final title = widget.title;
    final subtitle = widget.subtitle;
    return Container(
      height: NetworkSwitchHeader.height,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.center,
      child: Row(
        children: [
          const DialogIconTile(Icons.language),
          const SizedBox(width: 14),
          Expanded(
            // Only as tall as its two lines, so the row's own centring puts
            // them level with the tile and switch.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.cardTitle),
                Text(subtitle, style: t.description),
              ],
            ),
          ),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: ActivationKeyGuard.dropRepeats,
            child: Listener(
              // On release, after the press that took the focus off a field
              // (a press outside a field unfocuses it) has been handled.
              onPointerUp: (_) {
                if (widget.onChanged != null) _focus.requestFocus();
              },
              child: AppSwitch(
                switchKey: widget.switchKey,
                focusNode: _focus,
                value: widget.value,
                onChanged: widget.onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One labeled address field of a network card (UI-R-106): a mono field with
/// an 18 px status slot at its end, whose problem shows in its border and icon
/// and in the popover [FieldMessageAnchor] draws over it. Nothing is reserved
/// under it, so a message coming or going moves nothing.
///
/// [anchorKey] is on the [FieldMessageAnchor] around the whole labeled box
/// (label and input): what a test measures and reads the messages from.
class NetworkFieldCell extends StatelessWidget {
  const NetworkFieldCell({
    super.key,
    required this.anchorKey,
    required this.id,
    required this.label,
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.popovers,
    required this.messages,
    required this.hasError,
    required this.enabled,
    required this.dimmed,
    required this.alignEnd,
    required this.hintText,
    required this.onChanged,
    required this.onSubmitted,
  });

  final Key anchorKey;

  /// What the popover controller knows the field by.
  final Object id;
  final String label;

  /// The key of the text field itself.
  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final FieldMessageController popovers;

  /// What the field says now: its error, else its warnings.
  final List<FieldMessage> messages;

  /// The error shows: red border and label.
  final bool hasError;

  /// False draws the field disabled: no focus, no caret, no click.
  final bool enabled;

  /// The label dims with a field that is switched off (DHCP).
  final bool dimmed;

  /// The field is in the right column: its popover lines up on the right.
  final bool alignEnd;

  /// The placeholder, in the field's mono font; null shows none.
  final String? hintText;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return FieldMessageAnchor(
      key: anchorKey,
      id: id,
      controller: popovers,
      focusNode: focusNode,
      messages: messages,
      alignEnd: alignEnd,
      child: LabeledField(
        label: label,
        error: hasError,
        disabled: dimmed,
        child: ConfigureTextField(
          fieldKey: fieldKey,
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          hasError: hasError,
          mono: true,
          statusSlot: true,
          messages: messages,
          // No input filter: a paste such as `192.168.0.1/24` must not lose
          // the `/` and read as another valid address. What is typed stays as
          // typed and the check says it is not an address.
          //
          // A disabled field shows no placeholder: its dimmed values would
          // read lighter than a placeholder in the tertiary colour.
          hintText: hintText,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
        ),
      ),
    );
  }
}
