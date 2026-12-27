/// JSON shapes of the Web UI API's data (session/login/error shapes live in
/// `web_api.dart`). `web_ui/api/openapi.yaml` is the contract;
/// `test/unit/web_api_dto_test.dart` writes these into golden fixtures that
/// the web tests validate against it, so a field renamed on one side only
/// fails CI.
library;

import 'dart:convert';

import '../../../core/services/remote_preview_service.dart';
import '../../../core/services/web_api.dart' show Json;
import '../../../core/services/web_auth.dart';
import '../../../core/services/web_event_hub.dart';
import '../../../core/theme/status_thresholds.dart';
import 'alert_rule.dart';
import 'alerts.dart';
import 'alignment.dart';
import 'card_layout.dart';
import 'confirmation_policy.dart';
import 'control_options.dart';
import 'dispatch_result.dart';
import 'log_event.dart';
import 'monitoring_status.dart';
import 'monitoring_table_columns.dart';
import 'pre_show.dart';
import 'projector_errors.dart';
import 'projector_group.dart';
import 'projector_node.dart';
import 'test_patterns.dart';

/// SSE event names (`/api/events`).
abstract final class WebEvents {
  static const snapshot = 'snapshot';
  static const projectors = 'projectors';
  static const projector = 'projector';
  static const groups = 'groups';
  static const project = 'project';
  static const alignment = 'alignment';
  static const alerts = 'alerts';
  static const confirmations = 'confirmations';

  /// The panel changed: no data, the page fetches `GET /api/panel` again
  /// (a viewer's page gets the event too and has nothing to fetch).
  static const panel = 'panel';

  /// What the projector one tab looks at has now; sent to that tab only.
  static const panelValues = 'panelValues';

  /// A projector took a number of an item that sends at once, from whatever
  /// source; operators' pages only.
  static const panelSent = 'panelSent';
  static const signedOut = 'signedOut';
}

/// The Monitoring layout the app currently uses; seeds a browser's table on
/// its first visit.
typedef WebTableLayout = ({
  List<String> columns,
  Map<String, double> widths,
  String sortColumn,
  bool sortAscending,
  String density,
  bool fitToWidth,
  bool groupBy,
});

/// Project file name without folder or `.pgrid`; "New Project" when unsaved,
/// like the window title.
String webProjectName(String? filePath) {
  if (filePath == null) return 'New Project';
  final name = filePath.split(RegExp(r'[/\\]')).last;
  return name.toLowerCase().endsWith('.pgrid')
      ? name.substring(0, name.length - '.pgrid'.length)
      : name;
}

/// What the Monitoring view says about a projector, computed by the app so
/// the page's row stripes, quick filters, *Needs attention* and group
/// summaries can't drift from it.
Json monitoringStatusJson(MonitoringStatus s) => {
  'level': s.level.name,
  'online': s.online,
  'standby': s.standby,
  'intake': s.intake?.name,
  'exhaust': s.exhaust?.name,
  'problems': [
    for (final p in s.problems)
      {
        'level': p.level.name,
        'kind': p.kind.name,
        'badge': p.badge,
        'title': p.title,
        'value': p.value,
        'flag': p.flag,
        'since': p.since?.toUtc().toIso8601String(),
      },
  ],
};

/// Everything the page shows; never the NTCONTROL login or password.
Json projectorJson(ProjectorNode n, MonitoringStatus status) => {
  'id': n.id,
  'name': n.name,
  'ip': n.ipAddress,
  'groupId': n.groupId,
  'x': n.x,
  'y': n.y,
  'connection': n.connectionStatus.name,
  'power': n.powerStatus.name,
  'shutter': n.shutterStatus.name,
  'serial': n.serialNumber,
  'input': n.input,
  'signal': n.signal,
  'testPattern': n.testPattern,
  'runtime': n.runtime,
  'lightRuntime': n.lightRuntime,
  'intakeTemp': n.intakeTemp,
  'exhaustTemp': n.exhaustTemp,
  'acVoltage': n.acVoltage,
  'errors': n.errors,
  // Decoded here, so the page names and colours codes by the app's table.
  'errorItems': [
    for (final e in decodeProjectorErrors(n.errors))
      {'code': e.id, 'name': e.name, 'severity': e.severity.name},
  ],
  // Set only while offline, for *RQ25K, last seen 16:41*.
  'lastSeen': n.lastSeen?.toUtc().toIso8601String(),
  'lensLocked': n.lensLocked,
  'status': monitoringStatusJson(status),
};

