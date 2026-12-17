import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_config_dir.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/atomic_file.dart';
import '../../../../core/services/lenient_json.dart';
import '../../domain/alert_rule.dart';
import '../../domain/alignment.dart';
import '../../domain/confirmation_policy.dart';

part 'app_settings_provider.g.dart';

/// Monitoring-table row density preset — drives row height, cell padding and
/// body font size together. See `MonitoringTable`.
enum MonitoringDensity { compact, standard, comfortable }

extension MonitoringDensityLabel on MonitoringDensity {
  String get label => switch (this) {
    MonitoringDensity.compact => 'Compact',
    MonitoringDensity.standard => 'Standard',
    MonitoringDensity.comfortable => 'Comfortable',
  };
}

class AppSettings {
  /// Bounds for the projector telemetry poll interval. The floor keeps a
  /// mistyped value (e.g. 1s) from hammering every projector on the network
  /// and taking the app down with it.
  static const int minPollingIntervalSeconds = 30;
  static const int maxPollingIntervalSeconds = 3600;
  static const int defaultPollingIntervalSeconds = 60;

  final int pollingIntervalSeconds;
  final ThemeMode themeMode;
  final bool oscActive;
  final String oscNetworkDevice;
  final int oscReceivePort;
  final String oscSendIp;
  final int oscSendPort;
  final bool showLogs;
  final bool isMonitoringView;

  /// The event log panel's height as the user left it. A window too small
  /// for it shows the panel shorter but keeps this, so it comes back when
  /// the window grows.
  static const double defaultEventLogHeight = 240;
  final double eventLogHeight;

  /// Web Access: the built-in HTTP server for the Web UI.
  static const int defaultWebPort = 8080;
  final bool webEnabled;
  final int webPort;

  /// The address Preferences shows the Web Access link with (show PCs have
  /// several NICs). Display only: the server listens on every interface.
  /// Empty: the first one found.
  final String webUrlIp;

  /// Salted hash of the Viewer PIN (`hashPin`); null until one is set, and
  /// Web Access can't be enabled without it.
  final String? webViewerPinHash;

  /// *Allow control*: operators may log in / unlock. Can't be on without an
  /// Operator PIN (salted hash, like the Viewer PIN's).
  final bool webAllowControl;
  final String? webOperatorPinHash;

  /// The Monitoring table's scale-to-viewport (vs. its pixel widths) and row
  /// density; the rest of its layout is `MonitoringViewSettings`.
  final bool monitoringFitToWidth;
  final MonitoringDensity monitoringDensity;

  /// Alignment mode choices, remembered between sessions.
  /// [alignmentOthersPattern] null = same as focused.
  final AlignmentPreset alignmentPreset;
  final String alignmentFocusedPattern;
  final String? alignmentOthersPattern;
  final bool alignmentShowNeighbours;
  final bool alignmentDiagonals;
  final AlignmentStepOrder alignmentStepOrder;

  /// Shutter fade times Alignment mode zeroed and hasn't written back yet,
  /// keyed by projector IP. Persisted so a quit or crash mid-mode still
  /// restores them on the next launch.
  final Map<String, ShutterFade> pendingFadeRestores;

  final AlertSettings alerts;

  /// Which commands ask before they are sent, on the desktop and on the web
  /// page.
  final ConfirmationPolicy confirmations;

  /// The projector login of the last Add Projectors, prefilled the next
  /// time: a rig usually shares one. Plain JSON like the rest of the file.
  final String lastProjectorLogin;
  final String lastProjectorPassword;

  /// The Free grid's operator preferences, remembered between sessions: the
  /// cursor on the selected point, the live preview while dragging and the
  /// colour of the grid overlay (0xRRGGBB). Whether the grid overlay itself
  /// is on is deliberately not kept: it is a picture on the projector, so it
  /// starts off each time the dialog opens.
  static const int defaultFreeGridOverlayRgb = 0x00FF00;
  final bool freeGridCursorOn;
  final bool freeGridLivePreview;
  final int freeGridOverlayRgb;

