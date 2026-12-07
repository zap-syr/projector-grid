/// The model behind Brightness Control for several projectors: who it opens
/// for, what each projector holds, what a change does to each one (one value
/// on all, or every unit shifted from its own value), and the words the
/// dialog says about it. Pure: the dialog only sends what [UnitRequest]s say.
library;

import '../../../core/services/panasonic_protocol_service.dart';
import 'geometry_values.dart';
import 'ip_sort.dart';
import 'log_event.dart';
import 'operating_mode.dart';
import 'projector_node.dart';

/// At most this many projectors are talked to at once.
const int multiBrightnessConcurrency = 8;

/// Two levels closer than this are the same value: the grid is 0.1.
const double _tolerance = 0.05;

bool _same(double a, double b) => (a - b).abs() < _tolerance;

/// Who the dialog opens for: the selection when the clicked card is in a
/// selection of two or more, else the clicked card alone.
List<ProjectorNode> brightnessTargets(
  ProjectorNode clicked,
  Set<String> selectedIds,
  List<ProjectorNode> all,
) {
  if (!selectedIds.contains(clicked.id) || selectedIds.length < 2) {
    return [clicked];
  }
  final targets = all.where((n) => selectedIds.contains(n.id)).toList();
  return targets.length < 2 ? [clicked] : targets;
}

/// Why a projector is left out: it does not answer, or it is in standby
/// (which refuses these settings). Counted when the dialog opens.
enum SkipReason { offline, standby }

SkipReason? skipReasonOf(ProjectorNode node) {
  if (node.connectionStatus == ConnectionStatus.offline) {
    return SkipReason.offline;
  }
  // A wrong login answers but cannot be read: its read fails and says so.
  if (node.connectionStatus == ConnectionStatus.unauthorized) return null;
  return node.powerStatus == PowerStatus.standby ? SkipReason.standby : null;
}

enum UnitReadState { pending, ok, failed }

/// How the newest request to one projector ended.
enum UnitResult {
  none,
  sent,
  noReply,
  refused,
  wrongLogin;

  bool get failed => this == noReply || this == refused || this == wrongLogin;

  /// Sending again can help: not so for a login that is wrong, which stays
  /// wrong until the projector is edited.
  bool get retryable => failed && this != wrongLogin;

  /// For the Result column and the event log.
  String get reason => switch (this) {
    noReply => 'no reply',
    refused => 'refused',
    wrongLogin => 'wrong login',
    _ => '',
  };
}

/// What a projector's reply to a write says. `null` is a transport failure;
/// `ERRA` is the projector turning the login down.
UnitResult classifyWriteReply(String? reply) {
  if (reply == null) return UnitResult.noReply;
  if (reply == 'ERRA') return UnitResult.wrongLogin;
  if (PanasonicProtocolService.isErrorCode(reply)) return UnitResult.refused;
  return UnitResult.sent;
}

/// The reply code of a refused request (`ER402`), null for anything else.
String? failureCodeOf(String? reply) =>
    reply != null &&
        reply != 'ERRA' &&
        PanasonicProtocolService.isErrorCode(reply)
    ? reply
    : null;

/// What an `ERxxx` reply says, in words (`NTCONTROL` error table).
String codeWords(String code) => switch (code) {
  'ERR1' => 'command not supported',
  'ERR2' => 'out of range',
  'ERR3' => 'busy',
  'ERR4' => 'not available now',
  'ERR5' => 'bad command',
  'ER401' => 'not possible in this state',
  // An extended write (`VXX:`) the projector turns down as out of range for
  // its mode or limit: nothing changed (a Light output above the ceiling).
  'ER402' => 'value out of range',
  _ => 'refused',
};

/// Why a request failed, for the event log: the words and the code, or what
/// threw (`busy (ERR3)`, `wrong login`, `no reply (StateError)`).
String failureWords(UnitResult failure, {String? code, String? error}) =>
    switch (failure) {
      UnitResult.refused when code != null => '${codeWords(code)} ($code)',
      UnitResult.noReply when error != null => 'no reply ($error)',
      _ => failure.reason,
    };

/// The footer line of the dialog for one projector after a send failed:
/// `Not sent: no reply`, `Not sent: value out of range (ER402)`. The words are
/// the ones the log and the several-projector dialog use.
String notSentText(UnitResult failure, {String? code}) =>
    'Not sent: ${failureWords(failure, code: code)}';

