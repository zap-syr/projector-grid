import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/web_auth.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/alert_rule.dart';
import '../../domain/confirmation_policy.dart';
import '../../domain/osc_status.dart';
import '../../domain/web_clients.dart';
import '../../domain/web_pins.dart';
import '../providers/alert_delivery_providers.dart';
import '../providers/app_settings_provider.dart';
import '../providers/osc_provider.dart';
import '../providers/web_clients_provider.dart';
import '../providers/web_server_provider.dart';
import '../providers/workspace_provider.dart';
import 'common/app_switch.dart';
import 'common/dialog_parts.dart';
import 'common/focus_clear_of_fade.dart';
import 'common/focus_hold.dart';
import 'common/focus_in_sight.dart';
import 'common/ring_focus.dart';
import 'common/segmented_tabs.dart';
import 'dialog_title_bar.dart';
import 'network_setup/activation_key_guard.dart';
import 'preferences/confirmations_section.dart';
import 'settings_dropdown.dart';
import 'settings_rows.dart';
import 'settings_value_field.dart';

enum PreferencesSection {
  general('General', Icons.tune),
  confirmations('Confirmations', Icons.verified_user_outlined),
  alerts('Alerts', Icons.notifications_outlined),
  osc('OSC', Icons.sensors),
  web('Web Access', Icons.language);

  const PreferencesSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

typedef _Section = PreferencesSection;

class PreferencesDialog extends ConsumerStatefulWidget {
  const PreferencesDialog({
    super.key,
    this.section = PreferencesSection.general,
  });

  /// The section it opens on (the status bar's OSC and Web items pass
  /// theirs).
  final PreferencesSection section;

  @override
  ConsumerState<PreferencesDialog> createState() => _PreferencesDialogState();
}

class _PreferencesDialogState extends ConsumerState<PreferencesDialog> {
  late var _section = widget.section;

  // General
  late final TextEditingController _intervalController;
  late ThemeMode _selectedTheme;
  late bool _checkForUpdates;

  /// The Theme row's control slot: the labelled strip is 276.6 px at text
  /// scale 1.0 and sits at the slot's right edge; the extra room keeps the
  /// labels up to about scale 1.5.
  static const _themeSlotWidth = 340.0;

  /// The icon-only strip (three 42 px tabs, gaps and inset) at any scale.
  static const _themeIconsWidth = 140.0;

  static const _themeTabs = [
    SegmentedTab(
      value: ThemeMode.light,
      label: 'Light',
      icon: Icons.light_mode,
    ),
    SegmentedTab(value: ThemeMode.dark, label: 'Dark', icon: Icons.dark_mode),
    // Follows the OS light / dark setting, live.
    SegmentedTab(value: ThemeMode.system, label: 'System', icon: Icons.monitor),
  ];

  // Confirmations: a copy until Save.
  late ConfirmationPolicy _confirmations;

  // Alerts: thresholds live in their own fields until Save.
  late AlertSettings _alerts;
  late final TextEditingController _intakeWarmController;
  late final TextEditingController _intakeHotController;
  late final TextEditingController _exhaustWarmController;
  late final TextEditingController _exhaustHotController;
  String? _intakeError;
  String? _exhaustError;

  // OSC
  late bool _oscActive;
  late String _selectedNetworkDevice;
  late final TextEditingController _oscReceivePortController;
  late final TextEditingController _oscSendIpController;
  late final TextEditingController _oscSendPortController;

  // Web Access
  late bool _webEnabled;
  late final TextEditingController _webPortController;
  final _webPinController = TextEditingController();
  String? _webPinError;
  late bool _webAllowControl;
  final _webOperatorPinController = TextEditingController();
  String? _webOperatorPinError;
  String? _webUrlIp;

