import 'command_library/library_confirm.dart';
import 'command_library/library_entry.dart';
import 'control_options.dart';
import 'confirmation_policy.dart';
import 'lens_commands.dart';
import 'shutter_commands.dart';
import 'test_patterns.dart';

/// What a confirmation is about, for its icon and colour.
enum ConfirmKind {
  powerOn,
  standby,
  shutterOpen,
  shutterClose,
  shutterToggle,
  lensHome,
  calibration,
  lensStep,
  patternShow,
  patternOff,
  input,
  custom,

  /// A Library item sent from the panel.
  panel,

  /// A panel item that moves the lens (a lens memory load).
  panelLens,

  /// A panel item that changes the installation: it always asks.
  panelDangerous,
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
    this.warningFor,
    this.panelGroup,
  });

  final ConfirmKind kind;

  /// The group a panel item asks by: the command's own where it has one,
  /// else the panel's. Null for every other wording, whose kind says it.
  final ConfirmGroup? panelGroup;

  /// The question for one projector.
  final String single;

  /// The question for the given number of projectors, two or more.
  final String Function(int count) many;

  /// The primary button.
  final String button;

  /// A line under the target for a command that moves the lens.
  final String? warning;

  /// A line that says "the projector" or "every projector below" by the
  /// number of targets, or is there for several only; wins over [warning].
  final String? Function(int count)? warningFor;

  /// The line under the title for [count] targets, or null.
  String? warningAt(int count) => warningFor?.call(count) ?? warning;

  /// Only standby and what closes the shutter, or may, are red: they take the
  /// picture away.
  bool get destructive =>
      kind == ConfirmKind.standby ||
      kind == ConfirmKind.shutterClose ||
      kind == ConfirmKind.shutterToggle ||
      alwaysAsks;

  /// A command that changes the installation asks whatever the Preferences
  /// say.
  bool get alwaysAsks => kind == ConfirmKind.panelDangerous;

  /// The Preferences choice that decides whether this asks.
  ConfirmGroup get group =>
      panelGroup ??
      switch (kind) {
        ConfirmKind.powerOn || ConfirmKind.standby => ConfirmGroup.power,
        ConfirmKind.shutterOpen ||
        ConfirmKind.shutterClose ||
        ConfirmKind.shutterToggle => ConfirmGroup.shutter,
        ConfirmKind.lensHome ||
        ConfirmKind.calibration => ConfirmGroup.lensHome,
        ConfirmKind.lensStep => ConfirmGroup.lensSteps,
        ConfirmKind.patternShow ||
        ConfirmKind.patternOff => ConfirmGroup.testPattern,
        ConfirmKind.input => ConfirmGroup.input,
        ConfirmKind.custom ||
        ConfirmKind.panel ||
        ConfirmKind.panelLens ||
        ConfirmKind.panelDangerous => ConfirmGroup.customCommands,
      };

  String title(int count) => count == 1 ? single : many(count);
}

/// The [LibraryEntry.risk] of a dangerous entry with its places filled in:
/// [targets] are the projectors it reaches (`the projector`), [option] the
/// label of the option that is sent. Null for an entry without one.
String? entryRiskText(
  LibraryEntry entry, {
  required String targets,
  String? option,
}) => entry.dangerous
    ? entry.risk
          ?.replaceAll('{targets}', targets)
          .replaceAll('{option}', option ?? 'the chosen option')
    : null;

/// The question for sending a Library item from the panel. [what] is what
/// the send does as the card reads it (`Projection method: Rear, ceiling`),
/// [button] the item's own send label (`Set`, `Save`). The item asks by the
/// group of its command where there is one (a lens memory load asks as the
/// lens home does), else as a panel command; a dangerous entry asks always,
/// with its [LibraryEntry.risk] as the line under the title ([option] is the
/// label of the option the send picks, for a risk that names it).
ConfirmWording panelEntryWording({
  required LibraryEntry entry,
  required String what,
  required String button,
  String? option,
}) {
  // Not for lens throw type: the lock holds it back, but it is not known to
  // move the lens.
  final command = entry.commands.first;
  final lensMotion = isLensMotionCommand(command) && !isLensThrowType(command);
  return ConfirmWording(
    kind: entry.dangerous
        ? ConfirmKind.panelDangerous
        : lensMotion
        ? ConfirmKind.panelLens
        : ConfirmKind.panel,
    single: '$what?',
    many: (n) => '$what on $n projectors?',
    button: button,
    warning: lensMotion && !entry.dangerous ? 'The lens will move.' : null,
    warningFor: entry.dangerous && entry.risk != null
        ? (n) => entryRiskText(
            entry,
            targets: n == 1 ? 'the projector' : 'every projector below',
            option: option,
          )!
        : null,
    panelGroup: entry.confirm,
  );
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
      if (isShutterToggle(c)) {
        return ConfirmWording(
          kind: ConfirmKind.shutterToggle,
          single: 'Toggle the shutter?',
          many: (n) => 'Toggle the shutter on $n projectors?',
          button: 'Toggle shutter',
          warningFor: (n) =>
              n == 1 ? null : 'Open shutters close, closed ones open.',
        );
      }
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