  /// The IPv4 address of the interface the user last picked in Projector
  /// Network Setup; null until they pick one. By address, as names repeat and
  /// change. It is kept when that adapter is missing, as it may be back.
  final String? networkSetupInterface;

  /// Look for a newer release once, a few seconds after the app starts.
  final bool checkForUpdatesAtStartup;

  /// The version (`X.Y.Z`) the user chose *Skip This Version* for: the status
  /// bar stops announcing it. A newer release is announced again.
  final String? skippedUpdateVersion;

  const AppSettings({
    this.pollingIntervalSeconds = defaultPollingIntervalSeconds,
    this.themeMode = ThemeMode.dark,
    this.oscActive = false,
    this.oscNetworkDevice = '',
    this.oscReceivePort = 8000,
    this.oscSendIp = '127.0.0.1',
    this.oscSendPort = 9000,
    this.showLogs = false,
    this.isMonitoringView = false,
    this.eventLogHeight = defaultEventLogHeight,
    this.webEnabled = false,
    this.webPort = defaultWebPort,
    this.webUrlIp = '',
    this.webViewerPinHash,
    this.webAllowControl = false,
    this.webOperatorPinHash,
    this.monitoringFitToWidth = true,
    this.monitoringDensity = MonitoringDensity.standard,
    this.alignmentPreset = AlignmentPreset.geometry,
    this.alignmentFocusedPattern = 'OTS:07',
    this.alignmentOthersPattern = 'OTS:70',
    this.alignmentShowNeighbours = false,
    this.alignmentDiagonals = false,
    this.alignmentStepOrder = AlignmentStepOrder.layout,
    this.pendingFadeRestores = const {},
    this.alerts = const AlertSettings(),
    this.confirmations = const ConfirmationPolicy(),
    this.lastProjectorLogin = '',
    this.lastProjectorPassword = '',
    this.freeGridCursorOn = true,
    this.freeGridLivePreview = true,
    this.freeGridOverlayRgb = defaultFreeGridOverlayRgb,
    this.networkSetupInterface,
    this.checkForUpdatesAtStartup = true,
    this.skippedUpdateVersion,
  });

