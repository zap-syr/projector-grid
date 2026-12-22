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

/// The picker's grid, in reading order. No two keys draw the same glyph.
const List<PanelIconKey> kPanelIcons = [
  PanelIconKey('image', 'Image'),
  PanelIconKey('palette', 'Palette'),
  PanelIconKey('brightness', 'Brightness'),
  PanelIconKey('contrast', 'Contrast'),
  PanelIconKey('blur', 'Blur'),
  PanelIconKey('filter', 'Filter'),
  PanelIconKey('tune', 'Tune'),
  PanelIconKey('blend', 'Layers'),
  PanelIconKey('grid', 'Grid'),
  PanelIconKey('crop', 'Crop'),
  PanelIconKey('aspect', 'Aspect ratio'),
  PanelIconKey('focus', 'Center focus'),
  PanelIconKey('movie', 'Movie'),
  PanelIconKey('theater', 'Theater'),
  PanelIconKey('comedy', 'Theater masks'),
  PanelIconKey('festival', 'Festival'),
  PanelIconKey('stadium', 'Stadium'),
  PanelIconKey('slideshow', 'Slideshow'),
  PanelIconKey('video', 'Video camera'),
  PanelIconKey('star', 'Star'),
  PanelIconKey('flag', 'Flag'),
  PanelIconKey('bookmark', 'Bookmark'),
  PanelIconKey('label', 'Label'),
  PanelIconKey('music', 'Music'),
  PanelIconKey('light', 'Light bulb'),
  PanelIconKey('bolt', 'Bolt'),
  PanelIconKey('lens', 'Lens'),
  PanelIconKey('visible', 'Visible'),
  PanelIconKey('visibility_off', 'Hidden'),
  PanelIconKey('flip', 'Flip'),
  PanelIconKey('timer', 'Timer'),
  PanelIconKey('schedule', 'Schedule'),
  PanelIconKey('power', 'Power'),
  PanelIconKey('settings', 'Settings'),
  PanelIconKey('build', 'Build'),
  PanelIconKey('rotate', 'Rotate'),
  PanelIconKey('input', 'Input'),
  PanelIconKey('cable', 'Cable'),
  PanelIconKey('cast', 'Cast'),
  PanelIconKey('desktop', 'Display'),
  PanelIconKey('lan', 'Network'),
  PanelIconKey('wifi', 'Wi-Fi'),
  PanelIconKey('sync', 'Sync'),
  PanelIconKey('link', 'Link'),
  PanelIconKey('audio', 'Speaker'),
  PanelIconKey('mic', 'Microphone'),
  PanelIconKey('home', 'Home'),
  PanelIconKey('code', 'Code'),
];

/// Keys an older version offered that the picker no longer shows. A panel that
/// stores one still draws it: the keys here take the glyph of the key they
/// point to (the picker had two of the same drawing).
const Map<String, String> kLegacyPanelIconAliases = {
  'geometry': 'grid',
  'color': 'palette',
  'sun': 'brightness',
};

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
  LibraryCategory.threeD => 'blend',
  LibraryCategory.pictureInPicture => 'slideshow',
  LibraryCategory.advanced => 'tune',
};