/// A Result cell's tooltip for a failure, in words and no codes.
String failureTooltip(UnitResult failure, {String? code}) => switch (failure) {
  UnitResult.wrongLogin =>
    'The login of this projector is wrong: edit the projector to set it',
  UnitResult.refused =>
    code == 'ER402'
        ? "The value is out of range for the projector's current mode or limit"
        : code == null || codeWords(code) == 'refused'
        ? 'The projector refused the value'
        : 'The projector refused the value: ${codeWords(code)}',
  _ => 'The projector did not answer',
};

/// Presses made while a unit's levels are being read after a mode pick: they
/// are applied to the levels read, not to the old mode's.
class DeferredPress {
  double? lightSet;
  int lightSteps = 0;
  double? maxSet;
  int maxSteps = 0;

  bool get isEmpty =>
      lightSet == null && lightSteps == 0 && maxSet == null && maxSteps == 0;

  bool get touchesLight => lightSet != null || lightSteps != 0;
  bool get touchesMax => maxSet != null || maxSteps != 0;

  /// The slider: one value; steps before it no longer count.
  void setLightTo(double v) {
    lightSet = v;
    lightSteps = 0;
  }

  void stepLight(int steps) => lightSteps += steps;

  void setMaxTo(double v) {
    maxSet = v;
    maxSteps = 0;
  }

  void stepMax(int steps) => maxSteps += steps;
}

/// The levels of one projector in its mode: Light output and Max light output.
typedef BrightnessLevels = ({double light, double max});

/// [levels] of [mode] (just read) after [d]: Max first, then Light output,
/// which a lowered Max has already brought down. Shared by the dialog for one
/// projector and the one for several.
BrightnessLevels applyDeferredLevels(
  BrightnessLevels levels,
  DeferredPress d, {
  required OperatingMode mode,
}) {
  var light = levels.light;
  var max = levels.max;
  void setMax(double v) {
    // Only a User mode has a Max of its own.
    if (!mode.isUserMode) return;
    max = snapPercent(v).clamp(lightMinPercent, lightMaxPercent).toDouble();
    // Light output can't be above its ceiling: brought down with it.
    if (light > max) light = max;
  }

  double clampLight(double v) =>
      snapPercent(v)
          .clamp(lightMinPercent, mode.fixedMaxLightOutput ?? max)
          .toDouble();

  if (d.maxSet != null) setMax(d.maxSet!);
  if (d.maxSteps != 0) setMax(max + d.maxSteps * lightStepPercent);
  if (d.lightSet != null) light = clampLight(d.lightSet!);
  if (d.lightSteps != 0) {
    light = clampLight(light + d.lightSteps * lightStepPercent);
  }
  return (light: light, max: max);
}

/// [u] (with the levels of its new mode just read) after [d].
BrightnessUnit applyDeferred(BrightnessUnit u, DeferredPress d) {
  final mode = u.mode;
  if (mode == null) return u;
  final after = applyDeferredLevels(
    (light: u.light, max: u.max),
    d,
    mode: mode,
  );
  return u.copyWith(light: after.light, max: after.max);
}

/// One projector as the dialog holds it. [mode], [light] and [max] are what
/// the controls show (a press is shown at once); the confirmed ones are what
/// the projector is known to hold, so a write that fails can put the value
/// back.
class BrightnessUnit {
  const BrightnessUnit({
    required this.id,
    required this.ip,
    required this.model,
    this.skip,
    this.read = UnitReadState.pending,
    this.mode,
    this.light = lightMaxPercent,
    this.max = lightMaxPercent,
    this.confirmedMode,
    this.confirmedLight = lightMaxPercent,
    this.confirmedMax = lightMaxPercent,
    this.result = UnitResult.none,
    this.failureCode,
    this.awaiting = false,
  });

  factory BrightnessUnit.of(ProjectorNode node) => BrightnessUnit(
    id: node.id,
    ip: node.ipAddress,
    model: node.name,
    skip: skipReasonOf(node),
  );

  final String id;
  final String ip;
  final String model;
  final SkipReason? skip;
  final UnitReadState read;
  final OperatingMode? mode;
  final double light;
  final double max;
  final OperatingMode? confirmedMode;
  final double confirmedLight;
  final double confirmedMax;
  final UnitResult result;

  /// The reply code of the refusal in [result] (`ERR3`), for words in the
  /// tooltip and the log; never shown as it is.
  final String? failureCode;

