import 'package:material_ui/material_ui.dart';

import '../../../domain/panel_icons.dart';

/// The Material outlined glyph of each key in `kPanelIcons`.
const Map<String, IconData> kPanelIconData = {
  'image': Icons.image_outlined,
  'light': Icons.lightbulb_outline,
  'shutter': Icons.camera_outlined,
  'blend': Icons.layers_outlined,
  'geometry': Icons.grid_on_outlined,
  'palette': Icons.palette_outlined,
  // The glyphs of the General tab's Lens shift and Input cards.
  'lens': Icons.center_focus_weak,
  'input': Icons.input,
  'tune': Icons.tune,
  'star': Icons.star_outline,
  'desktop': Icons.desktop_windows_outlined,
  'visibility_off': Icons.visibility_off_outlined,
  'code': Icons.code,
  'settings': Icons.settings_outlined,
  'power': Icons.power_settings_new,
  'brightness': Icons.brightness_6_outlined,
  'contrast': Icons.contrast,
  'color': Icons.color_lens_outlined,
  'text': Icons.text_fields,
  'language': Icons.language,
  'audio': Icons.volume_up_outlined,
  'mute': Icons.volume_off_outlined,
  'video': Icons.videocam_outlined,
  'movie': Icons.movie_outlined,
  'slideshow': Icons.slideshow_outlined,
  'aspect': Icons.aspect_ratio,
  'crop': Icons.crop,
  'zoom': Icons.zoom_in,
  'focus': Icons.center_focus_strong_outlined,
  'grid': Icons.grid_view_outlined,
  'flip': Icons.flip,
  'rotate': Icons.rotate_right,
  'sync': Icons.sync,
  'link': Icons.link,
  'timer': Icons.timer_outlined,
  'schedule': Icons.schedule,
  'lock': Icons.lock_outline,
  'build': Icons.build_outlined,
  'bolt': Icons.bolt,
  'eco': Icons.eco_outlined,
  'view_3d': Icons.view_in_ar_outlined,
  'pip': Icons.picture_in_picture_alt_outlined,
  'cable': Icons.cable,
  'cast': Icons.cast,
  'sensors': Icons.sensors,
  'sun': Icons.wb_sunny_outlined,
  'theater': Icons.theaters_outlined,
  'home': Icons.home_outlined,
};

/// The glyph for [key]; a key this version does not know reads as `tune`.
IconData panelIconData(String key) =>
    kPanelIconData[key] ?? kPanelIconData[kDefaultPanelIcon]!;
