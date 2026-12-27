import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shelf/shelf.dart';

import '../../../../core/services/remote_preview_service.dart';
import '../../../../core/services/web_api.dart';
import '../../../../core/services/web_auth.dart';
import '../../../../core/services/web_event_hub.dart';
import '../../../../core/services/web_server_service.dart';
import '../../../../core/services/web_static_handler.dart';
import '../../domain/log_event.dart';
import '../../domain/panel_send.dart';
import '../../domain/panel_support.dart';
import '../../domain/projector_node.dart';
import '../../domain/web_actions.dart';
import '../../domain/web_alignment.dart';
import '../../domain/web_api_dto.dart';
import '../../domain/web_clients.dart';
import '../../domain/web_panel_dto.dart';
import '../../domain/web_panel_values.dart';
import '../../domain/web_sent_numbers.dart';
import 'alerts_provider.dart';
import 'alignment_provider.dart';
import 'app_settings_provider.dart';
import 'command_panel_provider.dart';
import 'event_log_provider.dart';
import 'monitoring_status_provider.dart';
import 'monitoring_view_provider.dart';
import 'poll_status_provider.dart';
import 'pre_show_provider.dart';
import 'project_provider.dart';
import 'remote_preview_provider.dart';
import 'web_clients_provider.dart';
import 'web_panel_watches.dart';
import 'web_preview_feeds.dart';
import 'workspace_provider.dart';

part 'web_server_provider.g.dart';

/// Web Access server lifecycle; state = whether it's listening. Also the
/// [WebApiSource] the routes read from, so the API reports exactly what the
/// app's providers hold.
@Riverpod(keepAlive: true)
class WebServerNotifier extends _$WebServerNotifier implements WebApiSource {
  final WebServerService _service = WebServerService();
  late final WebAuth _auth = WebAuth(
    onLockout: (ip, lockout) => _log(
      LogSeverity.warning,
      '$ip locked out for ${lockout.inSeconds} s after wrong PINs',
    ),
    onChange: () {
      _endLockedWatches();
      _publishClients();
    },
  );
  late final WebEventHub _hub = WebEventHub(
    onHeartbeat: (token) => _auth.touch(token) != null,
    onChange: _publishClients,
    onEnd: (stream) => _watches.end(stream),
  );
  late final WebPanelWatches _watches = WebPanelWatches(
    ref,
    send: _hub.sendToStream,
  );
  var _disposed = false;
  late final WebPreviewFeeds _previews = WebPreviewFeeds(
    ref,
    onHeartbeat: (token) => _auth.touch(token) != null,
  );

  /// The pages' event stream, for tests to listen to.
  @visibleForTesting
  WebEventHub get hub => _hub;

  /// The sessions, for tests to sign in without a server.
  @visibleForTesting
  WebAuth get auth => _auth;

  /// What the connected pages were last sent, to push only the changes.
  List<Json> _sentProjectors = const [];
  List<Json> _sentGroups = const [];

  /// The panel as the pages last learnt it changed: a projector added, removed
  /// or renamed changes its series without touching the panel.
  Json _sentPanel = const {};

  final _sentNumbers = WebSentNumbers();

  /// The project generation the pages were last told.
  int? _sentGeneration;
  var _projectQueued = false;

