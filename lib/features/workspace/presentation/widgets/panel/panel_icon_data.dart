import 'package:material_ui/material_ui.dart';

import '../../../domain/panel_icons.dart';

/// The Material outlined glyph of each key in `kPanelIcons`.
const Map<String, IconData> kPanelIconData = {
  'image': Icons.image_outlined,
  'palette': Icons.palette_outlined,
  'brightness': Icons.light_mode_outlined,
  'contrast': Icons.contrast,
  'blur': Icons.blur_on_outlined,
  'filter': Icons.filter_list,
  'tune': Icons.tune,
  'blend': Icons.layers_outlined,
  'grid': Icons.grid_on_outlined,
  'crop': Icons.crop,
  'aspect': Icons.aspect_ratio,
  'focus': Icons.center_focus_strong_outlined,
  'movie': Icons.movie_outlined,
  'theater': Icons.curtains_outlined,
  'comedy': Icons.theater_comedy_outlined,
  'festival': Icons.festival_outlined,
  'stadium': Icons.stadium_outlined,
  'slideshow': Icons.slideshow_outlined,
  'video': Icons.videocam_outlined,
  'star': Icons.star_outline,
  'flag': Icons.flag_outlined,
  'bookmark': Icons.bookmark_border,
  'label': Icons.label_outline,
  'music': Icons.music_note_outlined,
  'light': Icons.lightbulb_outline,
  'bolt': Icons.bolt_outlined,
  // A ring around a smaller one: `focus` is a ring inside corner brackets.
  'lens': Icons.adjust_outlined,
  'visible': Icons.visibility_outlined,
  'visibility_off': Icons.visibility_off_outlined,
  'flip': Icons.flip,
  'timer': Icons.timer_outlined,
  'schedule': Icons.schedule,
  'power': Icons.power_settings_new,
  'settings': Icons.settings_outlined,
  'build': Icons.build_outlined,
  'rotate': Icons.rotate_right,
  'input': Icons.input,
  'cable': Icons.cable,
  'cast': Icons.cast,
  'desktop': Icons.desktop_windows_outlined,
  'lan': Icons.lan_outlined,
  'wifi': Icons.wifi,
  'sync': Icons.sync,
  'link': Icons.link,
  'audio': Icons.volume_up_outlined,
  'mic': Icons.mic_none_outlined,
  'home': Icons.home_outlined,
  'code': Icons.code,
};

/// Keys an older version offered with a glyph of their own that the picker no
/// longer shows. A stored one still draws as it did.
const Map<String, IconData> kLegacyPanelIconData = {
  'shutter': Icons.camera_outlined,
  'text': Icons.text_fields,
  'language': Icons.language,
  'mute': Icons.volume_off_outlined,
  'zoom': Icons.zoom_in,
  'lock': Icons.lock_outline,
  'eco': Icons.eco_outlined,
  'view_3d': Icons.view_in_ar_outlined,
  'pip': Icons.picture_in_picture_alt_outlined,
  'sensors': Icons.sensors_outlined,
};

/// A page of the panel, wherever one is named: the panel menu's Manage Pages,
/// a page in the Move to Page list, the page dialogs' title bars. Two stacked
/// sheets, which the layers glyph of the icon picker is not.
const IconData kPanelPageIcon = Icons.filter_none_outlined;

/// The glyph for [key]; a key this version does not know reads as `tune`.
IconData panelIconData(String key) {
  final drawn = kLegacyPanelIconAliases[key] ?? key;
  return kPanelIconData[drawn] ??
      kLegacyPanelIconData[drawn] ??
      kPanelIconData[kDefaultPanelIcon]!;
}
