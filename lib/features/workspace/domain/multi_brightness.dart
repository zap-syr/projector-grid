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
  refused;

  bool get failed => this == noReply || this == refused;

  /// For the Result column and the event log.
  String get reason => switch (this) {
    noReply => 'no reply',
    refused => 'refused',
    _ => '',
  };
}

/// What a projector's reply to a write says. `null` is a transport failure.
UnitResult classifyWriteReply(String? reply) {
  if (reply == null) return UnitResult.noReply;
  if (PanasonicProtocolService.isErrorCode(reply)) return UnitResult.refused;
  return UnitResult.sent;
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

  /// Read, not skipped: the controls act on it.
  bool get active => skip == null && read == UnitReadState.ok && mode != null;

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

  /// A read that got no answer: it is listed as failed and left out of what
  /// the controls act on.
  BrightnessUnit withReadFailed() =>
      copyWith(read: UnitReadState.failed, result: UnitResult.noReply);
}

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
// active are never touched.

List<BrightnessUnit> _mapActive(
  List<BrightnessUnit> units,
  BrightnessUnit Function(BrightnessUnit u) change,
) => [for (final u in units) u.active ? change(u) : u];

/// The slider: one value on every unit, each held at its own ceiling.
List<BrightnessUnit> setLight(List<BrightnessUnit> units, double v) =>
    _mapActive(units, (u) => u.copyWith(light: u.clampLight(v)));

/// - / +: every unit moves [steps] tenths from its own value.
List<BrightnessUnit> shiftLight(List<BrightnessUnit> units, int steps) =>
    _mapActive(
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
    _mapActive(units, (u) => _withMax(u, v));

List<BrightnessUnit> shiftMax(List<BrightnessUnit> units, int steps) =>
    _mapActive(units, (u) => _withMax(u, u.max + steps * lightStepPercent));

/// A mode pick: every unit goes to [mode]; a mode with a fixed Max shows it
/// at once, the levels follow once they are read.
List<BrightnessUnit> setMode(List<BrightnessUnit> units, OperatingMode mode) =>
    _mapActive(
      units,
      (u) => u.copyWith(mode: mode, max: mode.fixedMaxLightOutput ?? u.max),
    );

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
    if (max != null) return 'Max light output ${max!.toStringAsFixed(1)}%';
    return 'Light output ${light!.toStringAsFixed(1)}%';
  }
}

UnitRequest lightRequest(BrightnessUnit u) => UnitRequest(
  id: u.id,
  commands: ['VXX:LOPI2=${formatNtInt(protocolOfPercent(u.light))}'],
  light: u.light,
);

UnitRequest maxRequest(BrightnessUnit u) => UnitRequest(
  id: u.id,
  commands: ['VXX:LOPI3=${formatNtInt(protocolOfPercent(u.max))}'],
  max: u.max,
  light: u.pulledDown ? u.light : null,
);

UnitRequest modeRequest(BrightnessUnit u) => UnitRequest(
  id: u.id,
  commands: ['VXX:OPEI1=${u.mode!.protocolValue}'],
  mode: u.mode,
  max: u.mode!.fixedMaxLightOutput,
  rereadLevels: true,
);

/// The requests for [ids], in the order of [units].
List<UnitRequest> requestsFor(
  List<BrightnessUnit> units,
  Set<String> ids,
  UnitRequest Function(BrightnessUnit u) build,
) => [
  for (final u in units)
    if (u.active && ids.contains(u.id)) build(u),
];

/// The request went through: its values are what the projector holds now.
BrightnessUnit requestSucceeded(BrightnessUnit u, UnitRequest r) => u.copyWith(
  confirmedMode: r.mode,
  confirmedLight: r.light,
  confirmedMax: r.max,
  result: UnitResult.sent,
);

/// The request failed: a value still the one asked for goes back to what the
/// projector holds (a newer press stays).
BrightnessUnit requestFailed(
  BrightnessUnit u,
  UnitRequest r,
  UnitResult failure,
) => u.copyWith(
  mode: r.mode != null && u.mode == r.mode ? u.confirmedMode : null,
  light: r.light != null && _same(u.light, r.light!) ? u.confirmedLight : null,
  max: r.max != null && _same(u.max, r.max!) ? u.confirmedMax : null,
  result: failure,
);

/// Sending [r] again: the unit shows what is asked once more.
BrightnessUnit requestRepeated(BrightnessUnit u, UnitRequest r) => u.copyWith(
  mode: r.mode,
  light: r.light,
  max: r.max,
  result: UnitResult.none,
);

/// Projectors the footer's Retry failed writes to again: a write failed on
/// them. Read failures are [retryReadIds].
List<String> retryWriteIds(List<BrightnessUnit> units) => [
  for (final u in units)
    if (u.skip == null && u.read == UnitReadState.ok && u.result.failed) u.id,
];

List<String> retryReadIds(List<BrightnessUnit> units) => [
  for (final u in units)
    if (u.skip == null && u.read == UnitReadState.failed) u.id,
];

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
String modeHeading(List<BrightnessUnit> units) => modeCounts(units).length > 1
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
    return (tone: RowTone.failed, text: 'Failed, ${u.result.reason}');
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

/// What the event log says about one projector's failed request.
String failureLogText(UnitRequest r, UnitResult failure) =>
    'Brightness Control: ${r.description} not sent (${failure.reason})';
