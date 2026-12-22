import 'package:material_ui/material_ui.dart';

import '../../../domain/panel_edit_rules.dart';
import '../common/confirm_dialog.dart';

/// How many OSC addresses the question lists before it says how many more.
const int _listedAddresses = 4;

/// Asks [question] with a red [confirmLabel] button; true when it is
/// confirmed. The OSC addresses that stop answering are listed in the
/// question's change box, because an address a show-control system sends to
/// goes quiet without a sign.
Future<bool> confirmPanelDelete(
  BuildContext context,
  PanelDeleteQuestion question, {
  required String confirmLabel,
}) {
  final addresses = question.addresses;
  return confirmDestructive(
    context,
    title: question.title,
    subtitle: question.subtitle,
    confirmLabel: confirmLabel,
    changes: [
      // One lead line, then an address a row, each cut to one line.
      if (addresses.isNotEmpty)
        ConfirmChange(
          icon: Icons.sensors_off_outlined,
          lead: addresses.length == 1
              ? 'This OSC address stops answering'
              : 'These OSC addresses stop answering',
        ),
      for (final a in addresses.take(_listedAddresses))
        ConfirmChange(icon: null, lead: a, monoLead: true, oneLine: true),
      if (addresses.length > _listedAddresses)
        ConfirmChange(
          icon: null,
          lead: 'and ${addresses.length - _listedAddresses} more',
        ),
    ],
  );
}
