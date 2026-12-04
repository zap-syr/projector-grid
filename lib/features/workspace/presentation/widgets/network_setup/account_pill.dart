import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';

/// The `Not set up` / `Set up` / `Unsupported` pill of a unit, in the table
/// row and on the Configure projector card.
class AccountPill extends StatelessWidget {
  const AccountPill({super.key, required this.device});

  final EasyntDevice device;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return switch (device.accountStatus) {
      EasyntAccountStatus.notSetUp => StatusPill(
        label: 'Not set up',
        color: AppStatusColors.of(context).warning,
        icon: Icons.lock_open,
      ),
      EasyntAccountStatus.setUp => StatusPill(
        label: 'Set up',
        color: t.secondary,
        icon: Icons.lock_outline,
      ),
      EasyntAccountStatus.unsupported => CustomTooltip(
        message:
            'Protocol ${device.protocol}; setting the account is not '
            'supported yet',
        child: StatusPill(label: 'Unsupported', color: t.tertiary),
      ),
    };
  }
}