  @override
  bool build() {
    final commands = ref
        .read(workspaceProvider.notifier)
        .commandsSent
        .listen(_onCommandSent);
    ref.onDispose(() {
      _disposed = true;
      commands.cancel();
      _hub.closeAll();
      _previews.closeAll();
      _service.stop();
    });
    ref.listen(workspaceProvider, (_, nodes) {
      // The same file opened again, or New over an unsaved project, replaces
      // the nodes and leaves the file path as it was.
      if (_generation != _sentGeneration) _queueProject();
      _pushGroups();
      _pushPanelSeries();
      _previews.refresh();
    });
    // Every edit, and a dropdown pick the app remembers.
    ref.listen(commandPanelProvider, (_, _) {
      _pushPanel();
      _watches.onPanelChanged();
    });
    // Projectors go out from here, not from the workspace listener: that one
    // can run before this provider sees the change, so a just-added node
    // would have no status yet. It rebuilds on every workspace change, and
    // on alerts without a poll.
    ref.listen(monitoringStatusProvider, (_, _) => _pushProjectors());
    // Raised, cleared or acknowledged (in the app or on any page).
    ref.listen(alertsProvider, (_, _) {
      if (_hub.clientCount == 0) return;
      _hub.broadcast((name: WebEvents.alerts, data: alerts()));
    });
    // Entering or leaving from the app or any page shows on every page.
    ref.listen(
      alignmentProvider,
      (_, _) => _hub.broadcast((name: WebEvents.alignment, data: alignment())),
    );
    // Only what the page reads: a change to the desktop column or any other
    // setting sends nothing.
    ref.listen(appSettingsProvider.select((s) => s.confirmations), (
      prev,
      next,
    ) {
      if (prev != null &&
          sameConfirmationsJson(
            confirmationsJson(prev),
            confirmationsJson(next),
          )) {
        return;
      }
      _hub.broadcast((
        name: WebEvents.confirmations,
        data: confirmationsJson(next),
      ));
    });
    ref.listen(
      projectStateProvider.select((s) => s.currentFilePath),
      (_, _) => _queueProject(),
    );
    // Fire-and-forget like OscNotifier.build(): every state write in start()
    // happens after an await, so none lands inside this build.
    if (ref.read(appSettingsProvider).webEnabled) start();
    return false;
  }

  Future<void> start() async {
    final port = ref.read(appSettingsProvider).webPort;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    // Disposal stopped the service already; starting it now would leave a
    // server listening for nobody.
    if (!ref.mounted) return;
    final assets = manifest
        .listAssets()
        .where((k) => k.startsWith('$webAssetRoot/'))
        .toSet();
    final api = WebApi(auth: _auth, hub: _hub, source: this).handler;
    final static = webStaticHandler(rootBundle, assets);
    final ok = await _service.start(
      port: port,
      handler: (Request r) =>
          r.url.path.startsWith('api/') ? api(r) : static(r),
    );
    if (!ref.mounted) {
      // Disposed while binding: onDispose's stop() ran before the server
      // existed, so this one is still ours to close.
      await _service.stop();
      return;
    }
    state = ok;
    // Persist the outcome, not the request — same reasoning as OSC: a failed
    // bind must not leave the switch on and retry the same port every launch.
    ref.read(appSettingsProvider.notifier).setWebEnabled(ok);
    _log(
      ok ? LogSeverity.info : LogSeverity.error,
      ok
          ? 'Web access on, port $port'
          : 'Web access failed to start: could not bind port $port',
    );
  }

  Future<void> stop() async {
    final wasActive = _service.isActive;
    _endAllSessions();
    await _service.stop();
    if (!ref.mounted) return;
    state = false;
    ref.read(appSettingsProvider.notifier).setWebEnabled(false);
    if (wasActive) _log(LogSeverity.info, 'Web access off');
  }

  Future<void> restart() async {
    _endAllSessions();
    await _service.stop();
    if (!ref.mounted) return;
    await start();
  }

  /// Stores [pin] (hashed) as the Viewer PIN; every session ends, since
  /// changing a PIN is how an operator locks people out.
  void setViewerPin(String pin) {
    ref.read(appSettingsProvider.notifier).setWebViewerPinHash(hashPin(pin));
    signOutAll();
  }

  /// Stores [pin] (hashed) as the Operator PIN; every session ends, as for
  /// the Viewer PIN.
  void setOperatorPin(String pin) {
    ref.read(appSettingsProvider.notifier).setWebOperatorPinHash(hashPin(pin));
    signOutAll();
  }

  /// *Allow control*. Turning it off drops every operator to viewer; either
  /// way each open page learns whether *Unlock control* is available.
  void setAllowControl(bool allow) {
    ref.read(appSettingsProvider.notifier).setWebAllowControl(allow);
    if (!allow) _auth.demoteOperators();
    for (final s in _auth.sessions) {
      _hub.sendTo(s.token, (
        name: accessEvent,
        data: accessJson(s.role, controlAllowed: allow),
      ));
    }
    _log(LogSeverity.info, 'Control ${allow ? 'allowed' : 'off'}');
  }

