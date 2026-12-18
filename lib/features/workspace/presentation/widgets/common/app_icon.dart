import 'package:material_ui/material_ui.dart';

/// The app's icon with the rounded corners and the soft shadow of About's
/// header, at any [size] (80 in About, 44 in the update dialog). Radius and
/// shadow scale with the size so every use is the same picture.
class AppIcon extends StatelessWidget {
  const AppIcon({super.key, this.size = 80});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scale = size / 80;
    final radius = BorderRadius.circular(18 * scale);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 22 * scale,
            offset: Offset(0, 8 * scale),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          'assets/launcher_icon/app_icon_160.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}