  List<NetworkInterface>? _networkInterfaces;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(appSettingsProvider);
    _intervalController = TextEditingController(
      text: settings.pollingIntervalSeconds.toString(),
    );
    _selectedTheme = settings.themeMode;
    _checkForUpdates = settings.checkForUpdatesAtStartup;
    _confirmations = settings.confirmations;
    _alerts = settings.alerts;
    String degrees(double c) => c.round().toString();
    _intakeWarmController = TextEditingController(
      text: degrees(_alerts.intake.warm),
    );
    _intakeHotController = TextEditingController(
      text: degrees(_alerts.intake.hot),
    );
    _exhaustWarmController = TextEditingController(
      text: degrees(_alerts.exhaust.warm),
    );
    _exhaustHotController = TextEditingController(
      text: degrees(_alerts.exhaust.hot),
    );
    _oscActive = settings.oscActive;
    _selectedNetworkDevice = settings.oscNetworkDevice;
    _oscReceivePortController = TextEditingController(
      text: settings.oscReceivePort.toString(),
    );
    _oscSendIpController = TextEditingController(text: settings.oscSendIp);
    _oscSendPortController = TextEditingController(
      text: settings.oscSendPort.toString(),
    );
    _webEnabled = settings.webEnabled;
    _webAllowControl = settings.webAllowControl;
    _webPortController = TextEditingController(
      text: settings.webPort.toString(),
    );
    _loadNetworkInterfaces();
  }

