/// The icons a panel card can carry. A card stores one of these keys; the
/// desktop maps a key to a Material outlined icon
/// (`panel/panel_icon_data.dart`) and the web page to the same glyph. A key
/// this version does not know is kept as it is and shown as [kDefaultPanelIcon].
library;

import 'command_library/library_entry.dart';

/// One choice in the icon picker.
class PanelIconKey {
  final String key;

  /// The name the picker shows as a tooltip.
  final String tooltip;

  const PanelIconKey(this.key, this.tooltip);
}

/// What a card shows when its key is unknown, and what `New card` presets
/// when nothing suggests another.
const String kDefaultPanelIcon = 'tune';

/// The picker's grid, in reading order.
const List<PanelIconKey> kPanelIcons = [
  PanelIconKey('image', 'Image'),
  PanelIconKey('light', 'Light'),
  PanelIconKey('shutter', 'Shutter'),
  PanelIconKey('blend', 'Blend'),
  PanelIconKey('geometry', 'Geometry'),
  PanelIconKey('palette', 'Palette'),
  PanelIconKey('lens', 'Lens'),
  PanelIconKey('input', 'Input'),
  PanelIconKey('tune', 'Tune'),
  PanelIconKey('star', 'Star'),
  PanelIconKey('desktop', 'Screen'),
  PanelIconKey('visibility_off', 'Hidden'),
  PanelIconKey('code', 'Code'),
  PanelIconKey('settings', 'Settings'),
  PanelIconKey('power', 'Power'),
  PanelIconKey('brightness', 'Brightness'),
  PanelIconKey('contrast', 'Contrast'),
  PanelIconKey('color', 'Color'),
  PanelIconKey('text', 'Text'),
  PanelIconKey('language', 'Language'),
  PanelIconKey('audio', 'Audio'),
  PanelIconKey('mute', 'Mute'),
  PanelIconKey('video', 'Video'),
  PanelIconKey('movie', 'Movie'),
  PanelIconKey('slideshow', 'Slideshow'),
  PanelIconKey('aspect', 'Aspect ratio'),
  PanelIconKey('crop', 'Crop'),
  PanelIconKey('zoom', 'Zoom'),
  PanelIconKey('focus', 'Focus'),
  PanelIconKey('grid', 'Grid'),
  PanelIconKey('flip', 'Flip'),
  PanelIconKey('rotate', 'Rotate'),
  PanelIconKey('sync', 'Sync'),
  PanelIconKey('link', 'Link'),
  PanelIconKey('timer', 'Timer'),
  PanelIconKey('schedule', 'Schedule'),
  PanelIconKey('lock', 'Lock'),
  PanelIconKey('build', 'Tool'),
  PanelIconKey('bolt', 'Bolt'),
  PanelIconKey('eco', 'Eco'),
  PanelIconKey('view_3d', '3D'),
  PanelIconKey('pip', 'Picture in picture'),
  PanelIconKey('cable', 'Cable'),
  PanelIconKey('cast', 'Cast'),
  PanelIconKey('sensors', 'Sensor'),
  PanelIconKey('sun', 'Sun'),
  PanelIconKey('theater', 'Theater'),
  PanelIconKey('home', 'Home'),
];

/// Whether [key] is one of [kPanelIcons].
bool isKnownPanelIcon(String key) => kPanelIcons.any((i) => i.key == key);

/// The icon `New card` presets for a card that starts with a command of
/// [category].
String defaultIconFor(LibraryCategory category) => switch (category) {
  LibraryCategory.picture => 'image',
  LibraryCategory.displayAndOsd => 'desktop',
  LibraryCategory.shutter => 'visibility_off',
  LibraryCategory.inputAndSignal => 'input',
  LibraryCategory.lens => 'lens',
  LibraryCategory.lightOutputAndSync => 'light',
  LibraryCategory.installationAndSystem => 'settings',
  LibraryCategory.audio => 'audio',
  LibraryCategory.threeD => 'view_3d',
  LibraryCategory.pictureInPicture => 'pip',
  LibraryCategory.advanced => 'tune',
};
