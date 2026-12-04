import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/dialog_parts.dart';

/// The network fields (IP address, subnet, gateway, DNS) are a later step:
/// the row is here, off and disabled, so a Configure dialog already has its
/// final shape and nothing moves when they arrive. Shared by the single and
/// the bulk dialogs.
class NetworkSettingsRow extends StatelessWidget {
  const NetworkSettingsRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.switchKey,
  });

  final String title;
  final String subtitle;

  /// The key of the (disabled) switch, so a test reaches it.
  final Key switchKey;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return DialogCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const DialogIconTile(Icons.language, muted: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.cardTitle.copyWith(color: t.disabled)),
                Text(
                  subtitle,
                  style: t.description.copyWith(color: t.disabled),
                ),
              ],
            ),
          ),
          Switch(key: switchKey, value: false, onChanged: null),
        ],
      ),
    );
  }
}
