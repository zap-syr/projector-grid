/// The NTCONTROL shutter commands, for what has to tell them apart.
library;

/// `SHUTTER(Toggle)`: a projector flips its own shutter, or turns it round
/// while it still moves. The reply is the echo `OSH`, not the new state as
/// Panasonic's command lists say (measured on a PT-RQ25KE).
const String kShutterToggleCommand = 'OSH';

/// Whether [cmd] is [kShutterToggleCommand]. Upper-cased first: a custom
/// command is stored as typed.
bool isShutterToggle(String cmd) => cmd.toUpperCase() == kShutterToggleCommand;

/// Whether [cmd] moves the shutter.
bool isShutterCommand(String cmd) =>
    isShutterToggle(cmd) || cmd.toUpperCase().startsWith('OSH:');

/// Whether the shutter is open once [cmd] got through, or null when [cmd]
/// does not say.
bool? shutterOpenAfter(String cmd) => switch (cmd) {
  'OSH:0' => true,
  'OSH:1' => false,
  _ => null,
};
