import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/scheduled_commands.dart';
import '../../../domain/panel_icons.dart';
import '../common/dialog_parts.dart';
import '../common/name_value_text.dart';
import '../common/ring_focus.dart';
import '../panel/panel_icon_data.dart';

/// The Command Library's icon for its categories; Shutter keeps the open eye
/// it has always had here.
IconData commandCategoryIcon(CommandCategory? category) => switch (category) {
  null => Icons.grid_view,
  CommandCategory.power => Icons.power_settings_new,
  CommandCategory.shutter => Icons.visibility_outlined,
  CommandCategory.custom => Icons.code,
  _ => panelIconData(defaultIconFor(category.library!)),
};

/// The closed command picker: the command's category tile and name, and a
/// chevron. Opens the panel under it.
class CommandField extends StatelessWidget {
  const CommandField({
    super.key,
    required this.command,
    required this.useCommandString,
    required this.open,
    required this.error,
    required this.onTap,
    this.focusNode,
  });

  /// The corner radius of the field, also its focus ring's.
  static const double radius = 10;

  final ScheduledCommand? command;
  final bool useCommandString;
  final bool open;
  final bool error;
  final VoidCallback onTap;

  /// Where the focus goes back to when the picker closes.
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final shape = BorderRadius.circular(radius);
    final picked = command;
    final String label;
    final IconData icon;
    if (useCommandString) {
      label = 'Command string';
      icon = Icons.code;
    } else if (picked != null) {
      label = picked.label;
      icon = commandCategoryIcon(picked.category);
    } else {
      label = 'Select command';
      icon = Icons.bolt;
    }
    final empty = !useCommandString && picked == null;
    return Semantics(
      button: true,
      expanded: open,
      label: 'Command',
      child: RingFocus(
        radius: radius,
        child: Material(
          color: DialogSurfaces.of(context).field,
          borderRadius: shape,
          child: InkWell(
            key: const ValueKey('command-field'),
            focusNode: focusNode,
            borderRadius: shape,
            onTap: onTap,
            // The ring is the focus look.
            focusColor: Colors.transparent,
            child: Container(
              height: dialogFieldHeight,
              padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
              // Painted over the field, so the 2 px open border doesn't move
              // the content.
              foregroundDecoration: BoxDecoration(
                borderRadius: shape,
                border: Border.all(
                  color: error
                      ? cs.error
                      : open
                      ? cs.primary
                      : cs.outline.withValues(alpha: 0.6),
                  width: open || error ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  DialogIconTile(icon, size: 30, muted: empty),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NameValueText(
                      name: label,
                      style: t.body.copyWith(
                        fontWeight: empty ? null : FontWeight.w500,
                        color: empty ? t.tertiary : null,
                      ),
                    ),
                  ),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: t.secondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