  void signOutAll() {
    final hadClients = _auth.sessions.isNotEmpty;
    _endAllSessions();
    if (hadClients) _log(LogSeverity.info, 'All clients signed out');
  }

  /// Signs one client out from Preferences: its pages go back to the PIN.
  void signOut(String token) {
    final session = _auth.sessions.where((s) => s.token == token).firstOrNull;
    // The list in Preferences can be a moment behind an idle expiry.
    if (session == null) return;
    _auth.logout(token);
    _hub.close(
      token,
      last: (name: WebEvents.signedOut, data: const <String, Object?>{}),
    );
    _log(LogSeverity.info, '${session.ip} signed out from the app');
  }

  /// A session that was signed out or may no longer control has no values.
  void _endLockedWatches() => _watches.keepOnly({
    for (final s in _auth.sessions)
      if (s.role == WebRole.operator) s.token,
  });

  void _publishClients() {
    // Ending every stream on dispose lands here, when no provider may change.
    if (_disposed) return;
    ref
        .read(webClientsProvider.notifier)
        .set(webClients(_auth.sessions, _hub.pagesOf));
  }

  void _endAllSessions() {
    _auth.revokeAll();
    _hub.closeAll(
      last: (name: WebEvents.signedOut, data: const <String, Object?>{}),
    );
    _previews.closeAll();
  }

  int get _generation =>
      ref.read(workspaceProvider.notifier).projectGeneration();

  // Opening replaces the nodes first and sets the file path after: deferred,
  // so that is one event, with the new name and the new generation.
  void _queueProject() {
    if (_hub.clientCount == 0 || _projectQueued) return;
    _projectQueued = true;
    scheduleMicrotask(() {
      _projectQueued = false;
      if (_disposed) return;
      final generation = _sentGeneration = _generation;
      _hub.broadcast((
        name: WebEvents.project,
        data: projectJson(name: projectName, generation: generation),
      ));
    });
  }

  // With no page connected there's nobody to diff for; the next page gets a
  // full snapshot on connect.
  void _pushProjectors() {
    if (_hub.clientCount == 0) return;
    final projectors = this.projectors();
    projectorEvents(_sentProjectors, projectors).forEach(_hub.broadcast);
    _sentProjectors = projectors;
  }

  void _pushGroups() {
    if (_hub.clientCount == 0) return;
    final groups = this.groups();
    if (!sameGroupsJson(_sentGroups, groups)) {
      _hub.broadcast((name: WebEvents.groups, data: groups));
      _sentGroups = groups;
    }
  }

  // Every command of every source lands here, a fader's included. It is counted
  // always, and told only to the pages that may read the panel.
  void _onCommandSent(({String nodeId, String cmd}) sent) {
    final panel = ref.read(commandPanelProvider);
    for (final number in atOnceNumbers(panel, sent.cmd)) {
      final data = _sentNumbers.took(sent.nodeId, number);
      if (_hub.clientCount == 0) continue;
      for (final s in _auth.sessions) {
        if (s.role != WebRole.operator) continue;
        _hub.sendTo(s.token, (name: WebEvents.panelSent, data: data));
      }
    }
  }

  void _pushPanel() {
    if (_hub.clientCount == 0) return;
    _sentPanel = panel();
    _hub.broadcast((name: WebEvents.panel, data: const <String, Object?>{}));
  }

  // The panel itself is unchanged, so only a changed series of a projector (one
  // added, removed or of another model) is worth a refetch; every poll tick
  // lands here.
  void _pushPanelSeries() {
    if (_hub.clientCount == 0) return;
    final next = panel();
    if (samePanelJson(_sentPanel, next)) return;
    _sentPanel = next;
    _hub.broadcast((name: WebEvents.panel, data: const <String, Object?>{}));
  }

