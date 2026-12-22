import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/osc_service.dart';
import '../../domain/alerts.dart';
import '../../domain/osc_status.dart';
import '../../domain/panel_osc.dart';
import '../../domain/panel_support.dart';
import '../../domain/projector_node.dart';
import '../../domain/log_event.dart';
import 'alert_counts_provider.dart';
import 'alerts_provider.dart';
import 'app_settings_provider.dart';
import 'command_panel_provider.dart';
import 'custom_commands_provider.dart';
import 'event_log_provider.dart';
import 'workspace_provider.dart';

part 'osc_provider.g.dart';

@Riverpod(keepAlive: true)
class OscNotifier extends _$OscNotifier {
  final OscService _service = OscService();

  @override
  OscStatus build() {
    ref.onDispose(() {
      _service.stop();
    });

    // Restore a persisted "OSC enabled" setting on launch. `_start()` is
    // fire-and-forget here (not awaited) — its state mutations all happen
    // after the socket bind's `await`, so they land safely after this
    // synchronous build() phase, same pattern as WorkspaceNotifier.build()
    // calling _startPolling().
    if (ref.read(appSettingsProvider).oscActive) {
      _start();
    }

    // Acknowledging changes the counts without touching the workspace, so
    // the workspace's onStateChanged alone would miss it.
    ref.listen(alertCountsProvider, (_, _) => _service.sendStatusIfActive());
    final alertEvents = ref
        .read(alertsProvider.notifier)
        .events
        .listen(_sendAlert);
    ref.onDispose(alertEvents.cancel);

    return const OscOff(); // real state syncs shortly after via _start()
  }

  /// One message per alert change, never repeated while nothing changes;
  /// dropped by the service while OSC is stopped.
  void _sendAlert(AlertEvent e) {
    if (!ref.read(appSettingsProvider).alerts.osc) return;
    final a = e.alert;
    if (e.change == AlertChange.acknowledged) {
      _service.sendMessage('/pgrid/alert/acknowledged', [
        e.projector,
        a.rule.slug,
      ]);
      return;
    }
    // A recovered alert already said 0 when its condition ended; its later
    // clear (on acknowledge) would only repeat it.
    if (e.change == AlertChange.cleared && a.recovered) return;
    _service.sendMessage('/pgrid/alert/${a.rule.slug}', [
      e.projector,
      e.ip,
      if (e.change == AlertChange.raised) 1 else 0,
      a.severity.name,
      a.displayValue,
    ]);
  }

  /// The projectors an OSC address names, the same for commands and Lens
  /// lock: every projector, or one group's.
  List<String> _targetIds({String? groupId, required bool all}) => [
    for (final n in ref.read(workspaceProvider))
      if (all || n.groupId == groupId) n.id,
  ];

  static CommandSource _source(String? sender) =>
      sender == null ? CommandSource.osc : CommandSource.oscFrom(sender);