  AppSettings copyWith({
    int? pollingIntervalSeconds,
    ThemeMode? themeMode,
    bool? oscActive,
    String? oscNetworkDevice,
    int? oscReceivePort,
    String? oscSendIp,
    int? oscSendPort,
    bool? showLogs,
    bool? isMonitoringView,
    double? eventLogHeight,
    bool? webEnabled,
    int? webPort,
    String? webUrlIp,
    String? webViewerPinHash,
    bool? webAllowControl,
    String? webOperatorPinHash,
    bool? monitoringFitToWidth,
    MonitoringDensity? monitoringDensity,
    AlignmentPreset? alignmentPreset,
    String? alignmentFocusedPattern,
    String? alignmentOthersPattern,
    bool clearAlignmentOthersPattern = false,
    bool? alignmentShowNeighbours,
    bool? alignmentDiagonals,
    AlignmentStepOrder? alignmentStepOrder,
    Map<String, ShutterFade>? pendingFadeRestores,
    AlertSettings? alerts,
    ConfirmationPolicy? confirmations,
    String? lastProjectorLogin,
    String? lastProjectorPassword,
    bool? freeGridCursorOn,
    bool? freeGridLivePreview,
    int? freeGridOverlayRgb,
    String? networkSetupInterface,
    bool? checkForUpdatesAtStartup,
    String? skippedUpdateVersion,
    bool clearSkippedUpdateVersion = false,
  }) {
    return AppSettings(
      pollingIntervalSeconds:
          pollingIntervalSeconds ?? this.pollingIntervalSeconds,
      themeMode: themeMode ?? this.themeMode,
      oscActive: oscActive ?? this.oscActive,
      oscNetworkDevice: oscNetworkDevice ?? this.oscNetworkDevice,
      oscReceivePort: oscReceivePort ?? this.oscReceivePort,
      oscSendIp: oscSendIp ?? this.oscSendIp,
      oscSendPort: oscSendPort ?? this.oscSendPort,
      showLogs: showLogs ?? this.showLogs,
      isMonitoringView: isMonitoringView ?? this.isMonitoringView,
      eventLogHeight: eventLogHeight ?? this.eventLogHeight,
      webEnabled: webEnabled ?? this.webEnabled,
      webPort: webPort ?? this.webPort,
      webUrlIp: webUrlIp ?? this.webUrlIp,
      webViewerPinHash: webViewerPinHash ?? this.webViewerPinHash,
      webAllowControl: webAllowControl ?? this.webAllowControl,
      webOperatorPinHash: webOperatorPinHash ?? this.webOperatorPinHash,
      monitoringFitToWidth: monitoringFitToWidth ?? this.monitoringFitToWidth,
      monitoringDensity: monitoringDensity ?? this.monitoringDensity,
      alignmentPreset: alignmentPreset ?? this.alignmentPreset,
      alignmentFocusedPattern:
          alignmentFocusedPattern ?? this.alignmentFocusedPattern,
      alignmentOthersPattern: clearAlignmentOthersPattern
          ? null
          : (alignmentOthersPattern ?? this.alignmentOthersPattern),
      alignmentShowNeighbours:
          alignmentShowNeighbours ?? this.alignmentShowNeighbours,
      alignmentDiagonals: alignmentDiagonals ?? this.alignmentDiagonals,
      alignmentStepOrder: alignmentStepOrder ?? this.alignmentStepOrder,
      pendingFadeRestores: pendingFadeRestores ?? this.pendingFadeRestores,
      alerts: alerts ?? this.alerts,
      confirmations: confirmations ?? this.confirmations,
      lastProjectorLogin: lastProjectorLogin ?? this.lastProjectorLogin,
      lastProjectorPassword:
          lastProjectorPassword ?? this.lastProjectorPassword,
      freeGridCursorOn: freeGridCursorOn ?? this.freeGridCursorOn,
      freeGridLivePreview: freeGridLivePreview ?? this.freeGridLivePreview,
      freeGridOverlayRgb: freeGridOverlayRgb ?? this.freeGridOverlayRgb,
      networkSetupInterface:
          networkSetupInterface ?? this.networkSetupInterface,
      checkForUpdatesAtStartup:
          checkForUpdatesAtStartup ?? this.checkForUpdatesAtStartup,
      skippedUpdateVersion: clearSkippedUpdateVersion
          ? null
          : (skippedUpdateVersion ?? this.skippedUpdateVersion),
    );
  }

  Map<String, dynamic> toJson() => {
    'pollingIntervalSeconds': pollingIntervalSeconds,
    'themeMode': themeMode.name,
    'oscActive': oscActive,
    'oscNetworkDevice': oscNetworkDevice,
    'oscReceivePort': oscReceivePort,
    'oscSendIp': oscSendIp,
    'oscSendPort': oscSendPort,
    'showLogs': showLogs,
    'isMonitoringView': isMonitoringView,
    'eventLogHeight': eventLogHeight,
    'webEnabled': webEnabled,
    'webPort': webPort,
    'webUrlIp': webUrlIp,
    'webViewerPinHash': webViewerPinHash,
    'webAllowControl': webAllowControl,
    'webOperatorPinHash': webOperatorPinHash,
    'monitoringFitToWidth': monitoringFitToWidth,
    'monitoringDensity': monitoringDensity.name,
    'alignmentPreset': alignmentPreset.name,
    'alignmentFocusedPattern': alignmentFocusedPattern,
    'alignmentOthersPattern': alignmentOthersPattern,
    'alignmentShowNeighbours': alignmentShowNeighbours,
    'alignmentDiagonals': alignmentDiagonals,
    'alignmentStepOrder': alignmentStepOrder.name,
    'pendingFadeRestores': {
      for (final e in pendingFadeRestores.entries)
        e.key: {'in': e.value.fadeIn, 'out': e.value.fadeOut},
    },
    'alerts': alerts.toJson(),
    'confirmations': confirmations.toJson(),
    'lastProjectorLogin': lastProjectorLogin,
    'lastProjectorPassword': lastProjectorPassword,
    'freeGridCursorOn': freeGridCursorOn,
    'freeGridLivePreview': freeGridLivePreview,
    'freeGridOverlayRgb': freeGridOverlayRgb,
    'networkSetupInterface': networkSetupInterface,
    'checkForUpdatesAtStartup': checkForUpdatesAtStartup,
    'skippedUpdateVersion': skippedUpdateVersion,
  };