  // ── WebApiSource ─────────────────────────────────────────────────────────

  @override
  String get projectName =>
      webProjectName(ref.read(projectStateProvider).currentFilePath);

  @override
  String get viewerPinHash => ref.read(appSettingsProvider).webViewerPinHash!;

  @override
  String? get operatorPinHash {
    final s = ref.read(appSettingsProvider);
    return s.webAllowControl ? s.webOperatorPinHash : null;
  }

  @override
  Json config(WebRole role) {
    final s = ref.read(appSettingsProvider);
    // The app's own Monitoring layout seeds a browser's first visit.
    final view = ref.read(monitoringViewProvider);
    return configJson(
      projectName: projectName,
      role: role,
      layout: (
        columns: view.columns,
        widths: view.columnWidths,
        sortColumn: view.sortColumnId,
        sortAscending: view.sortAscending,
        density: s.monitoringDensity.name,
        fitToWidth: s.monitoringFitToWidth,
        groupBy: view.groupByGroup,
      ),
      intakeThreshold: s.alerts.intake,
      exhaustThreshold: s.alerts.exhaust,
      confirmations: s.confirmations,
    );
  }

  @override
  List<Json> projectors() => projectorsJson(
    ref.read(workspaceProvider),
    ref.read(monitoringStatusProvider),
  );

  @override
  List<Json> groups() =>
      groupsJson(ref.read(workspaceProvider.notifier).groups);

  @override
  List<WebEvent> snapshotEvents() {
    _sentProjectors = projectors();
    _sentGroups = groups();
    _sentPanel = panel();
    return [
      (
        name: WebEvents.snapshot,
        data: snapshotJson(
          projectName: projectName,
          generation: _sentGeneration = _generation,
          projectors: _sentProjectors,
          groups: _sentGroups,
        ),
      ),
      (name: WebEvents.alignment, data: alignment()),
      (name: WebEvents.alerts, data: alerts()),
      // A page that was away while the policy changed is current again as
      // soon as it reconnects.
      (
        name: WebEvents.confirmations,
        data: confirmationsJson(ref.read(appSettingsProvider).confirmations),
      ),
      // Same for the panel: a page that was away fetches it again.
      (name: WebEvents.panel, data: const <String, Object?>{}),
    ];
  }

  @override
  Json panel() => panelJson(ref.read(commandPanelProvider), [
    for (final n in ref.read(workspaceProvider)) (id: n.id, model: n.name),
  ]);

  @override
  Duration get panelValuesLease => WebPanelWatches.lease;

  @override
  Json? panelValues(Object? body, WebSession session) {
    final ask = parsePanelAsk(body);
    if (ask == null) return null;
    // The session can be locked while the body comes in, and a tab whose
    // stream has ended would be read for until its request runs out.
    if (session.role != WebRole.operator ||
        !_hub.isOpen(session.token, ask.stream)) {
      throw const WebConflict();
    }
    return _watches.take(session.token, ask);
  }

  @override
  Json alerts() => alertsJson(
    now: DateTime.now(),
    alerts: ref.read(alertsProvider).values,
    nodes: {for (final n in ref.read(workspaceProvider)) n.id: n},
  );

  @override
  Future<Json?> acknowledgeAlerts(Object? body, WebSession session) async {
    final test = parseAlertAcknowledge(body);
    if (test == null) return null;
    final count = ref
        .read(alertsProvider.notifier)
        .acknowledgeWhere(
          test,
          source: CommandSource.web(
            ip: session.ip,
            role: session.role.name,
          ).webText,
        );
    return {'acknowledged': count};
  }

  @override
  Future<Json> refresh(WebSession session) async {
    // A cycle already running answers this request too: wait for it instead
    // of being refused, so the page's spinner stops once the data is fresh.
    if (ref.read(pollStatusProvider).isPolling) {
      await _pollFinished();
      return {'polled': false};
    }
    _log(LogSeverity.info, '${_who(session)}: Refresh status');
    await ref.read(workspaceProvider.notifier).refreshAll();
    return {'polled': true};
  }