  /// A mode was just picked and the levels of the new mode are not read yet:
  /// the levels shown are the old mode's, so no press is applied to them.
  final bool awaiting;

  /// Read, not skipped: the controls act on it.
  bool get active => skip == null && read == UnitReadState.ok && mode != null;

  /// Active and with its levels known: a press can be applied to it now.
  bool get ready => active && !awaiting;

  /// A read or a write to it failed.
  bool get failed => result.failed;

  /// The most Light output can be here, null when nothing below 100%
  /// limits it (the mode fixes Max at 80% in Eco and Quiet, a User mode has
  /// its own).
  double? get cap {
    final m = mode;
    if (m == null) return null;
    final ceiling = m.fixedMaxLightOutput ?? max;
    return ceiling < lightMaxPercent ? ceiling : null;
  }

  double get upper => cap ?? lightMaxPercent;

  bool get atCeiling => cap != null && light >= cap! - _tolerance;

  /// A User mode unit whose Max was lowered under its confirmed Light output:
  /// the projector brings the Light output down with it.
  bool get pulledDown =>
      mode?.isUserMode == true &&
      light >= max - _tolerance &&
      confirmedLight > max + _tolerance;

  double clampLight(double v) =>
      snapPercent(v).clamp(lightMinPercent, upper).toDouble();

  BrightnessUnit copyWith({
    UnitReadState? read,
    OperatingMode? mode,
    double? light,
    double? max,
    OperatingMode? confirmedMode,
    double? confirmedLight,
    double? confirmedMax,
    UnitResult? result,
    Object? failureCode = _keep,
    bool? awaiting,
  }) => BrightnessUnit(
    id: id,
    ip: ip,
    model: model,
    skip: skip,
    read: read ?? this.read,
    mode: mode ?? this.mode,
    light: light ?? this.light,
    max: max ?? this.max,
    confirmedMode: confirmedMode ?? this.confirmedMode,
    confirmedLight: confirmedLight ?? this.confirmedLight,
    confirmedMax: confirmedMax ?? this.confirmedMax,
    result: result ?? this.result,
    failureCode: identical(failureCode, _keep)
        ? this.failureCode
        : failureCode as String?,
    awaiting: awaiting ?? this.awaiting,
  );

  /// Values just read from the projector.
  BrightnessUnit withRead({
    required OperatingMode mode,
    required double light,
    required double max,
  }) => BrightnessUnit(
    id: id,
    ip: ip,
    model: model,
    skip: skip,
    read: UnitReadState.ok,
    mode: mode,
    light: light,
    max: max,
    confirmedMode: mode,
    confirmedLight: light,
    confirmedMax: max,
    result: UnitResult.none,
  );

  /// The levels of the mode it is in, read after a mode pick: both what is
  /// shown and what the projector holds.
  BrightnessUnit withLevels({required double light, required double max}) =>
      copyWith(
        light: light,
        max: max,
        confirmedLight: light,
        confirmedMax: max,
        awaiting: false,
      );

  /// A read that failed ([why] says how): it is listed as failed and left out
  /// of what the controls act on, until a read of it succeeds. What it held
  /// before is not trusted any more.
  BrightnessUnit withReadFailed({
    UnitResult why = UnitResult.noReply,
    String? code,
  }) => copyWith(
    read: UnitReadState.failed,
    result: why,
    failureCode: code,
    awaiting: false,
  );
}

const Object _keep = Object();

List<BrightnessUnit> activeUnits(Iterable<BrightnessUnit> units) => [
  for (final u in units)
    if (u.active) u,
];

/// The lowest and highest of some levels, and every distinct one (a tick
/// each on the track).
class LevelSpread {
  const LevelSpread(this.min, this.max, this.values);

  final double min;
  final double max;

  /// Distinct, ascending.
  final List<double> values;

  bool get mixed => max - min >= _tolerance;

  /// `62.0 to 78.5%`.
  String get rangeText =>
      '${min.toStringAsFixed(1)} to ${max.toStringAsFixed(1)}%';
}

LevelSpread? spreadOf(Iterable<double> levels) {
  final distinct = <double>[];
  for (final v in levels.toList()..sort()) {
    if (distinct.isEmpty || !_same(distinct.last, v)) distinct.add(v);
  }
  if (distinct.isEmpty) return null;
  return LevelSpread(distinct.first, distinct.last, distinct);
}

