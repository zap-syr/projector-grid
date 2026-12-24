/// The NTCONTROL shutter commands, for what has to tell them apart.
library;

/// Whether [cmd] moves the shutter. Upper-cased first: a custom command is
/// stored as typed.
bool isShutterCommand(String cmd) => cmd.toUpperCase().startsWith('OSH:');

/// Whether the shutter is open once [cmd] got through, or null when [cmd]
/// does not say.
bool? shutterOpenAfter(String cmd) => switch (cmd) {
  'OSH:0' => true,
  'OSH:1' => false,
  _ => null,
};