  /// Each key is read on its own ([LenientJson]): a value of the wrong type
  /// resets that key to its default, logs it, and the rest of the file loads.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final j = LenientJson(json, 'App settings');
    final alerts = j.readObject('alerts');
    final confirmations = j.readObject('confirmations');
    // Web Access is never on without the PINs it asks for (Preferences does
    // not allow it, and the server reads the viewer hash as set). A hash that
    // was reset because its key was damaged must not leave it on.
    final viewerHash = j.readStringOrNull('webViewerPinHash');
    final operatorHash = j.readStringOrNull('webOperatorPinHash');
    var webEnabled = j.readBool('webEnabled', false);
    if (webEnabled && viewerHash == null) {
      webEnabled = false;
      AppLog.warn(
        'App settings: Web Access turned off, its viewer PIN is not usable',
      );
    }
    var webAllowControl = j.readBool('webAllowControl', false);
    if (webAllowControl && operatorHash == null) {
      webAllowControl = false;
      AppLog.warn(
        'App settings: Allow control turned off, its operator PIN is not '
        'usable',
      );
    }
    return AppSettings(
      pollingIntervalSeconds: j
          .readInt('pollingIntervalSeconds', defaultPollingIntervalSeconds)
          .clamp(minPollingIntervalSeconds, maxPollingIntervalSeconds),
      themeMode: j.readEnum(ThemeMode.values, 'themeMode', ThemeMode.dark),
      oscActive: j.readBool('oscActive', false),
      oscNetworkDevice: j.readString('oscNetworkDevice', ''),
      oscReceivePort: j.readInt('oscReceivePort', 8000),
      oscSendIp: j.readString('oscSendIp', '127.0.0.1'),
      oscSendPort: j.readInt('oscSendPort', 9000),
      showLogs: j.readBool('showLogs', false),
      isMonitoringView: j.readBool('isMonitoringView', false),
      eventLogHeight: j.readDouble('eventLogHeight', defaultEventLogHeight),
      webEnabled: webEnabled,
      webPort: j.readInt('webPort', defaultWebPort),
      webUrlIp: j.readString('webUrlIp', ''),
      webViewerPinHash: viewerHash,
      webAllowControl: webAllowControl,
      webOperatorPinHash: operatorHash,
      monitoringFitToWidth: j.readBool('monitoringFitToWidth', true),
      monitoringDensity: j.readEnum(
        MonitoringDensity.values,
        'monitoringDensity',
        MonitoringDensity.standard,
      ),
      alignmentPreset: j.readEnum(
        AlignmentPreset.values,
        'alignmentPreset',
        AlignmentPreset.geometry,
      ),
      alignmentFocusedPattern: j.readString(
        'alignmentFocusedPattern',
        'OTS:07',
      ),
      // A key that is there and null means "same as focused".
      alignmentOthersPattern: j.readStringOrNull(
        'alignmentOthersPattern',
        missing: 'OTS:70',
      ),
      alignmentShowNeighbours: j.readBool('alignmentShowNeighbours', false),
      alignmentDiagonals: j.readBool('alignmentDiagonals', false),
      alignmentStepOrder: j.readEnum(
        AlignmentStepOrder.values,
        'alignmentStepOrder',
        AlignmentStepOrder.layout,
      ),
      pendingFadeRestores: _fadeRestores(j),
      alerts: alerts == null
          ? const AlertSettings()
          : AlertSettings.read(alerts),
      confirmations: confirmations == null
          ? const ConfirmationPolicy()
          : ConfirmationPolicy.read(confirmations),
      lastProjectorLogin: j.readString('lastProjectorLogin', ''),
      lastProjectorPassword: j.readString('lastProjectorPassword', ''),
      freeGridCursorOn: j.readBool('freeGridCursorOn', true),
      freeGridLivePreview: j.readBool('freeGridLivePreview', true),
      freeGridOverlayRgb: j
          .readInt('freeGridOverlayRgb', defaultFreeGridOverlayRgb)
          .clamp(0, 0xFFFFFF),
      // Empty means none, like a key that is missing.
      networkSetupInterface: switch (j.readStringOrNull(
        'networkSetupInterface',
      )) {
        final String s when s.isNotEmpty => s,
        _ => null,
      },
      checkForUpdatesAtStartup: j.readBool('checkForUpdatesAtStartup', true),
      skippedUpdateVersion: switch (j.readStringOrNull(
        'skippedUpdateVersion',
      )) {
        final String s when s.isNotEmpty => s,
        _ => null,
      },
    );
  }

  /// The shutter fades Alignment still has to put back, by projector IP. An
  /// entry that is not `{in, out}` of text is left out and logged.
  static Map<String, ShutterFade> _fadeRestores(LenientJson j) {
    final raw = j.readMap('pendingFadeRestores');
    if (raw == null) return const {};
    final restores = <String, ShutterFade>{};
    var skipped = 0;
    for (final MapEntry(:key, :value) in raw.entries) {
      if (value is Map && value['in'] is String && value['out'] is String) {
        restores[key] = (
          fadeIn: value['in'] as String,
          fadeOut: value['out'] as String,
        );
      } else {
        skipped++;
      }
    }
    j.skipped('pendingFadeRestores', skipped);
    return restores;
  }
}