LevelSpread? lightSpread(Iterable<BrightnessUnit> units) =>
    spreadOf(activeUnits(units).map((u) => u.light));

LevelSpread? maxSpread(Iterable<BrightnessUnit> units) =>
    spreadOf(activeUnits(units).map((u) => u.max));

/// How many units are in each mode, in mode order; only modes in use.
Map<OperatingMode, int> modeCounts(Iterable<BrightnessUnit> units) {
  final counts = <OperatingMode, int>{};
  for (final m in OperatingMode.values) {
    final n = activeUnits(units).where((u) => u.mode == m).length;
    if (n > 0) counts[m] = n;
  }
  return counts;
}

/// The mode every unit is in, null when they differ (or none is read).
OperatingMode? commonMode(Iterable<BrightnessUnit> units) {
  final counts = modeCounts(units);
  return counts.length == 1 ? counts.keys.first : null;
}

/// Max light output can be set only when every unit is in a User mode
/// (User 1 and User 2 together count).
bool maxUnlocked(Iterable<BrightnessUnit> units) {
  final active = activeUnits(units);
  return active.isNotEmpty && active.every((u) => u.mode!.isUserMode);
}

/// Units that sit at their ceiling.
int limitedCount(Iterable<BrightnessUnit> units) =>
    activeUnits(units).where((u) => u.atCeiling).length;

/// The one ceiling every unit shares (all in Eco, or one Max on all), where
/// the track is hatched and `Max 80%` shown as in the single dialog; null
/// while ceilings differ or some unit has none.
double? sharedCap(Iterable<BrightnessUnit> units) {
  final active = activeUnits(units);
  if (active.isEmpty) return null;
  final first = active.first.cap;
  if (first == null) return null;
  return active.every((u) => u.cap != null && _same(u.cap!, first))
      ? first
      : null;
}

bool canStepLightUp(Iterable<BrightnessUnit> units) =>
    activeUnits(units).any((u) => u.light < u.upper - _tolerance);

bool canStepLightDown(Iterable<BrightnessUnit> units) =>
    activeUnits(units).any((u) => u.light > lightMinPercent + _tolerance);

bool canStepMaxUp(Iterable<BrightnessUnit> units) =>
    maxUnlocked(units) &&
    activeUnits(units).any((u) => u.max < lightMaxPercent - _tolerance);

bool canStepMaxDown(Iterable<BrightnessUnit> units) =>
    maxUnlocked(units) &&
    activeUnits(units).any((u) => u.max > lightMinPercent + _tolerance);

// Changes. Each returns the units as they are after it; units that are not
// active are never touched, nor are units still waiting for the levels of a
// new mode (their presses are kept as a [DeferredPress]).

List<BrightnessUnit> _mapReady(
  List<BrightnessUnit> units,
  BrightnessUnit Function(BrightnessUnit u) change,
) => [for (final u in units) u.ready ? change(u) : u];

/// The slider: one value on every unit, each held at its own ceiling.
List<BrightnessUnit> setLight(List<BrightnessUnit> units, double v) =>
    _mapReady(units, (u) => u.copyWith(light: u.clampLight(v)));

/// - / +: every unit moves [steps] tenths from its own value.
List<BrightnessUnit> shiftLight(List<BrightnessUnit> units, int steps) =>
    _mapReady(
      units,
      (u) =>
          u.copyWith(light: u.clampLight(u.light + steps * lightStepPercent)),
    );

BrightnessUnit _withMax(BrightnessUnit u, double v) {
  if (u.mode?.isUserMode != true) return u;
  final max = snapPercent(v).clamp(lightMinPercent, lightMaxPercent).toDouble();
  // Light output can't be above its ceiling: brought down with it.
  return u.copyWith(max: max, light: u.light > max ? max : u.light);
}

List<BrightnessUnit> setMax(List<BrightnessUnit> units, double v) =>
    _mapReady(units, (u) => _withMax(u, v));

List<BrightnessUnit> shiftMax(List<BrightnessUnit> units, int steps) =>
    _mapReady(units, (u) => _withMax(u, u.max + steps * lightStepPercent));

/// A mode pick: every unit goes to [mode]; a mode with a fixed Max shows it
/// at once. The levels shown stay the old mode's until they are read, and a
/// unit waits for them ([BrightnessUnit.awaiting]).
List<BrightnessUnit> setMode(List<BrightnessUnit> units, OperatingMode mode) =>
    [
      for (final u in units)
        u.active
            ? u.copyWith(
                mode: mode,
                max: mode.fixedMaxLightOutput ?? u.max,
                awaiting: true,
              )
            : u,
    ];

