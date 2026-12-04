import 'package:material_ui/material_ui.dart';

import 'stable_label.dart';

/// What the scan button does right now.
enum NetworkScanAction {
  /// Nothing scanned yet (interfaces still loading, or none to scan on).
  scan('Scan', Icons.radar),
  stop('Stop', Icons.stop),
  again('Scan again', Icons.refresh);

  const NetworkScanAction(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The tonal Scan / Stop / Scan again button beside the interface field. It
/// keeps the width of the longest label so the field next to it never
/// resizes, and the height of the field.
class NetworkSetupScanButton extends StatelessWidget {
  const NetworkSetupScanButton({
    super.key,
    required this.action,
    required this.onPressed,
  });

  final NetworkScanAction action;

  /// Null disables the button.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      key: const ValueKey('network-setup-scan'),
      style: const ButtonStyle(
        // No fade when the button turns on or off (the list of interfaces
        // arriving, a retry): a colour that animates is a flash.
        animationDuration: Duration.zero,
        // The theme's compact density would take 8 px off the 40.
        visualDensity: VisualDensity.standard,
        minimumSize: WidgetStatePropertyAll(Size(0, 40)),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18)),
      ),
      onPressed: onPressed,
      icon: Icon(action.icon, size: 18),
      label: StableLabel(action.label, widest: NetworkScanAction.again.label),
    );
  }
}
