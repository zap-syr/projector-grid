/// The commands the app's own screens already send (the General tab, the
/// Brightness Control, Color Correction, Edge Blending and Geometry
/// Correction dialogs, Remote Preview). The Command Library never offers one
/// of them, so a function has one place in the UI.
///
/// Prefixes end where the next character stops being part of the key
/// (`VGU:` is Edge Blending's upper switch, `VGA:` is the gamma), and the
/// exact commands in [kAppOwnedExactCommands] have no argument.
library;

import '../shutter_commands.dart';

const List<String> kAppOwnedCommandPrefixes = [
  // General tab
  'OSH:',
  'OOS:',
  'IIS:',
  'OTS:',
  // Every `LNSI` but the sixth, lens throw type, which no screen sends.
  'VXX:LNSI0',
  'VXX:LNSI1',
  'VXX:LNSI2',
  'VXX:LNSI3',
  'VXX:LNSI4',
  'VXX:LNSI5',
  'VXX:LNSI7',
  'VXX:LNSI8',
  'VXX:LNSI9',
  'VXX:LNSIA',
  'VXX:LNSS',
  // Brightness Control
  'VXX:OPEI1',
  'VXX:LOPI2',
  'VXX:LOPI3',
  'VXX:BCMI0',
  'VXX:BCLI0',
  // Color Correction
  'OTE:',
  'VOR:',
  'VOG:',
  'VOB:',
  'VHR:',
  'VHG:',
  'VHB:',
  'VXX:CMAI0',
  'VMR:',
  'VMG:',
  'VMB:',
  'VXX:C7CS',
  'VXX:CMMS',
  'VXX:CMTS',
  'VXX:CATI',
  // Edge Blending
  'VXX:EDBI0',
  'VXX:EBMI1',
  'VXX:EATI1',
  'VGU:',
  'VGB:',
  'VGL:',
  'VGR:',
  'VEU:',
  'VEB:',
  'VEL:',
  'VER:',
  'VXX:EUWI0',
  'VXX:EBWI0',
  'VXX:ELWI0',
  'VXX:ERWI0',
  'VJU:',
  'VJB:',
  'VJL:',
  'VJR:',
  'VJI:',
  'VJO:',
  'VXX:EBBS',
  'VXX:EBII',
  'VGM:',
  'VXX:EBFI',
  'VXX:EFPI',
  'VXX:EFII',
  // Geometry Correction
  'VXX:GM',
  'VXX:GDTS1',
  'VXX:GGNS1',
  // Remote Preview
  'VXX:PSMI1',
];

/// Commands without an argument that the General tab or a shortcut sends.
const List<String> kAppOwnedExactCommands = [
  'PON',
  'POF',
  kShutterToggleCommand,
];

/// Commands the panel replaces or that no screen sends, so the Library may
/// offer them although the app's code knows the key: the System tab's items
/// (the panel takes its place), Quad Pixel Drive (the Geometry dialog only
/// turns it on as a prerequisite), and the lens memory and the focus end
/// drive (the lens lock refuses them, but no screen sends them).
const List<String> kPanelReplacedCommandPrefixes = [
  'VPM:',
  'OBC:',
  'MLO:',
  'OIL:',
  'VXX:SEFS1',
  'VXX:SEFS2',
  'VXX:QPDI1',
  'VXX:LNMI1',
  'VXX:LNMI2',
  'VXX:LFEI1',
];

/// Whether an app screen sends [command] (any argument), so the Library must
/// not offer it. Upper-cased first: a command can be stored as typed.
bool isAppOwnedCommand(String command) {
  final c = command.toUpperCase();
  if (kAppOwnedExactCommands.contains(c)) return true;
  return kAppOwnedCommandPrefixes.any(c.startsWith);
}

/// Whether [command] is one the panel replaced or that no screen sends.
bool isPanelReplacedCommand(String command) {
  final c = command.toUpperCase();
  return kPanelReplacedCommandPrefixes.any(c.startsWith);
}
