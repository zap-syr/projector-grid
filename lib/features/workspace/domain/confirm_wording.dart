import 'control_options.dart';
import 'confirmation_policy.dart';
import 'lens_commands.dart';
import 'test_patterns.dart';

/// What a confirmation is about, for its icon and colour.
enum ConfirmKind {
  powerOn,
  standby,
  shutterOpen,
  shutterClose,
  lensHome,
  calibration,
  lensStep,
  patternShow,
  patternOff,
  input,
  custom,
}

/// The words of one confirmation: a title for one projector and one for
/// several, and the label of the button that goes ahead.
class ConfirmWording {
  ConfirmWording({
    required this.kind,
    required this.single,
    required this.many,
    required this.button,
    this.warning,
  });

  final ConfirmKind kind;

  /// The question for one projector.
  final String single;

  /// The question for the given number of projectors, two or more.
  final String Function(int count) many;

  /// The primary button.
  final String button;

  /// A line under the target for a command that moves the lens.
  final String? warning;

  /// Only standby and closing the shutter are red: they take the picture
  /// away.
  bool get destructive =>
      kind == ConfirmKind.standby || kind == ConfirmKind.shutterClose;

  /// The Preferences choice that decides whether this asks.
  ConfirmGroup get group => switch (kind) {
    ConfirmKind.powerOn || ConfirmKind.standby => ConfirmGroup.power,
    ConfirmKind.shutterOpen || ConfirmKind.shutterClose => ConfirmGroup.shutter,
    ConfirmKind.lensHome || ConfirmKind.calibration => ConfirmGroup.lensHome,
    ConfirmKind.lensStep => ConfirmGroup.lensSteps,
    ConfirmKind.patternShow ||
    ConfirmKind.patternOff => ConfirmGroup.testPattern,
    ConfirmKind.input => ConfirmGroup.input,
    ConfirmKind.custom => ConfirmGroup.customCommands,
  };

  String title(int count) => count == 1 ? single : many(count);
}

/// The wording for sending [cmd] from the control bar or a shortcut, or null
/// when [cmd] is in no confirmation group. [customName] is the name of the
/// custom command being run (it is asked about by its own group, whatever its
/// text is).
ConfirmWording? confirmWordingFor(String cmd, {String? customName}) {
  if (customName != null) {
    return ConfirmWording(
      kind: ConfirmKind.custom,
      single: 'Run "$customName"?',
      many: (n) => 'Run "$customName" on $n projectors?',
      button: 'Run',
    );
  }
  final group = confirmGroupOf(cmd);
  if (group == null) return null;
  final c = cmd.toUpperCase();
  switch (group) {
    case ConfirmGroup.power:
      return c == 'PON'
          ? ConfirmWording(
              kind: ConfirmKind.powerOn,
              single: 'Power on the projector?',
              many: (n) => 'Power on $n projectors?',
              button: 'Power on',
            )
          : ConfirmWording(
              kind: ConfirmKind.standby,
              single: 'Put the projector in standby?',
              many: (n) => 'Put $n projectors in standby?',
              button: 'Standby',
            );
    case ConfirmGroup.shutter:
      return c == 'OSH:0'
          ? ConfirmWording(
              kind: ConfirmKind.shutterOpen,
              single: 'Open the shutter?',
              many: (n) => 'Open the shutter on $n projectors?',
              button: 'Open shutter',
            )
          : ConfirmWording(
              kind: ConfirmKind.shutterClose,
              single: 'Close the shutter?',
              many: (n) => 'Close the shutter on $n projectors?',
              button: 'Close shutter',
            );
    case ConfirmGroup.lensHome:
      if (c == kLensHomeCommand) {
        return ConfirmWording(
          kind: ConfirmKind.lensHome,
          single: 'Move the lens to home?',
          many: (n) => 'Move the lens to home on $n projectors?',
          button: 'Move to home',
          warning: 'The lens will move.',
        );
      }
      final name = kLensCalibrationOptions[cmd] ?? cmd;
      return ConfirmWording(
        kind: ConfirmKind.calibration,
        single: 'Run lens calibration ($name)?',
        many: (n) => 'Run lens calibration ($name) on $n projectors?',
        button: 'Calibrate',
        warning: 'The lens runs through its whole range.',
      );
    case ConfirmGroup.lensSteps:
      return ConfirmWording(
        kind: ConfirmKind.lensStep,
        single: 'Move the lens?',
        many: (n) => 'Move the lens on $n projectors?',
        button: 'Move lens',
      );
    case ConfirmGroup.testPattern:
      if (c == kTestPatternOff) {
        return ConfirmWording(
          kind: ConfirmKind.patternOff,
          single: 'Turn the test pattern off?',
          many: (n) => 'Turn the test pattern off on $n projectors?',
          button: 'Turn off',
        );
      }
      final name = testPatternLabel(cmd);
      return ConfirmWording(
        kind: ConfirmKind.patternShow,
        single: 'Show $name?',
        many: (n) => 'Show $name on $n projectors?',
        button: 'Show',
      );
    case ConfirmGroup.input:
      final name = kInputOptions[cmd] ?? cmd;
      return ConfirmWording(
        kind: ConfirmKind.input,
        single: 'Switch the input to $name?',
        many: (n) => 'Switch $n projectors to $name?',
        button: 'Switch',
      );
    case ConfirmGroup.customCommands:
      // Only reached through [customName]: the text of a command never says
      // it is a custom one.
      throw ArgumentError.value(cmd, 'cmd', 'a custom command needs a name');
  }
}

/// The lines under the target of a confirmation that moves the lens: the
/// warning of the command, then how many of [lockedCount] lenses are locked
/// and so skipped. Empty when neither applies.
List<String> confirmNotes(ConfirmWording wording, int lockedCount) => [
  ?wording.warning,
  if (lockedCount > 0)
    '$lockedCount lens locked ${lockedCount == 1 ? 'is' : 'are'} skipped.',
];