/// The ids of units whose value in [after] differs from [before], by [pick].
Set<String> changedIds(
  List<BrightnessUnit> before,
  List<BrightnessUnit> after,
  double Function(BrightnessUnit u) pick,
) {
  final was = {for (final u in before) u.id: pick(u)};
  return {
    for (final u in after)
      if (u.active && !_same(was[u.id] ?? pick(u), pick(u))) u.id,
  };
}

/// What to send to one projector: the commands in wire order and the values
/// they set, kept so a failed one can be sent again exactly as it was asked
/// (a shift is not applied twice).
class UnitRequest {
  const UnitRequest({
    required this.id,
    required this.commands,
    this.mode,
    this.light,
    this.max,
    this.rereadLevels = false,
  });

  final String id;
  final List<String> commands;
  final OperatingMode? mode;
  final double? light;
  final double? max;

  /// After a mode switch the levels of the new mode are read.
  final bool rereadLevels;

  /// What the request sets, for the event log: `Light output 70.0%`.
  String get description {
    if (mode != null) return 'Operating mode ${mode!.label}';
    return [
      if (max != null) 'Max light output ${max!.toStringAsFixed(1)}%',
      if (light != null) 'Light output ${light!.toStringAsFixed(1)}%',
    ].join(', ');
  }
}

/// Light output and / or Max light output of [u] as they are shown. With both
/// the Max goes first: the projector refuses a Light output above its Max,
/// and a lowered Max brings the Light output down itself, so Max first is
/// safe both ways. A Max that pulled the Light output down needs no LOPI2.
UnitRequest levelsRequest(
  BrightnessUnit u, {
  required bool light,
  required bool max,
}) => UnitRequest(
  id: u.id,
  commands: [
    if (max) 'VXX:LOPI3=${formatNtInt(protocolOfPercent(u.max))}',
    if (light && !(max && u.pulledDown))
      'VXX:LOPI2=${formatNtInt(protocolOfPercent(u.light))}',
  ],
  max: max ? u.max : null,
  light: light || (max && u.pulledDown) ? u.light : null,
);

UnitRequest lightRequest(BrightnessUnit u) =>
    levelsRequest(u, light: true, max: false);

UnitRequest maxRequest(BrightnessUnit u) =>
    levelsRequest(u, light: false, max: true);

UnitRequest modeRequest(BrightnessUnit u) => UnitRequest(
  id: u.id,
  commands: ['VXX:OPEI1=${u.mode!.protocolValue}'],
  mode: u.mode,
  max: u.mode!.fixedMaxLightOutput,
  rereadLevels: true,
);

/// The requests for [ids], in the order of [units]. A unit waiting for the
/// levels of a new mode gets none, unless [awaiting] (the mode request
/// itself).
List<UnitRequest> requestsFor(
  List<BrightnessUnit> units,
  Set<String> ids,
  UnitRequest Function(BrightnessUnit u) build, {
  bool awaiting = false,
}) => [
  for (final u in units)
    if ((awaiting ? u.active : u.ready) && ids.contains(u.id)) build(u),
];

/// The request went through: its values are what the projector holds now.
BrightnessUnit requestSucceeded(BrightnessUnit u, UnitRequest r) => u.copyWith(
  confirmedMode: r.mode,
  confirmedLight: r.light,
  confirmedMax: r.max,
  result: UnitResult.sent,
  failureCode: null,
);

/// The request failed: a value still the one asked for goes back to what the
/// projector holds (a newer press stays). A failed mode switch no longer
/// waits for levels: the unit is in the mode it was.
BrightnessUnit requestFailed(
  BrightnessUnit u,
  UnitRequest r,
  UnitResult failure, {
  String? code,
}) => u.copyWith(
  mode: r.mode != null && u.mode == r.mode ? u.confirmedMode : null,
  light: r.light != null && _same(u.light, r.light!) ? u.confirmedLight : null,
  max: r.max != null && _same(u.max, r.max!) ? u.confirmedMax : null,
  result: failure,
  failureCode: code,
  awaiting: r.rereadLevels ? false : null,
);

