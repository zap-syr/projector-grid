import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../common/dialog_parts.dart';

/// The bulk Configure dialog's network settings are a later step (the common
/// subnet and gateway, and sequential addresses): the row is here, off and
/// disabled, so the dialog already has its final shape and nothing moves when
/// they arrive. The single dialog's working section is
/// `EasyntNetworkSection`.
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
