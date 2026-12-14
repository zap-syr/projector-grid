import '../../../core/services/lenient_json.dart';
import 'lens_commands.dart';

/// A kind of command the operator can be asked about before it is sent.
enum ConfirmGroup {
  power('Power', 'On, standby'),
  shutter('Shutter', 'Open, close'),
  lensHome('Lens home and calibration', 'Home, calibration, memory'),
  lensSteps('Lens steps', 'Asks once per selection'),
  testPattern('Test pattern', 'Show a pattern'),
  input('Input', 'Switch input'),
  customCommands('Custom commands', 'Clicked in the app');

  const ConfirmGroup(this.label, this.hint);

  final String label;

  /// The short note under the label in Preferences.
  final String hint;

  /// The web page has no custom commands, so it has no choice for them.
  bool get onWeb => this != customCommands;

  /// The groups the web page has a choice for.
  static final List<ConfirmGroup> webGroups = [
    for (final g in values)
      if (g.onWeb) g,
  ];
}

/// When a group of commands asks before it sends.
enum ConfirmWhen {
  never('Never'),
  twoOrMore('2 or more'),
  always('Always');

  const ConfirmWhen(this.label);

  final String label;
}

/// The confirmation choices of the desktop app and of the web page, and the
/// switch that asks about projectors a search or filter hides. A machine
/// preference, so it lives in app settings.
class ConfirmationPolicy {
  /// The desktop never asks unless told to.
  static const Map<ConfirmGroup, ConfirmWhen> defaultDesktop = {
    ConfirmGroup.power: ConfirmWhen.never,
    ConfirmGroup.shutter: ConfirmWhen.never,
    ConfirmGroup.lensHome: ConfirmWhen.never,
    ConfirmGroup.lensSteps: ConfirmWhen.never,
    ConfirmGroup.testPattern: ConfirmWhen.never,
    ConfirmGroup.input: ConfirmWhen.never,
    ConfirmGroup.customCommands: ConfirmWhen.never,
  };

  /// What the web page asked before this was a setting.
  static const Map<ConfirmGroup, ConfirmWhen> defaultWeb = {
    ConfirmGroup.power: ConfirmWhen.always,
    ConfirmGroup.shutter: ConfirmWhen.twoOrMore,
    ConfirmGroup.lensHome: ConfirmWhen.always,
    ConfirmGroup.lensSteps: ConfirmWhen.never,
    ConfirmGroup.testPattern: ConfirmWhen.twoOrMore,
    ConfirmGroup.input: ConfirmWhen.twoOrMore,
  };

  /// The groups that differ from [defaultDesktop]; read through [desktopFor],
  /// which answers for every group.
  final Map<ConfirmGroup, ConfirmWhen> desktop;

  /// The groups that differ from [defaultWeb]; read through [webFor], which
  /// answers for every group the page has.
  final Map<ConfirmGroup, ConfirmWhen> web;

  /// Ask when part of the selection is hidden, whatever the group says.
  final bool askWhenHidden;

  const ConfirmationPolicy({
    this.desktop = defaultDesktop,
    this.web = defaultWeb,
    this.askWhenHidden = true,
  });

  /// A group the map leaves out reads as its default.
  ConfirmWhen desktopFor(ConfirmGroup group) =>
      desktop[group] ?? defaultDesktop[group]!;

  /// [group] must be on the web page ([ConfirmGroup.onWeb]). A group the map
  /// leaves out reads as its default.
  ConfirmWhen webFor(ConfirmGroup group) => web[group] ?? defaultWeb[group]!;

  ConfirmationPolicy withDesktop(ConfirmGroup group, ConfirmWhen when) =>
      copyWith(desktop: {...desktop, group: when});

  /// [group] must be on the web page ([ConfirmGroup.onWeb]).
  ConfirmationPolicy withWeb(ConfirmGroup group, ConfirmWhen when) {
    assert(group.onWeb, '${group.name} has no web choice');
    return copyWith(web: {...web, group: when});
  }