  /// Logs [message] (the address, with its argument where one was used; the
  /// row shows it in mono with who sent it) and sends [command].
  Future<void> _send(
    String command, {
    required String message,
    String? groupId,
    required bool all,
    String? sender,
    bool Function(String model)? takes,
  }) async {
    final wsNotifier = ref.read(workspaceProvider.notifier);
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: LogSeverity.info,
            type: LogEventType.osc,
            message: message,
            command: command,
            oscSender: sender,
          ),
        );
    await wsNotifier.sendCommandToNodes(
      _targetIds(groupId: groupId, all: all),
      command,
      source: _source(sender),
      takes: takes,
    );
  }

  void _wireCallbacks() {
    _service.onCommand =
        ({
          required String ntcontrolCmd,
          String? groupId,
          bool all = false,
          required String address,
          String? sender,
        }) => _send(
          ntcontrolCmd,
          message: address,
          groupId: groupId,
          all: all,
          sender: sender,
        );

    _service.onPanelCommand =
        (
          OscPanelCall call, {
          String? groupId,
          bool all = false,
          required String address,
          String? sender,
        }) => _send(
          call.ntcontrolCmd,
          message: call.argument == null
              ? address
              : '$address ${call.argument}',
          groupId: groupId,
          all: all,
          sender: sender,
          takes: call.takes,
        );

    _service.resolvePanelItem = (path, arguments) {
      final request = resolvePanelOsc(
        ref.read(commandPanelProvider),
        path,
        arguments,
      );
      if (request == null) return null;
      final send = request.send;
      // Only Library items have a `panel/` address.
      final entry = send.entry!;
      return OscPanelCall(
        ntcontrolCmd: send.command,
        itemId: request.itemId,
        entryId: entry.id,
        argument: request.argument,
        keepNewest: request.keepNewest,
        // As a click on the panel: a model that does not take it is skipped.
        takes: (model) => projectorTakes(entry, model, send.option),
      );
    };

    _service.projectGeneration = () =>
        ref.read(workspaceProvider.notifier).projectGeneration();

    _service.onLensLock =
        ({
          required bool locked,
          String? groupId,
          bool all = false,
          required String address,
          String? sender,
        }) {
          ref
              .read(eventLogProvider.notifier)
              .log(
                LogEvent(
                  severity: LogSeverity.info,
                  type: LogEventType.osc,
                  message: address,
                  oscSender: sender,
                ),
              );
          ref
              .read(workspaceProvider.notifier)
              .setLensLocked(
                _targetIds(groupId: groupId, all: all),
                locked,
                source: _source(sender),
              );
        };

    _service.onUnreadablePacket = (sender, reason) {
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: LogSeverity.warning,
              type: LogEventType.osc,
              message: 'OSC packet could not be read: $reason',
              oscSender: sender,
            ),
          );
    };

    _service.getStatus = () {
      final nodes = ref.read(workspaceProvider);
      final online = nodes
          .where(
            (n) =>
                n.connectionStatus == ConnectionStatus.connected ||
                n.connectionStatus == ConnectionStatus.unprotected,
          )
          .length;
      final offline = nodes
          .where((n) => n.connectionStatus == ConnectionStatus.offline)
          .length;
      // Unacknowledged alerts, not projectors: /pgrid/status/warning used to
      // count projectors with errors, which are critical alerts now.
      final alerts = ref.read(alertCountsProvider);
      return (
        online: online,
        offline: offline,
        critical: alerts.critical,
        warning: alerts.warning,
      );
    };

    _service.resolveGroupId = (String oscAddress) {
      final groups = ref.read(workspaceProvider.notifier).groups;
      for (final g in groups) {
        if (g.oscAddress == oscAddress) return g.id;
      }
      return null;
    };

    _service.resolveCustomCommand = (String slug) =>
        ref.read(customCommandsProvider.notifier).resolveBySlug(slug);
  }

  Future<void> start() {
    // A new attempt (often on another port) must not show the old failure
    // while its bind is pending.
    if (state is OscBindFailed) state = const OscOff();
    return _start();
  }

  Future<void> _start() async {
    final settings = ref.read(appSettingsProvider);
    _wireCallbacks();
    final current = await _service.start(
      networkDevice: settings.oscNetworkDevice,
      receivePort: settings.oscReceivePort,
      sendIp: settings.oscSendIp,
      sendPort: settings.oscSendPort,
    );
    // A newer start or stop owns the state now (disposal stops the service
    // too, which lands here as the same false; the check is for the rest).
    if (!current || !ref.mounted) return;
    // Only an explicit bind result sets the failure, so "on in the settings
    // but not listening yet" (launch, restart) never reads as port busy.
    state = _service.isActive
        ? OscListening(_service.boundPort!)
        : OscBindFailed(settings.oscReceivePort);
    // Persist what actually happened, not the request. A failed bind (receive
    // port in use, bad network device) leaves the service inactive; recording
    // it as enabled would show the Preferences switch on with nothing
    // listening and re-attempt the same doomed bind on every launch. The
    // failure itself stays in [state] for this session.
    ref.read(appSettingsProvider.notifier).setOscActive(_service.isActive);
    if (!_service.isActive) {
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: LogSeverity.error,
              type: LogEventType.osc,
              message:
                  'OSC failed to start: could not bind receive port '
                  '${settings.oscReceivePort}',
            ),
          );
    }

    // Push status on every state change
    ref.read(workspaceProvider.notifier).onStateChanged = () {
      _service.sendStatusIfActive();
    };
  }

  Future<void> stop() async {
    await _service.stop();
    if (!ref.mounted) return;
    state = const OscOff();
    ref.read(appSettingsProvider.notifier).setOscActive(false);
    ref.read(workspaceProvider.notifier).onStateChanged = null;
  }

  Future<void> toggle() async {
    if (state is OscListening) {
      await stop();
    } else {
      await start();
    }
  }

  /// Rebinds the socket with the current settings — used when the receive
  /// port, network device, or send IP/port changes while OSC stays enabled,
  /// since neither is picked up by an already-bound socket on its own.
  Future<void> restart() async {
    await stop();
    if (!ref.mounted) return;
    await start();
  }

  /// Call after polling to broadcast status.
  void sendStatusIfActive() {
    _service.sendStatusIfActive();
  }
}