@Riverpod(keepAlive: true)
class AppSettingsNotifier extends _$AppSettingsNotifier {
  static String get _filePath => appConfigFilePath('app_settings.json');

  @override
  AppSettings build() => _load();

  AppSettings _load() =>
      readJsonConfigOrQuarantine(
        _filePath,
        'App settings',
        (json) => AppSettings.fromJson(json as Map<String, dynamic>),
      ) ??
      const AppSettings();

  void _save(AppSettings settings) => saveConfigFileSync(
    _filePath,
    'App settings',
    jsonEncode(settings.toJson()),
  );

  void setPollingInterval(int seconds) {
    final clamped = seconds.clamp(
      AppSettings.minPollingIntervalSeconds,
      AppSettings.maxPollingIntervalSeconds,
    );
    state = state.copyWith(pollingIntervalSeconds: clamped);
    _save(state);
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _save(state);
  }

  void setOscActive(bool active) {
    state = state.copyWith(oscActive: active);
    _save(state);
  }

  void setOscNetworkDevice(String device) {
    state = state.copyWith(oscNetworkDevice: device);
    _save(state);
  }

  void setOscReceivePort(int port) {
    state = state.copyWith(oscReceivePort: port);
    _save(state);
  }

  void setOscSendIp(String ip) {
    state = state.copyWith(oscSendIp: ip);
    _save(state);
  }

  void setOscSendPort(int port) {
    state = state.copyWith(oscSendPort: port);
    _save(state);
  }

  void setShowLogs(bool show) {
    state = state.copyWith(showLogs: show);
    _save(state);
  }

  void setEventLogHeight(double height) {
    state = state.copyWith(eventLogHeight: height);
    _save(state);
  }

  void setMonitoringView(bool monitoring) {
    state = state.copyWith(isMonitoringView: monitoring);
    _save(state);
  }