  Future<void> _loadNetworkInterfaces() async {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
      type: InternetAddressType.IPv4,
    );
    if (mounted) {
      setState(() {
        _networkInterfaces = interfaces;
        // The saved address while this machine still has it (a NIC can be
        // unplugged or readdressed), the first one otherwise.
        final saved = ref.read(appSettingsProvider).webUrlIp;
        _webUrlIp = _localIps.contains(saved) ? saved : _localIps.firstOrNull;
      });
    }
  }

  List<String> get _localIps => [
    for (final iface in _networkInterfaces ?? const <NetworkInterface>[])
      for (final addr in iface.addresses) addr.address,
  ];

  String _webUrl(String ip) => 'http://$ip:${_webPortController.text}';

  /// Footer summary of a rejected Save; names the field because the bare
  /// messages ("Required") don't say which value they're about.
  String? get _saveError => _intakeError != null
      ? 'Intake temperature: $_intakeError'
      : _exhaustError != null
      ? 'Exhaust temperature: $_exhaustError'
      : _webPinError != null
      ? 'Viewer PIN: $_webPinError'
      : _webOperatorPinError != null
      ? 'Operator PIN: $_webOperatorPinError'
      : null;

  bool get _alertsHaveError => _intakeError != null || _exhaustError != null;
  bool get _webHasError => _webPinError != null || _webOperatorPinError != null;

  @override
  void dispose() {
    _intervalController.dispose();
    _intakeWarmController.dispose();
    _intakeHotController.dispose();
    _exhaustWarmController.dispose();
    _exhaustHotController.dispose();
    _oscReceivePortController.dispose();
    _oscSendIpController.dispose();
    _oscSendPortController.dispose();
    _webPortController.dispose();
    _webPinController.dispose();
    _webOperatorPinController.dispose();
    super.dispose();
  }

  void _save() {
    // Captured before any OSC field writes below, so we can tell whether the
    // connection parameters actually changed (needed to decide whether a
    // live socket needs rebinding, not just whether OSC was toggled).
    final oldSettings = ref.read(appSettingsProvider);

    // Checked before anything is written, so a rejected value saves nothing.
    final intakeWarm = int.tryParse(_intakeWarmController.text);
    final intakeHot = int.tryParse(_intakeHotController.text);
    final exhaustWarm = int.tryParse(_exhaustWarmController.text);
    final exhaustHot = int.tryParse(_exhaustHotController.text);
    final intakeError = temperatureThresholdError(intakeWarm, intakeHot);
    final exhaustError = temperatureThresholdError(exhaustWarm, exhaustHot);
    final pin = _webPinController.text;
    final operatorPin = _webOperatorPinController.text;
    final pinErrors = validateWebPins(
      viewerPin: pin,
      operatorPin: operatorPin,
      enabled: _webEnabled,
      allowControl: _webAllowControl,
      viewerHash: oldSettings.webViewerPinHash,
      operatorHash: oldSettings.webOperatorPinHash,
    );
    if (intakeError != null ||
        exhaustError != null ||
        pinErrors.viewer != null ||
        pinErrors.operator != null) {
      setState(() {
        _intakeError = intakeError;
        _exhaustError = exhaustError;
        _webPinError = pinErrors.viewer;
        _webOperatorPinError = pinErrors.operator;
        _section = _alertsHaveError ? _Section.alerts : _Section.web;
      });
      return;
    }

    // General
    final parsed = int.tryParse(_intervalController.text);
    if (parsed != null) {
      final interval = parsed.clamp(
        AppSettings.minPollingIntervalSeconds,
        AppSettings.maxPollingIntervalSeconds,
      );
      // Reflect the clamped value back so the field never shows a rejected entry.
      _intervalController.text = interval.toString();
      ref.read(appSettingsProvider.notifier).setPollingInterval(interval);
      ref.read(workspaceProvider.notifier).setPollingInterval(interval);
    }
    ref.read(appSettingsProvider.notifier).setThemeMode(_selectedTheme);

    final settingsNotifier = ref.read(appSettingsProvider.notifier);
    settingsNotifier.setCheckForUpdatesAtStartup(_checkForUpdates);

    // Confirmations
    settingsNotifier.setConfirmations(_confirmations);

    // Alerts
    settingsNotifier.setAlertSettings(
      _alerts.copyWith(
        intake: (warm: intakeWarm!.toDouble(), hot: intakeHot!.toDouble()),
        exhaust: (warm: exhaustWarm!.toDouble(), hot: exhaustHot!.toDouble()),
      ),
    );

    // OSC settings
    settingsNotifier.setOscNetworkDevice(_selectedNetworkDevice);
    final recvPort = int.tryParse(_oscReceivePortController.text);
    if (recvPort != null && recvPort > 0) {
      settingsNotifier.setOscReceivePort(recvPort);
    }
    final sendIp = _oscSendIpController.text.trim();
    settingsNotifier.setOscSendIp(sendIp);
    final sendPort = int.tryParse(_oscSendPortController.text);
    if (sendPort != null && sendPort > 0) {
      settingsNotifier.setOscSendPort(sendPort);
    }

    // OSC active toggle — compare against persisted setting, not auto-dispose provider state
    final oscNotifier = ref.read(oscProvider.notifier);
    final wasActive = oldSettings.oscActive;
    final connectionParamsChanged =
        _selectedNetworkDevice != oldSettings.oscNetworkDevice ||
        (recvPort != null &&
            recvPort > 0 &&
            recvPort != oldSettings.oscReceivePort) ||
        sendIp != oldSettings.oscSendIp ||
        (sendPort != null &&
            sendPort > 0 &&
            sendPort != oldSettings.oscSendPort);

    if (_oscActive && !wasActive) {
      oscNotifier.start();
    } else if (!_oscActive && wasActive) {
      oscNotifier.stop();
    } else if (_oscActive && wasActive && connectionParamsChanged) {
      // OSC stays enabled but the receive port/device or send IP/port
      // changed — the already-bound socket won't pick that up on its own,
      // so rebind it with the new settings.
      oscNotifier.restart();
    }

    // Web Access — port and PIN are saved first because start() reads them.
    final webPort = int.tryParse(_webPortController.text);
    final webPortValid = webPort != null && webPort > 0 && webPort <= 65535;
    if (webPortValid) settingsNotifier.setWebPort(webPort);
    if (_webUrlIp case final ip?) settingsNotifier.setWebUrlIp(ip);
    final webNotifier = ref.read(webServerProvider.notifier);
    if (pin.isNotEmpty) webNotifier.setViewerPin(pin);
    if (operatorPin.isNotEmpty) webNotifier.setOperatorPin(operatorPin);
    if (_webAllowControl != oldSettings.webAllowControl) {
      webNotifier.setAllowControl(_webAllowControl);
    }
    if (_webEnabled && !oldSettings.webEnabled) {
      webNotifier.start();
    } else if (!_webEnabled && oldSettings.webEnabled) {
      webNotifier.stop();
    } else if (_webEnabled && webPortValid && webPort != oldSettings.webPort) {
      webNotifier.restart();
    }

    Navigator.of(context).pop();
  }

  Widget _numberField(
    TextEditingController controller, {
    String? unit,
    double inputWidth = 44,
  }) => SettingsValueField(
    controller: controller,
    unit: unit,
    inputWidth: inputWidth,
  );

  Widget _pinField({
    required TextEditingController controller,
    required String? error,
    required VoidCallback clearError,
    required bool isSet,
    bool enabled = true,
  }) => SettingsValueField(
    controller: controller,
    numeric: false,
    obscureText: true,
    maxLength: 8,
    width: 132,
    enabled: enabled,
    hasError: error != null,
    hintText: isSet ? 'Unchanged' : 'Not set',
    onChanged: (_) {
      if (error != null) setState(clearError);
    },
  );

  List<SettingsDropdownEntry<String>> get _interfaceEntries => [
    for (final iface in _networkInterfaces ?? const <NetworkInterface>[])
      for (final addr in iface.addresses)
        SettingsDropdownEntry(
          value: addr.address,
          label: addr.address,
          detail: iface.name,
        ),
  ];

  Widget _buildGeneral() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 20,
    children: [
      SettingsGroup(
        title: 'Monitoring',
        children: [
          SettingsRow(
            label: 'Update interval',
            hint:
                '${AppSettings.minPollingIntervalSeconds} to '
                '${AppSettings.maxPollingIntervalSeconds} s',
            controlWidth: 120,
            control: _numberField(_intervalController, unit: 's'),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Appearance',
        children: [
          Builder(
            builder: (context) {
              // Steps down to icons (labels in tooltips) when the labelled
              // strip no longer fits the slot, at a large text scale. The
              // slot then shrinks to the icon strip, so the label keeps its
              // room instead of breaking mid-word.
              final iconOnly =
                  SegmentedTabs.widthOf(context, [
                    for (final t in _themeTabs) t.label,
                  ], icons: true) >
                  _themeSlotWidth;
              return SettingsRow(
                label: 'Theme',
                controlWidth: iconOnly ? _themeIconsWidth : _themeSlotWidth,
                control: SegmentedTabs<ThemeMode>(
                  expand: false,
                  iconOnly: iconOnly,
                  short: false,
                  tabs: _themeTabs,
                  selected: _selectedTheme,
                  onChanged: (mode) => setState(() => _selectedTheme = mode),
                ),
              );
            },
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(
            title: 'Updates',
            children: [
              SettingsRow(
                label: 'Check for updates at startup',
                hint:
                    'Looks for a new version once per start. Nothing '
                    'downloads until you ask.',
                controlWidth: 52,
                control: AppSwitch(
                  value: _checkForUpdates,
                  onChanged: (v) => setState(() => _checkForUpdates = v),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              defaultTargetPlatform == TargetPlatform.macOS
                  ? 'Check for Updates in the Projector Grid menu works '
                        'with this off.'
                  : 'Check for Updates in the Help menu works with this off.',
              style: AppText.of(context).description.copyWith(height: 1.44),
            ),
          ),
        ],
      ),
    ],
  );

  void _setRule(AlertRule rule, bool on) => setState(
    () => _alerts = _alerts.copyWith(
      enabled: on
          ? {..._alerts.enabled, rule}
          : _alerts.enabled.difference({rule}),
    ),
  );

  SettingsRow _ruleRow(
    AlertRule rule, {
    required String hint,
    AlertSeverity? severity,
    List<Widget> fields = const [],
    String? error,
  }) {
    final on = _alerts.isEnabled(rule);
    return SettingsRow(
      label: rule.label,
      hint: hint,
      error: error,
      enabled: on,
      leading: severity == null
          ? const SizedBox(width: 16)
          : _SeverityIcon(severity),
      controlWidth: 260,
      control: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          if (fields.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: fields),
          AppSwitch(value: on, onChanged: (v) => _setRule(rule, v)),
        ],
      ),
    );
  }

  /// Warning and critical fields of one temperature rule.
  List<Widget> _thresholdFields(
    AlertRule rule,
    TextEditingController warm,
    TextEditingController hot,
    String? error,
    VoidCallback clearError,
  ) => [
    for (final (controller, severity) in [
      (warm, AlertSeverity.warning),
      (hot, AlertSeverity.critical),
    ])
      SettingsValueField(
        controller: controller,
        unit: '°C',
        inputWidth: 24,
        leading: _SeverityIcon(severity, size: 14),
        enabled: _alerts.isEnabled(rule),
        hasError: error != null,
        semanticLabel: '${rule.label} ${severity.name}',
        onChanged: (_) {
          if (error != null) setState(clearError);
        },
      ),
  ];

  Widget _scopeButton(
    AlertNotifyScope value,
    bool enabled,
    ValueChanged<AlertNotifyScope> onChanged,
  ) => SegmentedTabs<AlertNotifyScope>(
    expand: false,
    enabled: enabled,
    tabs: const [
      SegmentedTab(value: AlertNotifyScope.critical, label: 'Critical'),
      SegmentedTab(value: AlertNotifyScope.all, label: 'All'),
    ],
    selected: value,
    onChanged: onChanged,
  );

  Widget _buildAlerts() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 20,
    children: [
      SettingsGroup(
        title: 'Rules',
        children: [
          _ruleRow(
            AlertRule.offline,
            hint: 'Poll gets no answer',
            severity: AlertSeverity.critical,
          ),
          _ruleRow(
            AlertRule.error,
            hint: 'Any error the projector reports',
            severity: AlertSeverity.critical,
          ),
          _ruleRow(
            AlertRule.signalLost,
            hint: 'Every dropout while powered on',
            severity: AlertSeverity.critical,
          ),
          _ruleRow(
            AlertRule.intakeTemp,
            hint: 'Also tints the Monitoring table',
            error: _intakeError,
            fields: _thresholdFields(
              AlertRule.intakeTemp,
              _intakeWarmController,
              _intakeHotController,
              _intakeError,
              () => _intakeError = null,
            ),
          ),
          _ruleRow(
            AlertRule.exhaustTemp,
            hint: 'Also tints the Monitoring table',
            error: _exhaustError,
            fields: _thresholdFields(
              AlertRule.exhaustTemp,
              _exhaustWarmController,
              _exhaustHotController,
              _exhaustError,
              () => _exhaustError = null,
            ),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Notify',
        children: [
          SettingsRow(
            label: 'Desktop notification',
            control: AppSwitch(
              value: _alerts.desktopNotification,
              onChanged: (v) => setState(
                () => _alerts = _alerts.copyWith(desktopNotification: v),
              ),
            ),
          ),
          SettingsRow(
            label: 'Notify for',
            indented: true,
            enabled: _alerts.desktopNotification,
            control: _scopeButton(
              _alerts.desktopNotifyFor,
              _alerts.desktopNotification,
              (v) => setState(
                () => _alerts = _alerts.copyWith(desktopNotifyFor: v),
              ),
            ),
          ),
          SettingsRow(
            label: 'Sound',
            control: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                // The critical sound: the one an operator must recognise.
                RingFocus(
                  // The 40 px face is a circle.
                  radius: 20,
                  child: IconButton(
                    tooltip: 'Play sample',
                    style: RingFocus.style(),
                    icon: const Icon(Icons.volume_up_outlined, size: 20),
                    onPressed: () => ref
                        .read(alertSoundServiceProvider)
                        .play(critical: true),
                  ),
                ),
                AppSwitch(
                  value: _alerts.sound,
                  onChanged: (v) =>
                      setState(() => _alerts = _alerts.copyWith(sound: v)),
                ),
              ],
            ),
          ),
          SettingsRow(
            label: 'Play for',
            indented: true,
            enabled: _alerts.sound,
            control: _scopeButton(
              _alerts.soundFor,
              _alerts.sound,
              (v) => setState(() => _alerts = _alerts.copyWith(soundFor: v)),
            ),
          ),
          SettingsRow(
            label: 'OSC message',
            hint: '/pgrid/alert/<rule> to the OSC target',
            control: AppSwitch(
              value: _alerts.osc,
              onChanged: (v) =>
                  setState(() => _alerts = _alerts.copyWith(osc: v)),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _buildOsc(OscStatus status) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 20,
    children: [
      _ServiceCard(
        title: 'OSC server',
        running: status is OscListening,
        status: switch (status) {
          OscListening(:final port) => 'Listening on UDP $port',
          _ => 'Stopped',
        },
        // The switch that turned itself off says why.
        error: switch (status) {
          OscBindFailed(:final port) =>
            'Port $port is in use. Choose another port',
          _ => null,
        },
        value: _oscActive,
        onChanged: (value) => setState(() => _oscActive = value),
      ),
      SettingsGroup(
        title: 'Receive',
        dimmed: !_oscActive,
        children: [
          SettingsRow(
            label: 'Network interface',
            control: SettingsDropdown<String>(
              value: _selectedNetworkDevice,
              entries: [
                const SettingsDropdownEntry(
                  value: '',
                  label: 'Any interface',
                  detail: '0.0.0.0',
                  dividerAfter: true,
                ),
                ..._interfaceEntries,
              ],
              onSelected: (value) =>
                  setState(() => _selectedNetworkDevice = value),
            ),
          ),
          SettingsRow(
            label: 'Port',
            hint: 'UDP',
            controlWidth: 120,
            control: _numberField(_oscReceivePortController),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Status feedback',
        dimmed: !_oscActive,
        children: [
          SettingsRow(
            label: 'Target IP',
            control: SettingsValueField(
              controller: _oscSendIpController,
              numeric: false,
              width: 240,
            ),
          ),
          SettingsRow(
            label: 'Target port',
            controlWidth: 120,
            control: _numberField(_oscSendPortController),
          ),
        ],
      ),
    ],
  );

  Widget _buildWeb(bool running, AppSettings settings) {
    final ip = _webUrlIp;
    final clientKeys = [
      for (final c in ref.watch(webClientsProvider)) ValueKey(c.id),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        _ServiceCard(
          title: 'Web server',
          running: running,
          status: running ? 'Running' : 'Stopped',
          value: _webEnabled,
          onChanged: (value) => setState(() => _webEnabled = value),
        ),
        SettingsGroup(
          title: 'Server',
          dimmed: !_webEnabled,
          children: [
            SettingsRow(
              label: 'Address',
              control: SettingsDropdown<String>(
                value: ip,
                placeholder: 'No network',
                entries: _interfaceEntries,
                onSelected: (value) => setState(() => _webUrlIp = value),
              ),
            ),
            SettingsRow(
              label: 'Port',
              hint: 'HTTP',
              controlWidth: 120,
              control: SettingsValueField(
                controller: _webPortController,
                inputWidth: 44,
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (ip != null)
              SettingsRow(
                label: 'Link',
                controlWidth: 300,
                control: _LinkField(url: _webUrl(ip)),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Access',
          dimmed: !_webEnabled,
          children: [
            SettingsRow(
              label: 'Viewer PIN',
              hint: '4-8 digits',
              error: _webPinError,
              controlWidth: 132,
              control: _pinField(
                controller: _webPinController,
                error: _webPinError,
                clearError: () => _webPinError = null,
                isSet: settings.webViewerPinHash != null,
              ),
            ),
            SettingsRow(
              label: 'Allow control',
              controlWidth: 132,
              control: AppSwitch(
                value: _webAllowControl,
                onChanged: (value) => setState(() {
                  _webAllowControl = value;
                  _webOperatorPinError = null;
                }),
              ),
            ),
            SettingsRow(
              label: 'Operator PIN',
              hint: '4-8 digits',
              error: _webOperatorPinError,
              indented: true,
              enabled: _webAllowControl,
              controlWidth: 132,
              control: _pinField(
                controller: _webOperatorPinController,
                error: _webOperatorPinError,
                clearError: () => _webOperatorPinError = null,
                isSet: settings.webOperatorPinHash != null,
                enabled: _webAllowControl,
              ),
            ),
          ],
        ),
        const _PlainHttpNote(),
        // A client can leave while the focus is on its Sign out.
        FocusHold(
          change: running,
          radius: null,
          rows: clientKeys,
          child: FocusInSight(
            rows: clientKeys,
            child: SettingsGroup(
              title: 'Sessions',
              children: [
                SettingsRow(
                  label: 'Signed-in clients',
                  hint: 'Forces every browser to enter the PIN again',
                  // Just the button's width, so the hint keeps one line.
                  controlWidth: 140,
                  // A held key must not sign out who signs in after the press.
                  control: OncePerPress(
                    child: RingFocus(
                      // The theme's compact density takes 8 px off the 36: the
                      // face is 28 px.
                      radius: 14,
                      child: OutlinedButton(
                        style: RingFocus.style(
                          OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        onPressed: running
                            ? ref.read(webServerProvider.notifier).signOutAll
                            : null,
                        child: const Text('Sign out all'),
                      ),
                    ),
                  ),
                ),
                if (running) ..._clientRows(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _clientRows() {
    final clients = ref.watch(webClientsProvider);
    if (clients.isEmpty) {
      return const [
        SettingsRow(
          label: 'No clients signed in',
          leading: SizedBox(width: 16),
          controlWidth: 40,
          control: SizedBox.shrink(),
        ),
      ];
    }
    final notifier = ref.read(webServerProvider.notifier);
    return [
      for (final c in clients)
        SettingsRow(
          // The focus on Sign out stays with its client while others come and
          // go. Not the address: several clients can share one.
          key: ValueKey(c.id),
          label: c.ip,
          hint: _clientStatus(c),
          leading: _ClientDot(online: c.online),
          controlWidth: 40,
          control: OncePerPress(
            child: RingFocus(
              // The 34 x 32 px face is a pill.
              radius: 16,
              child: IconButton(
                icon: const Icon(Icons.logout, size: 18),
                tooltip: 'Sign out ${c.ip}',
                style: RingFocus.style(),
                visualDensity: VisualDensity.compact,
                onPressed: () => notifier.signOut(c.id),
              ),
            ),
          ),
        ),
    ];
  }

  static String _clientStatus(WebClient c) {
    final role = c.role == WebRole.operator ? 'Operator' : 'Viewer';
    if (c.online) {
      return c.pages == 1 ? '$role, page open' : '$role, ${c.pages} pages open';
    }
    String two(int n) => n.toString().padLeft(2, '0');
    final seen = '${two(c.lastSeen.hour)}:${two(c.lastSeen.minute)}';
    return '$role, page closed, last seen $seen';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(appSettingsProvider);
    final oscStatus = ref.watch(oscProvider);
    final webRunning = ref.watch(webServerProvider);
    final saveError = _saveError;

    Color? dotFor(_Section section) => switch (section) {
      _Section.general || _Section.confirmations => null,
      _Section.alerts => _alertsHaveError ? theme.colorScheme.error : null,
      _Section.osc => switch (oscStatus) {
        OscListening() => AppStatusColors.of(context).success,
        OscBindFailed() => theme.colorScheme.error,
        OscOff() => theme.colorScheme.outline,
      },
      _Section.web =>
        _webHasError
            ? theme.colorScheme.error
            : webRunning
            ? AppStatusColors.of(context).success
            : theme.colorScheme.outline,
    };

    return Dialog(
      clipBehavior: Clip.antiAlias,
      // Maximum size, not a fixed one: the smallest window (800×600) leaves
      // about 720×550 inside the Dialog insets.
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 560),
        // Tab goes title bar, sections, the page, footer: by position a
        // control below the fold of a tab that scrolls would come after
        // Cancel and Save.
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FocusTraversalOrder(
                order: NumericFocusOrder(0),
                child: DialogTitleBar(
                  icon: Icons.settings_outlined,
                  title: 'Preferences',
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FocusTraversalOrder(
                      order: const NumericFocusOrder(1),
                      child: FocusTraversalGroup(
                        child: Container(
                          width: 196,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            border: Border(
                              right: BorderSide(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                          ),
                          child: Column(
                            spacing: _NavItem.gap,
                            children: [
                              for (final section in _Section.values)
                                _NavItem(
                                  label: section.label,
                                  icon: section.icon,
                                  selected: section == _section,
                                  dotColor: dotFor(section),
                                  onTap: () =>
                                      setState(() => _section = section),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: FocusTraversalOrder(
                        order: const NumericFocusOrder(2),
                        child: FocusTraversalGroup(
                          child: DialogScrollBody(
                            // Each section opens scrolled to the top.
                            key: ValueKey(_section),
                            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                            // A control reached by Tab must not end under the
                            // fade at the foot of a tab that scrolls.
                            child: FocusClearOfFade(
                              // The top padding, the tab's heading and the
                              // gap under it: going up past this shows the
                              // heading whole.
                              snapToTop: 72,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 20,
                                children: [
                                  Text(
                                    _section.label,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  switch (_section) {
                                    _Section.general => _buildGeneral(),
                                    _Section.confirmations =>
                                      ConfirmationsSection(
                                        policy: _confirmations,
                                        onChanged: (policy) => setState(
                                          () => _confirmations = policy,
                                        ),
                                      ),
                                    _Section.alerts => _buildAlerts(),
                                    _Section.osc => _buildOsc(oscStatus),
                                    _Section.web => _buildWeb(
                                      webRunning,
                                      settings,
                                    ),
                                  },
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Footer
              const Divider(height: 1),
              FocusTraversalOrder(
                order: const NumericFocusOrder(3),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          saveError ?? '',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                      RingFocus(
                        radius: RingFocus.buttonRadius,
                        child: TextButton(
                          style: RingFocus.style(),
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      RingFocus(
                        radius: RingFocus.buttonRadius,
                        child: FilledButton(
                          style: RingFocus.style(),
                          onPressed: _save,
                          child: const Text('Save'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeverityIcon extends StatelessWidget {
  const _SeverityIcon(this.severity, {this.size = 16});

  final AlertSeverity severity;
  final double size;

  @override
  Widget build(BuildContext context) => severity == AlertSeverity.critical
      ? Icon(
          Icons.error,
          size: size,
          color: Theme.of(context).colorScheme.error,
        )
      : Icon(
          Icons.warning,
          size: size,
          color: AppStatusColors.of(context).warning,
        );
}

/// Green while the client has a page open, a ring while only its session
/// is left.
class _ClientDot extends StatelessWidget {
  const _ClientDot({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) {
    if (online) return StatusDot(color: AppStatusColors.of(context).success);
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
    );
  }
}

/// The Web Access link: read-only, so a quieter surface than the editable
/// fields, with the copy button inside.
class _LinkField extends StatelessWidget {
  const _LinkField({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 32,
      padding: const EdgeInsets.only(left: 10, right: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              url,
              maxLines: 1,
              style: AppText.of(context).mono,
            ),
          ),
          RingFocus(
            // The 28 px face is a circle.
            radius: 14,
            child: IconButton(
              tooltip: 'Copy',
              iconSize: 16,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              padding: EdgeInsets.zero,
              style: RingFocus.style(),
              icon: const Icon(Icons.copy),
              onPressed: () => Clipboard.setData(ClipboardData(text: url)),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.dotColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;

  /// Live state of the section's service; null for sections without one.
  final Color? dotColor;
  final VoidCallback onTap;

  /// The item is a stadium of this height (its 20 px icon and 7 px above and
  /// below): half of it is also its focus ring's radius.
  static const double height = 34;
  static const double radius = height / 2;

  /// Between two items: the ring's 4 px and 2 px of surface, so it clears the
  /// neighbours and the selected item's fill. The list's own padding is 2 px
  /// more at each end than the items' shorter height needs, so every label
  /// and icon sits where it did with 38 px items 2 px apart.
  static const double gap = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = selected
        ? theme.colorScheme.onSecondaryContainer
        : theme.colorScheme.onSurfaceVariant;
    const shape = StadiumBorder();
    return RingFocus(
      radius: radius,
      child: Material(
        color: selected
            ? theme.colorScheme.secondaryContainer
            : Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          // The ring is the focus look.
          focusColor: Colors.transparent,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                spacing: 12,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  if (dotColor case final color?) StatusDot(color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Master switch of a background service plus its actual state, which can
/// differ from the switch until Save applies it.
class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.title,
    required this.running,
    required this.status,
    required this.value,
    required this.onChanged,
    this.error,
  });

  final String title;
  final bool running;
  final String status;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Why the service isn't running (OSC's port in use), under the switch.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = this.error;
    return SettingsPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          _row(theme, AppStatusColors.of(context), error != null),
          if (error != null)
            Text(
              error,
              key: const ValueKey('service-error'),
              style: AppText.of(context).description
                  .copyWith(color: theme.colorScheme.error),
            ),
        ],
      ),
    );
  }

  Widget _row(ThemeData theme, AppStatusColors colors, bool failed) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              spacing: 6,
              children: [
                StatusDot(
                  color: running
                      ? colors.success
                      : failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.outline,
                ),
                Text(
                  status,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      AppSwitch(value: value, onChanged: onChanged),
    ],
  );
}

class _PlainHttpNote extends StatelessWidget {
  const _PlainHttpNote();

  @override
  Widget build(BuildContext context) {
    final status = AppStatusColors.of(context);
    final foreground = status.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: status.warningContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        spacing: 10,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: foreground),
          Expanded(
            child: Text(
              'Plain HTTP: PINs are sent unencrypted. '
              'Use on a trusted network only.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