/// Sending [r] again: the unit shows what is asked once more.
BrightnessUnit requestRepeated(BrightnessUnit u, UnitRequest r) => u.copyWith(
  mode: r.mode,
  light: r.light,
  max: r.max,
  result: UnitResult.none,
  failureCode: null,
  awaiting: r.rereadLevels ? true : null,
);

/// Projectors the footer's Retry failed writes to again: a write failed on
/// them. Read failures are [retryReadIds]. A wrong login is neither: sending
/// again with the same login cannot help.
List<String> retryWriteIds(List<BrightnessUnit> units) => [
  for (final u in units)
    if (u.skip == null && u.read == UnitReadState.ok && u.result.retryable)
      u.id,
];

List<String> retryReadIds(List<BrightnessUnit> units) => [
  for (final u in units)
    if (u.skip == null && u.read == UnitReadState.failed && u.result.retryable)
      u.id,
];

/// How many units Retry failed would go to.
int retryCount(List<BrightnessUnit> units) =>
    retryWriteIds(units).length + retryReadIds(units).length;

// Words.

String projectorsText(int n) => '$n projector${n == 1 ? '' : 's'}';

/// The title bar's second line: `12 projectors, 2 skipped (offline)`.
String multiTitleSubtitle(List<BrightnessUnit> units) {
  final offline = units.where((u) => u.skip == SkipReason.offline).length;
  final standby = units.where((u) => u.skip == SkipReason.standby).length;
  final base = projectorsText(units.length);
  if (offline + standby == 0) return base;
  final why = offline > 0 && standby > 0
      ? '$offline offline, $standby in standby'
      : offline > 0
      ? 'offline'
      : 'in standby';
  return '$base, ${offline + standby} skipped ($why)';
}

/// `Set User 1 on 12`: what a mode tile does to the projectors that are not
/// all in it yet.
String setModeTooltip(OperatingMode mode, int projectors) =>
    'Set ${mode.label} on $projectors';

/// The Operating mode card's line.
String modeHeading(List<BrightnessUnit> units) => activeUnits(units).isEmpty
    ? 'No projector can be set'
    : modeCounts(units).length > 1
    ? 'Mixed modes, a pick sets it on all'
    : 'User modes unlock Max light output';

/// The Light output card's line: what the slider does, or what limits it.
String lightSubtitle(List<BrightnessUnit> units) {
  if (activeUnits(units).isEmpty) return 'No projector can be set';
  final modesMixed = modeCounts(units).length > 1;
  final limited = limitedCount(units);
  if (modesMixed && limited > 0) {
    return 'Saved per mode, limited on ${projectorsText(limited)}';
  }
  if (modesMixed) return "Saved in each projector's current mode";
  if (limited > 0) {
    final mode = commonMode(units);
    if (mode != null && !mode.isUserMode) {
      final ceiling = formatPercent(mode.fixedMaxLightOutput!);
      return 'Limited on ${projectorsText(limited)} '
          '($ceiling% in ${mode.label} mode)';
    }
    return 'Limited on ${projectorsText(limited)} by Max light output';
  }
  final spread = lightSpread(units);
  if (spread != null && spread.mixed) {
    return 'Slider sets one value, - / + shift each';
  }
  return 'Sent when you release the slider';
}

/// The Max light output card's line, locked or not.
String maxSubtitle(List<BrightnessUnit> units) {
  final active = activeUnits(units);
  if (active.isEmpty) return 'No projector can be set';
  if (maxUnlocked(units)) {
    return modeCounts(units).length > 1
        ? "Saved in each projector's current mode"
        : 'Ceiling for Light output in this User mode';
  }
  final mode = commonMode(units);
  if (mode != null) {
    final fixed = mode.fixedMaxLightOutput!;
    return fixed < lightMaxPercent
        ? 'Fixed at ${formatPercent(fixed)}% in ${mode.label} mode'
        : 'Only in User 1, 2 or 3 mode';
  }
  final user = active.where((u) => u.mode!.isUserMode).length;
  // None in a User mode: a count of 0 says nothing, the rule does.
  if (user == 0) return 'Only in User 1, 2 or 3 mode';
  return 'Only when all are in a User mode ($user of ${active.length} are)';
}