  Future<void> _pollFinished() {
    final done = Completer<void>();
    late final ProviderSubscription<bool> sub;
    sub = ref.listen(pollStatusProvider.select((s) => s.isPolling), (
      _,
      polling,
    ) {
      if (polling) return;
      sub.close();
      done.complete();
    });
    return done.future;
  }

  @override
  Json alignment() {
    final s = ref.read(alignmentProvider);
    return alignmentJson(
      active: s.active,
      busy: s.busy,
      focusedId: s.active ? s.focusedId : null,
      roles: s.roles,
      preset: s.preset,
      focusedPattern: s.focusedPattern,
      othersPattern: s.othersPattern,
      showNeighbours: s.showNeighbours,
      includeDiagonals: s.includeDiagonals,
      showAll: s.showAll,
      stepOrder: s.stepOrder,
    );
  }

  @override
  Future<Json?> alignmentOp(String op, Object? body, WebSession session) async {
    final notifier = ref.read(alignmentProvider.notifier);
    final parsed = parseWebAlignmentOp(
      op,
      body,
      preset: ref.read(alignmentProvider).preset,
    );
    if (parsed == null) return null;
    final source = _who(session);
    switch (parsed) {
      case WebAlignmentEnter(:final selection):
        _log(LogSeverity.info, '$source: Alignment mode');
        await notifier.enter(selection: selection);
      case WebAlignmentSimple(:final command):
        switch (command) {
          case WebAlignmentCommand.exit:
            _log(LogSeverity.info, '$source: Alignment mode exit');
            await notifier.exit();
          case WebAlignmentCommand.next:
            notifier.next();
          case WebAlignmentCommand.prev:
            notifier.previous();
          case WebAlignmentCommand.neighbours:
            notifier.toggleNeighbours();
          case WebAlignmentCommand.diagonals:
            notifier.toggleDiagonals();
          case WebAlignmentCommand.showAll:
            notifier.toggleShowAll();
        }
      case WebAlignmentFocus(:final id):
        notifier.focus(id);
      case WebAlignmentPreset(:final preset):
        notifier.setPreset(preset);
      case WebAlignmentFocusedPattern(:final code):
        notifier.setFocusedPattern(code);
      case WebAlignmentOthersPattern(:final code):
        notifier.setOthersPattern(code);
      case WebAlignmentStepOrder(:final order):
        notifier.setStepOrder(order);
    }
    if (!ref.mounted) return null;
    return alignment();
  }

  @override
  Stream<List<int>>? preview(String id, WebSession session) =>
      _previews.subscribe(session.token, id);

  @override
  bool previewRetry(String id) {
    final node = _node(id);
    if (node == null || !_previews.isOpen(id)) return false;
    // The per-projector preview instances live only while a dialog or page
    // has the preview open (checked above), so they stay auto-dispose.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    ref.read(remotePreviewProvider(node.ipAddress).notifier).retry();
    return true;
  }

  @override
  Future<Json?> previewPreShow(
    String id,
    Object? body,
    WebSession session,
  ) async {
    final on = body is Map && body.length == 1 ? body['on'] : null;
    final node = _node(id);
    if (on is! bool || node == null || !_previews.isOpen(id)) return null;
    // As in the app's dialog: Standby with the feed up, or the command is
    // silently dropped and never confirmed.
    // Auto-dispose on purpose, see previewRetry.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final feed = ref.read(remotePreviewProvider(node.ipAddress));
    final live = feed is RemotePreviewFrame || feed is RemotePreviewNotice;
    if (node.powerStatus != PowerStatus.standby || !live) return null;
    _log(
      LogSeverity.info,
      '${_who(session)}: Pre-show ${on ? 'on' : 'off'} for ${node.ipAddress}',
    );
    // Auto-dispose on purpose, see previewRetry.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    unawaited(ref.read(preShowProvider(id).notifier).set(on));
    return {'on': on};
  }

  ProjectorNode? _node(String id) =>
      ref.read(workspaceProvider).where((n) => n.id == id).firstOrNull;