/// An alert's id on the API: stable while the alert lasts, unique in the
/// list.
String webAlertId(AlertKey k) => '${k.nodeId}|${k.rule.slug}|${k.item}';

/// [projector] is null once the projector was deleted; its alert clears on
/// the next reconcile anyway.
Json alertJson(ActiveAlert a, ProjectorNode? projector) => {
  'id': webAlertId(a.key),
  'projectorId': a.nodeId,
  'projector': projector?.name ?? '',
  'ip': projector?.ipAddress ?? '',
  'rule': a.rule.slug,
  'label': a.rule.label,
  'item': a.item,
  'severity': a.severity.name,
  'value': a.displayValue,
  'since': a.since.toUtc().toIso8601String(),
  'acknowledged': a.acknowledged,
  'restoredAt': a.restoredAt?.toUtc().toIso8601String(),
};

/// `GET /api/alerts` and the `alerts` event: the active alerts in the app's
/// display order, with the app's clock, so a page on a device whose clock
/// is off still shows the right durations.
Json alertsJson({
  required DateTime now,
  required Iterable<ActiveAlert> alerts,
  required Map<String, ProjectorNode> nodes,
}) => {
  'now': now.toUtc().toIso8601String(),
  'alerts': [for (final a in sortAlerts(alerts)) alertJson(a, nodes[a.nodeId])],
};

/// `POST /api/alerts/acknowledge`: exactly one of `{"ids": [...]}`,
/// `{"projectorId": "…"}`, `{"rule": "<slug>"}` or `{"all": true}`. The
/// alerts it picks; null for anything else.
bool Function(ActiveAlert)? parseAlertAcknowledge(Object? body) {
  if (body is! Map || body.length != 1) return null;
  return switch (body.entries.single) {
    MapEntry(key: 'ids', value: final List<Object?> ids)
        when ids.isNotEmpty && ids.every((i) => i is String) =>
      (a) => ids.contains(webAlertId(a.key)),
    MapEntry(key: 'projectorId', value: final String id) => (
      a,
    ) => a.nodeId == id,
    MapEntry(key: 'rule', value: final String slug) =>
      switch (AlertRule.fromSlug(slug)) {
        final rule? => (a) => a.rule == rule,
        null => null,
      },
    MapEntry(key: 'all', value: true) => (_) => true,
    _ => null,
  };
}

/// All projectors in layout order (left→right, top→bottom), each with its
/// entry of [statuses] (`monitoringStatusProvider`).
List<Json> projectorsJson(
  Iterable<ProjectorNode> nodes,
  Map<String, MonitoringStatus> statuses,
) => [for (final n in layoutOrder(nodes)) projectorJson(n, statuses[n.id]!)];

Json groupJson(ProjectorGroup g) => {
  'id': g.id,
  'name': g.name,
  'color':
      '#${(g.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
};

List<Json> groupsJson(Iterable<ProjectorGroup> groups) =>
    groups.map(groupJson).toList();

/// When the page asks before it sends, per command group, and the switch for
/// projectors a search or filter hides. The web column of the app's policy
/// only: custom commands exist in the app alone, and the desktop column is
/// none of the page's business. Names are the enum names, which the page
/// reads as they are.
Json confirmationsJson(ConfirmationPolicy policy) => {
  for (final g in ConfirmGroup.webGroups) g.name: policy.webFor(g).name,
  'askWhenHidden': policy.askWhenHidden,
};