  void setWebEnabled(bool enabled) {
    state = state.copyWith(webEnabled: enabled);
    _save(state);
  }

  void setWebPort(int port) {
    state = state.copyWith(webPort: port);
    _save(state);
  }

  void setWebUrlIp(String ip) {
    state = state.copyWith(webUrlIp: ip);
    _save(state);
  }

  void setWebViewerPinHash(String hash) {
    state = state.copyWith(webViewerPinHash: hash);
    _save(state);
  }

  void setWebAllowControl(bool allow) {
    state = state.copyWith(webAllowControl: allow);
    _save(state);
  }

  void setWebOperatorPinHash(String hash) {
    state = state.copyWith(webOperatorPinHash: hash);
    _save(state);
  }

  void setMonitoringFitToWidth(bool fit) {
    state = state.copyWith(monitoringFitToWidth: fit);
    _save(state);
  }

  void setMonitoringDensity(MonitoringDensity density) {
    state = state.copyWith(monitoringDensity: density);
    _save(state);
  }

  void setAlignmentPatterns({
    required AlignmentPreset preset,
    required String focused,
    required String? others,
  }) {
    state = state.copyWith(
      alignmentPreset: preset,
      alignmentFocusedPattern: focused,
      alignmentOthersPattern: others,
      clearAlignmentOthersPattern: others == null,
    );
    _save(state);
  }

  void setAlignmentShowNeighbours(bool show) {
    state = state.copyWith(alignmentShowNeighbours: show);
    _save(state);
  }

  void setAlignmentDiagonals(bool diagonals) {
    state = state.copyWith(alignmentDiagonals: diagonals);
    _save(state);
  }

  void setAlignmentStepOrder(AlignmentStepOrder order) {
    state = state.copyWith(alignmentStepOrder: order);
    _save(state);
  }

  void setAlertSettings(AlertSettings alerts) {
    state = state.copyWith(alerts: alerts);
    _save(state);
  }

  void setConfirmations(ConfirmationPolicy confirmations) {
    state = state.copyWith(confirmations: confirmations);
    _save(state);
  }

  void setLastProjectorLogin(String login, String password) {
    state = state.copyWith(
      lastProjectorLogin: login,
      lastProjectorPassword: password,
    );
    _save(state);
  }

  void setFreeGridCursorOn(bool on) {
    if (state.freeGridCursorOn == on) return;
    state = state.copyWith(freeGridCursorOn: on);
    _save(state);
  }

  void setFreeGridLivePreview(bool on) {
    if (state.freeGridLivePreview == on) return;
    state = state.copyWith(freeGridLivePreview: on);
    _save(state);
  }

  void setFreeGridOverlayRgb(int rgb) {
    if (state.freeGridOverlayRgb == rgb) return;
    state = state.copyWith(freeGridOverlayRgb: rgb);
    _save(state);
  }

  void setNetworkSetupInterface(String address) {
    if (state.networkSetupInterface == address) return;
    state = state.copyWith(networkSetupInterface: address);
    _save(state);
  }

  void setCheckForUpdatesAtStartup(bool check) {
    if (state.checkForUpdatesAtStartup == check) return;
    state = state.copyWith(checkForUpdatesAtStartup: check);
    _save(state);
  }

  /// Null forgets the skipped version.
  void setSkippedUpdateVersion(String? version) {
    if (state.skippedUpdateVersion == version) return;
    state = state.copyWith(
      skippedUpdateVersion: version,
      clearSkippedUpdateVersion: version == null,
    );
    _save(state);
  }

  void setPendingFadeRestore(String ip, ShutterFade? fade) {
    final next = Map<String, ShutterFade>.of(state.pendingFadeRestores);
    if (fade == null) {
      next.remove(ip);
    } else {
      next[ip] = fade;
    }
    state = state.copyWith(pendingFadeRestores: Map.unmodifiable(next));
    _save(state);
  }
}