  @override
  void signedIn(WebSession session) =>
      _log(LogSeverity.info, '${_who(session)} signed in');

  /// Projectors with a lens step from the web still in flight.
  final Set<String> _lensBusy = {};

  /// The same for the Step items of the panel: (projector, item).
  final Set<(String, String)> _stepBusy = {};

  @override
  Future<Json?> dispatch(Object? body, WebSession session) async {
    final request = parseWebActionRequest(body);
    if (request == null) return null;
    final nodes = ref.read(workspaceProvider);
    var ids = switch (request.targets) {
      WebTargetIds(:final ids) => ids,
      WebTargetGroup(:final groupId) => [
        for (final n in nodes)
          if (n.groupId == groupId) n.id,
      ],
      WebTargetAll() => [for (final n in nodes) n.id],
    };
    final source = CommandSource.web(ip: session.ip, role: session.role.name);
    final action = request.action;
    switch (action) {
      case WebPanelAction(
        :final item,
        :final option,
        :final value,
        :final step,
      ):
        final resolved = resolvePanelSend(
          ref.read(commandPanelProvider),
          item,
          option,
          value: value,
          step: step,
        );
        switch (resolved) {
          case PanelSendMalformed():
            return null;
          case PanelSendStale():
            throw const WebConflict();
          case PanelSendResolved(
            :final command,
            :final label,
            :final entry,
            :final option,
          ):
            // A step is dropped while the last one of this item is still
            // going, per projector, as a lens step is.
            if (step != null) {
              ids = ids.where((id) => !_stepBusy.contains((id, item))).toList();
            }
            final busy = [
              if (step != null)
                for (final id in ids) (id, item),
            ];
            _stepBusy.addAll(busy);
            try {
              // The same funnel as every other action, so a lens memory load
              // skips a locked lens like the lens buttons do, and a projector
              // that does not take the item is skipped as on the desktop.
              final result = await ref
                  .read(workspaceProvider.notifier)
                  .sendCommandToNodes(
                    ids,
                    command,
                    source: source,
                    takes: entry == null
                        ? null
                        : (model) => projectorTakes(entry, model, option),
                    named: request.named,
                  );
              // `commandsSent` hands over one command per microtask; a timer
              // runs once all of them are counted and on their way.
              await Future<void>.delayed(Duration.zero);
              return panelDispatchResultJson(
                result,
                item: item,
                label: label,
                seq: _sentNumbers.count,
              );
            } finally {
              _stepBusy.removeAll(busy);
            }
        }
      case WebLensLockAction(:final locked):
        final known = {for (final n in nodes) n.id};
        final targets = ids.where(known.contains).toList();
        ref
            .read(workspaceProvider.notifier)
            .setLensLocked(targets, locked, source: source);
        return lensLockResultJson(locked: locked, count: targets.length);
      case WebCommandAction(:final command, :final isLensStep):
        // Same rule as the control bar's _throttledSend (drop a step while
        // the last one is still going), but per projector, so a laggy phone
        // repeating a held button can't queue up a burst.
        if (isLensStep) {
          ids = ids.where((id) => !_lensBusy.contains(id)).toList();
          _lensBusy.addAll(ids);
        }
        try {
          final result = await ref
              .read(workspaceProvider.notifier)
              .sendCommandToNodes(
                ids,
                command,
                source: source,
                named: request.named,
              );
          return dispatchResultJson(result);
        } finally {
          if (isLensStep) _lensBusy.removeAll(ids);
        }
    }
  }

  @override
  void roleChanged(WebSession session) => _log(
    LogSeverity.info,
    '${session.ip} '
    '${session.role == WebRole.operator ? 'control unlocked' : 'locked'}',
  );

  /// The client in a log line, under the Web source: `10.0.0.5 (operator)`.
  static String _who(WebSession session) =>
      '${session.ip} (${session.role.name})';

  void _log(LogSeverity severity, String message) => ref
      .read(eventLogProvider.notifier)
      .log(
        LogEvent(severity: severity, type: LogEventType.web, message: message),
      );
}