Json configJson({
  required String projectName,
  required WebRole role,
  required WebTableLayout layout,
  required TempThreshold intakeThreshold,
  required TempThreshold exhaustThreshold,
  required ConfirmationPolicy confirmations,
}) => {
  'projectName': projectName,
  'role': role.name,
  // The app's own Monitoring catalogue, so the page's table is the app's.
  'columns': [
    for (final c in kMonitoringTableColumns)
      {'id': c.id, 'label': c.label, 'defaultWidth': c.defaultWidth},
  ],
  'defaultColumns': kMonitoringTableDefaultColumns,
  'presets': [
    for (final e in kMonitoringTablePresets.entries)
      {'name': e.key, 'columns': e.value},
    {
      'name': 'Show all',
      'columns': [for (final c in kMonitoringTableColumns) c.id],
    },
  ],
  'minColumnWidth': kMonitoringTableMinColumnWidth,
  'layout': {
    'columns': resolveMonitoringTableColumns(layout.columns),
    'widths': layout.widths,
    'sortColumn': layout.sortColumn,
    'sortAscending': layout.sortAscending,
    'density': layout.density,
    'fitToWidth': layout.fitToWidth,
    'groupBy': layout.groupBy,
  },
  'thresholds': {
    'intake': {'warm': intakeThreshold.warm, 'hot': intakeThreshold.hot},
    'exhaust': {'warm': exhaustThreshold.warm, 'hot': exhaustThreshold.hot},
  },
  'testPatterns': _options(kTestPatternLabels),
  'inputs': _options(kInputOptions),
  'lensCalibrations': _options(kLensCalibrationOptions),
  'alignmentPresets': [
    for (final p in AlignmentPreset.values)
      {'id': p.name, 'label': p.label, 'patterns': p.patterns},
  ],
  'confirmations': confirmationsJson(confirmations),
};

/// Alignment mode as the banner sees it. `roles` covers the mode's scope,
/// in no particular order — the page orders it by `stepOrder`, starting
/// from the projectors' layout order.
Json alignmentJson({
  required bool active,
  required bool busy,
  required String? focusedId,
  required Map<String, AlignmentRole> roles,
  required AlignmentPreset preset,
  required String focusedPattern,
  required String? othersPattern,
  required bool showNeighbours,
  required bool includeDiagonals,
  required bool showAll,
  required AlignmentStepOrder stepOrder,
}) => {
  'active': active,
  'busy': busy,
  'focusedId': focusedId,
  'roles': {for (final e in roles.entries) e.key: e.value.name},
  'preset': preset.name,
  'focusedPattern': focusedPattern,
  'othersPattern': othersPattern,
  'showNeighbours': showNeighbours,
  'includeDiagonals': includeDiagonals,
  'showAll': showAll,
  'stepOrder': stepOrder.name,
};

/// SSE event names on `/api/preview/{id}`.
abstract final class WebPreviewEvents {
  static const status = 'status';
  static const frame = 'frame';
}

/// What a page's preview window shows besides the image: the feed's state,
/// its overlays and the projector's pre-show. Sent whenever it changes; a
/// `frame` event carries each new image while [preview] is live.
Json previewStatusJson({
  required RemotePreviewState preview,
  required String? signal,
  required PreShowState preShow,
}) => {
  'state': switch (preview) {
    RemotePreviewConnecting() => 'connecting',
    RemotePreviewFrame() => 'live',
    RemotePreviewNotice() => 'notice',
    RemotePreviewUnavailable() => 'unavailable',
  },
  'notice': preview is RemotePreviewNotice ? preview.kind.name : null,
  'overlay': preview is RemotePreviewFrame ? preview.overlay?.name : null,
  'signal': signal,
  'preShow': preShow.on,
  'preShowApplying': preShow.applying,
};