  ConfirmationPolicy copyWith({
    Map<ConfirmGroup, ConfirmWhen>? desktop,
    Map<ConfirmGroup, ConfirmWhen>? web,
    bool? askWhenHidden,
  }) => ConfirmationPolicy(
    desktop: desktop ?? this.desktop,
    web: web ?? this.web,
    askWhenHidden: askWhenHidden ?? this.askWhenHidden,
  );

  @override
  bool operator ==(Object other) =>
      other is ConfirmationPolicy &&
      other.askWhenHidden == askWhenHidden &&
      ConfirmGroup.values.every((g) => other.desktopFor(g) == desktopFor(g)) &&
      ConfirmGroup.webGroups.every((g) => other.webFor(g) == webFor(g));

  @override
  int get hashCode => Object.hash(
    askWhenHidden,
    Object.hashAll([for (final g in ConfirmGroup.values) desktopFor(g)]),
    Object.hashAll([for (final g in ConfirmGroup.webGroups) webFor(g)]),
  );

  Map<String, dynamic> toJson() => {
    'desktop': {
      for (final g in ConfirmGroup.values) g.name: desktopFor(g).name,
    },
    'web': {for (final g in ConfirmGroup.webGroups) g.name: webFor(g).name},
    'askWhenHidden': askWhenHidden,
  };

  factory ConfirmationPolicy.fromJson(Map<String, dynamic> json) =>
      ConfirmationPolicy.read(
        LenientJson(json, 'App settings', prefix: 'confirmations.'),
      );

  /// Reads each entry on its own: a missing or wrongly typed value is that
  /// entry's default and nothing else (see [LenientJson]).
  factory ConfirmationPolicy.read(LenientJson j) {
    final desktop = j.readObject('desktop');
    final web = j.readObject('web');
    return ConfirmationPolicy(
      desktop: {
        for (final g in ConfirmGroup.values)
          g: desktop == null
              ? defaultDesktop[g]!
              : desktop.readEnum(
                  ConfirmWhen.values,
                  g.name,
                  defaultDesktop[g]!,
                ),
      },
      web: {
        for (final g in ConfirmGroup.webGroups)
          g: web == null
              ? defaultWeb[g]!
              : web.readEnum(ConfirmWhen.values, g.name, defaultWeb[g]!),
      },
      askWhenHidden: j.readBool('askWhenHidden', true),
    );
  }
}

/// Whether a command that goes to [count] projectors, [hidden] of them out of
/// sight (a search or filter), asks first. Nothing to send never asks.
bool shouldConfirm(
  ConfirmWhen when, {
  required int count,
  required int hidden,
  required bool askWhenHidden,
}) {
  if (count == 0) return false;
  if (hidden > 0 && askWhenHidden) return true;
  return switch (when) {
    ConfirmWhen.never => false,
    ConfirmWhen.twoOrMore => count > 1,
    ConfirmWhen.always => true,
  };
}

/// Which group the control command [cmd] belongs to, or null when no group
/// covers it (lens type, OSD, absolute lens positions, queries). Upper-cased
/// first, like [isLensMotionCommand]: a command can be stored as typed.
///
/// A custom command is not told apart by its text: the screen that runs one
/// passes [ConfirmGroup.customCommands] itself.
ConfirmGroup? confirmGroupOf(String cmd) {
  final c = cmd.toUpperCase();
  if (c == 'PON' || c == 'POF') return ConfirmGroup.power;
  if (c.startsWith('OSH:')) return ConfirmGroup.shutter;
  if (c.startsWith('OTS:')) return ConfirmGroup.testPattern;
  if (c.startsWith('IIS:')) return ConfirmGroup.input;
  if (_lensHomePrefixes.any(c.startsWith)) return ConfirmGroup.lensHome;
  if (_lensStepPrefixes.any(c.startsWith)) return ConfirmGroup.lensSteps;
  return null;
}

/// The home command without its argument, calibration (`LNSI0`) and a lens
/// memory load.
final List<String> _lensHomePrefixes = [
  kLensHomeCommand.split('=').first,
  'VXX:LNSI0',
  'VXX:LNMI1',
];

/// One prefix per motor a step drives; `LNSI2` to `LNSI5`.
final List<String> _lensStepPrefixes = [
  for (final axis in LensAxis.values) 'VXX:LNSI${axis.code}',
];
