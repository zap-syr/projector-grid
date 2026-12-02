import '../../../core/services/lenient_json.dart';
import '../../../core/theme/status_thresholds.dart';

enum AlertSeverity { warning, critical }

/// [slug] names the rule in OSC addresses (`/pgrid/alert/<slug>`) and in the
/// saved settings.
enum AlertRule {
  offline('offline', 'Offline'),
  error('error', 'Projector error'),
  signalLost('signal-lost', 'Signal lost'),
  intakeTemp('intake-temp', 'Intake temperature'),
  exhaustTemp('exhaust-temp', 'Exhaust temperature');

  const AlertRule(this.slug, this.label);

  final String slug;
  final String label;

  static AlertRule? fromSlug(String slug) =>
      values.where((r) => r.slug == slug).firstOrNull;
}

/// What's wrong with a temperature threshold pair typed in Preferences, or
/// null when it can be saved. Empty fields parse to null.
String? temperatureThresholdError(int? warm, int? hot) {
  if (warm == null || hot == null) return 'Enter both values';
  if (warm >= hot) return 'Warning must be below critical';
  return null;
}

/// Which alerts a notification channel (desktop notification, sound) fires
/// for.
enum AlertNotifyScope { critical, all }

/// How the Active alerts panel groups its rows; remembered between sessions.
enum AlertGrouping { projector, alert }

/// The alert preferences. A machine preference, not per-project, so it lives
/// in app settings.
class AlertSettings {
  /// Rules added later (§4b) are absent from a saved [enabled] set and so
  /// start off, which is what they need: each adds a poll query.
  static const Set<AlertRule> defaultEnabled = {
    AlertRule.offline,
    AlertRule.error,
    AlertRule.signalLost,
    AlertRule.intakeTemp,
    AlertRule.exhaustTemp,
  };

  final Set<AlertRule> enabled;
  final TempThreshold intake;
  final TempThreshold exhaust;
  final bool desktopNotification;
  final AlertNotifyScope desktopNotifyFor;
  final bool sound;
  final AlertNotifyScope soundFor;
  final bool osc;
  final AlertGrouping grouping;

  /// Projector grouping only: sort the projectors into the project's groups
  /// (sections, Ungrouped last).
  final bool byProjectGroups;

  const AlertSettings({
    this.enabled = defaultEnabled,
    this.intake = kDefaultIntakeTempThreshold,
    this.exhaust = kDefaultExhaustTempThreshold,
    this.desktopNotification = true,
    this.desktopNotifyFor = AlertNotifyScope.critical,
    this.sound = false,
    this.soundFor = AlertNotifyScope.critical,
    this.osc = true,
    this.grouping = AlertGrouping.projector,
    this.byProjectGroups = true,
  });

  bool isEnabled(AlertRule rule) => enabled.contains(rule);

  AlertSettings copyWith({
    Set<AlertRule>? enabled,
    TempThreshold? intake,
    TempThreshold? exhaust,
    bool? desktopNotification,
    AlertNotifyScope? desktopNotifyFor,
    bool? sound,
    AlertNotifyScope? soundFor,
    bool? osc,
    AlertGrouping? grouping,
    bool? byProjectGroups,
  }) => AlertSettings(
    enabled: enabled ?? this.enabled,
    intake: intake ?? this.intake,
    exhaust: exhaust ?? this.exhaust,
    desktopNotification: desktopNotification ?? this.desktopNotification,
    desktopNotifyFor: desktopNotifyFor ?? this.desktopNotifyFor,
    sound: sound ?? this.sound,
    soundFor: soundFor ?? this.soundFor,
    osc: osc ?? this.osc,
    grouping: grouping ?? this.grouping,
    byProjectGroups: byProjectGroups ?? this.byProjectGroups,
  );

  Map<String, dynamic> toJson() => {
    'enabled': [for (final r in enabled) r.slug],
    'intake': _thresholdToJson(intake),
    'exhaust': _thresholdToJson(exhaust),
    'desktopNotification': desktopNotification,
    'desktopNotifyFor': desktopNotifyFor.name,
    'sound': sound,
    'soundFor': soundFor.name,
    'osc': osc,
    'grouping': grouping.name,
    'byProjectGroups': byProjectGroups,
  };

  factory AlertSettings.fromJson(Map<String, dynamic> json) =>
      AlertSettings.read(LenientJson(json, 'App settings', prefix: 'alerts.'));

  /// Reads each key on its own: a value of the wrong type is that key's
  /// default and nothing else (see [LenientJson]).
  factory AlertSettings.read(LenientJson j) {
    return AlertSettings(
      enabled: _rules(j),
      intake: _threshold(j, 'intake', kDefaultIntakeTempThreshold),
      exhaust: _threshold(j, 'exhaust', kDefaultExhaustTempThreshold),
      desktopNotification: j.readBool('desktopNotification', true),
      desktopNotifyFor: j.readEnum(
        AlertNotifyScope.values,
        'desktopNotifyFor',
        AlertNotifyScope.critical,
      ),
      sound: j.readBool('sound', false),
      soundFor: j.readEnum(
        AlertNotifyScope.values,
        'soundFor',
        AlertNotifyScope.critical,
      ),
      osc: j.readBool('osc', true),
      grouping: j.readEnum(
        AlertGrouping.values,
        'grouping',
        AlertGrouping.projector,
      ),
      byProjectGroups: j.readBool('byProjectGroups', true),
    );
  }

  /// The saved slugs. A rule this version does not know is left out as
  /// before; an entry that is not text is left out and logged.
  static Set<AlertRule> _rules(LenientJson j) {
    final slugs = j.readList('enabled');
    if (slugs == null) return defaultEnabled;
    j.skipped('enabled', slugs.where((s) => s is! String).length);
    return {
      for (final slug in slugs)
        if (slug is String) ?AlertRule.fromSlug(slug),
    };
  }

  static Map<String, double> _thresholdToJson(TempThreshold t) => {
    'warm': t.warm,
    'hot': t.hot,
  };

  static TempThreshold _threshold(
    LenientJson j,
    String key,
    TempThreshold fallback,
  ) {
    final t = j.readObject(key);
    if (t == null) return fallback;
    return (
      warm: t.readDouble('warm', fallback.warm),
      hot: t.readDouble('hot', fallback.hot),
    );
  }
}