/// One JPEG of the preview feed.
Json previewFrameJson(List<int> jpeg) => {'jpeg': base64Encode(jpeg)};

/// [previewStatusJson] is flat, like the projector JSON.
bool samePreviewStatusJson(Json? a, Json b) => a != null && _sameJson(a, b);

List<Json> _options(Map<String, String> byCode) => [
  for (final e in byCode.entries) {'code': e.key, 'label': e.value},
];

/// The reply to `POST /api/actions`: the summary, with the Event Log's
/// one-line text for the page's toast.
Json dispatchResultJson(DispatchResult r) {
  Json ref(ProjectorNode n) => {'id': n.id, 'name': n.name};
  return {
    'command': r.command,
    'label': commandLabel(r.command),
    'ok': r.ok,
    'total': r.total,
    'failed': r.failed.map(ref).toList(),
    'skipped': r.skipped.map(ref).toList(),
    if (r.lensLocked.isNotEmpty)
      'lensLocked': [for (final n in r.lensLocked) n.id],
    'summary': dispatchSummary(r),
  };
}

/// The reply to a `lensLock` action, in [dispatchResultJson]'s shape so the
/// page's toast reads it the same way. Nothing goes to the projectors, so
/// none fails or is skipped.
Json lensLockResultJson({required bool locked, required int count}) {
  final label = locked ? 'Lens Lock' : 'Lens Unlock';
  return {
    'command': locked ? 'lensLock' : 'lensUnlock',
    'label': label,
    'ok': count,
    'total': count,
    'failed': const <Json>[],
    'skipped': const <Json>[],
    'summary': '$label - $count/$count OK',
  };
}

/// The first event on `/api/events`. [generation] is that of [projectJson].
Json snapshotJson({
  required String projectName,
  required int generation,
  required List<Json> projectors,
  required List<Json> groups,
}) => {
  'projectName': projectName,
  'generation': generation,
  'projectors': projectors,
  'groups': groups,
};

/// The `project` event. [generation] goes up when the app opens or starts
/// another project, not on Save As: the name alone does not tell those apart,
/// and a copy made with Save As keeps the projector ids.
Json projectJson({required String name, required int generation}) => {
  'name': name,
  'generation': generation,
};

/// Events that bring a page from [prev] to [next]: the whole list when
/// projectors were added, removed or reordered, otherwise one `projector`
/// event per changed projector — a telemetry tick sends only what changed.
List<WebEvent> projectorEvents(List<Json> prev, List<Json> next) {
  final sameOrder =
      prev.length == next.length &&
      Iterable.generate(prev.length)
          .every((i) => prev[i]['id'] == next[i]['id']);
  if (!sameOrder) return [(name: WebEvents.projectors, data: next)];
  return [
    for (var i = 0; i < next.length; i++)
      if (!_sameJson(prev[i], next[i]))
        (name: WebEvents.projector, data: next[i]),
  ];
}

/// Maps of primitives and lists of such maps, which is all [projectorJson]
/// and [groupJson] produce.
bool _sameJson(Json a, Json b) =>
    a.length == b.length && a.keys.every((k) => _sameValue(a[k], b[k]));

bool _sameValue(Object? a, Object? b) => switch ((a, b)) {
  (final List<Object?> x, final List<Object?> y) =>
    x.length == y.length &&
        Iterable.generate(x.length).every((i) => _sameValue(x[i], y[i])),
  (final Json x, final Json y) => _sameJson(x, y),
  _ => a == b,
};

bool sameGroupsJson(List<Json> a, List<Json> b) =>
    a.length == b.length &&
    Iterable.generate(a.length).every((i) => _sameJson(a[i], b[i]));

bool sameConfirmationsJson(Json a, Json b) => _sameJson(a, b);

bool samePanelJson(Json a, Json b) => _sameJson(a, b);
