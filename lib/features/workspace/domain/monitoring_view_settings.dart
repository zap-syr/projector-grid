/// How the Monitoring view is laid out (§7i of the redesign plan): Table or
/// Cards, the cards' density, Group by, the table's columns and sort, and
/// the collapsed groups. Remembered between sessions in its own file; the
/// table's density and fit-to-width are in `AppSettings`. It also seeds a
/// browser's first visit to the Web UI.
library;

import '../../../core/services/lenient_json.dart';
import 'monitoring_table_columns.dart';

enum MonitoringViewMode { table, cards }

enum MonitoringCardDensity { compact, extended }

/// The key of the Ungrouped section in [MonitoringViewSettings.collapsed].
const String kUngroupedSectionKey = '';

class MonitoringViewSettings {
  final MonitoringViewMode mode;
  final MonitoringCardDensity cardDensity;

  /// Group by group (true, the default) or none: one flat list with a Group
  /// column.
  final bool groupByGroup;

  /// Visible table columns in order; empty means the default set.
  final List<String> columns;
  final Map<String, double> columnWidths;
  final String sortColumnId;
  final bool sortAscending;

  /// Collapsed group sections by group id, [kUngroupedSectionKey] for
  /// Ungrouped.
  final Set<String> collapsed;

  const MonitoringViewSettings({
    this.mode = MonitoringViewMode.table,
    this.cardDensity = MonitoringCardDensity.extended,
    this.groupByGroup = true,
    this.columns = const [],
    this.columnWidths = const {},
    this.sortColumnId = 'projector',
    this.sortAscending = true,
    this.collapsed = const {},
  });

  MonitoringViewSettings copyWith({
    MonitoringViewMode? mode,
    MonitoringCardDensity? cardDensity,
    bool? groupByGroup,
    List<String>? columns,
    Map<String, double>? columnWidths,
    String? sortColumnId,
    bool? sortAscending,
    Set<String>? collapsed,
  }) => MonitoringViewSettings(
    mode: mode ?? this.mode,
    cardDensity: cardDensity ?? this.cardDensity,
    groupByGroup: groupByGroup ?? this.groupByGroup,
    columns: columns ?? this.columns,
    columnWidths: columnWidths ?? this.columnWidths,
    sortColumnId: sortColumnId ?? this.sortColumnId,
    sortAscending: sortAscending ?? this.sortAscending,
    collapsed: collapsed ?? this.collapsed,
  );

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'cardDensity': cardDensity.name,
    'groupByGroup': groupByGroup,
    'columns': columns,
    'columnWidths': columnWidths,
    'sortColumnId': sortColumnId,
    'sortAscending': sortAscending,
    'collapsed': collapsed.toList(),
  };

  /// Each key is read on its own ([LenientJson]): a value of the wrong type
  /// resets that key, an entry of a list or a map that is not what it holds
  /// is left out, and the rest of the file loads.
  factory MonitoringViewSettings.fromJson(Map<String, dynamic> json) {
    final j = LenientJson(json, 'Monitoring view');
    return MonitoringViewSettings(
      mode: j.readEnum(
        MonitoringViewMode.values,
        'mode',
        MonitoringViewMode.table,
      ),
      cardDensity: j.readEnum(
        MonitoringCardDensity.values,
        'cardDensity',
        MonitoringCardDensity.extended,
      ),
      groupByGroup: j.readBool('groupByGroup', true),
      columns: j.readStrings('columns'),
      // Only widths the table itself allows: a negative one would lay out a
      // box that cannot exist.
      columnWidths: j.readNumbers(
        'columnWidths',
        min: kMonitoringTableMinColumnWidth,
        max: kMonitoringTableMaxColumnWidth,
      ),
      // A column that has since left the catalogue (Serial number) would
      // leave the table sorted by nothing and no header with an arrow.
      sortColumnId: switch (j.readString('sortColumnId', 'projector')) {
        final id when monitoringTableColumn(id) != null => id,
        _ => 'projector',
      },
      sortAscending: j.readBool('sortAscending', true),
      collapsed: {...j.readStrings('collapsed')},
    );
  }
}