/// The Projectors card's line.
String projectorsSubtitle(List<BrightnessUnit> units) {
  final skipped = units.where((u) => u.skip != null).length;
  final failed = units.where((u) => u.skip == null && u.failed).length;
  final tail = skipped > 0 ? ', $skipped skipped' : '';
  if (failed > 0) return '$failed failed, listed first';
  final active = activeUnits(units);
  if (active.isEmpty) return skipped > 0 ? '$skipped skipped' : 'None read';
  final counts = modeCounts(units);
  final spread = lightSpread(units)!;
  final values = spread.values.length;
  final limited = limitedCount(units);
  if (counts.length == 1) {
    final mode = counts.keys.first;
    if (values == 1) {
      return 'All ${active.length} in ${mode.label} at '
          '${spread.min.toStringAsFixed(1)}%$tail';
    }
    if (limited > 0) {
      return 'All in ${mode.label}, $limited at their ceiling$tail';
    }
    return '$values different values$tail';
  }
  return values == 1
      ? '${counts.length} modes, all at ${spread.min.toStringAsFixed(1)}%$tail'
      : '${counts.length} modes, $values different values$tail';
}

/// A row's Result cell.
enum RowTone { none, sent, limited, failed, skipped }

({RowTone tone, String text}) rowResult(BrightnessUnit u) {
  if (u.skip != null) {
    return (
      tone: RowTone.skipped,
      text: u.skip == SkipReason.offline
          ? 'Skipped (offline)'
          : 'Skipped (in standby)',
    );
  }
  if (u.failed) {
    return (
      tone: RowTone.failed,
      text: u.result == UnitResult.wrongLogin
          ? 'Wrong login'
          : 'Failed, ${u.result.reason}',
    );
  }
  if (u.atCeiling) {
    return (
      tone: RowTone.limited,
      text: 'Limited to ${formatPercent(u.cap!)}%',
    );
  }
  if (u.result == UnitResult.sent) return (tone: RowTone.sent, text: 'Sent');
  return (tone: RowTone.none, text: '');
}

/// The list's order: failed first, then limited, then the rest, skipped
/// last; by address inside each.
List<BrightnessUnit> listOrder(List<BrightnessUnit> units) {
  int rank(BrightnessUnit u) {
    if (u.skip != null) return 3;
    if (u.failed) return 0;
    return u.active && u.atCeiling ? 1 : 2;
  }

  return [...units]..sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    return byRank != 0 ? byRank : ipSortKey(a.ip).compareTo(ipSortKey(b.ip));
  });
}

/// The footer line while reading.
String readingText(int done, int total) =>
    'Reading current values, $done of $total projectors';

/// The footer line when every projector is skipped: nothing can go out, so it
/// does not promise that changes are sent.
String nothingToSendText(List<BrightnessUnit> units) {
  final offline = units.any((u) => u.skip == SkipReason.offline);
  final standby = units.any((u) => u.skip == SkipReason.standby);
  final why = offline && standby
      ? 'offline or in standby'
      : offline
      ? 'offline'
      : 'in standby';
  return 'Nothing to send, all are $why';
}

/// The footer line after the reads, when some failed.
String readSummaryText(int total, int failed) =>
    'Read ${total - failed} of $total, $failed failed';

/// The footer line for the newest action: `Sending to 12 projectors, 8
/// done`, then `Sent to 18 of 20, 2 failed` or `Sent to 20 projectors`.
String runSummaryText({
  required int total,
  required int failed,
  required int done,
  required bool running,
}) {
  if (running) return 'Sending to ${projectorsText(total)}, $done done';
  if (failed == 0) return 'Sent to ${projectorsText(total)}';
  return 'Sent to ${total - failed} of $total, $failed failed';
}

/// Failed requests of one action fold into one event log row, opened to
/// each projector with its own line.
const brightnessFailedKind = LogGroupKind(
  'brightness-failed',
  'Brightness not sent',
);

/// What the event log says about one projector's failed request: what was
/// asked and why it did not go (never a login or a password).
String failureLogText(
  UnitRequest r,
  UnitResult failure, {
  String? code,
  String? error,
}) =>
    'Brightness Control: ${r.description} not sent: '
    '${failureWords(failure, code: code, error: error)}';

/// Reads that failed fold into one row as well.
const brightnessReadFailedKind = LogGroupKind(
  'brightness-read-failed',
  'Brightness not read',
);

/// What the event log says about a projector whose levels could not be read.
String readFailureLogText(UnitResult failure, {String? code, String? error}) =>
    'Brightness Control: current values not read: '
    '${failureWords(failure, code: code, error: error)}';
