import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/discover_selection.dart';
import '../../../domain/list_selection.dart';
import '../../../domain/projector_node.dart';
import '../common/dialog_parts.dart';
import '../common/scroll_fade.dart';
import '../common/selection_checkbox.dart';
import '../common/selection_header_control.dart';
import '../common/selection_list_scope.dart';
import '../common/status_pill.dart';

/// One answer of `PanasonicProtocolService.scanNetwork`.
class DiscoveredProjector {
  const DiscoveredProjector({
    required this.ip,
    required this.name,
    required this.status,
  });

  /// The scan reports `online`, `unprotected` or `auth_error`.
  factory DiscoveredProjector.fromScan(Map<String, dynamic> result) =>
      DiscoveredProjector(
        ip: result['ip'] as String,
        name: result['name'] as String,
        status: switch (result['status']) {
          'online' => ConnectionStatus.connected,
          'unprotected' => ConnectionStatus.unprotected,
          _ => ConnectionStatus.unauthorized,
        },
      );

  final String ip;

  /// The model, or the IP when the projector refused the login before
  /// saying it.
  final String name;
  final ConnectionStatus status;

  bool get modelKnown => name != ip;
}

extension DiscoveredStatus on ConnectionStatus {
  /// Back to the scan's word, which `addProjectors` reads.
  String get scanStatus => switch (this) {
    ConnectionStatus.connected => 'online',
    ConnectionStatus.unprotected => 'unprotected',
    _ => 'auth_error',
  };
}

// Room for the header's checkbox and menu arrow in one hover shape.
const _checkCol = 56.0;
const _ipCol = 150.0;
const _statusCol = 130.0;

/// Discover's results card: what the sweep found so far, with a checkbox
/// per projector that isn't in the project yet.
class DiscoverResults extends StatelessWidget {
  const DiscoverResults({
    super.key,
    required this.subnet,
    required this.scanning,
    required this.found,
    required this.existingIps,
    required this.selected,
    required this.filterSets,
    required this.onTap,
    required this.onToggleAll,
    required this.onPickFilter,
    required this.onClear,
    required this.onSelectAll,
    required this.targetSubnet,
    required this.action,
  });

  /// `192.168.0` of the running or last scan, null before the first.
  final String? subnet;

  /// The /24 the next scan would sweep (the chosen interface's), named in
  /// the prompt before the first scan.
  final String? targetSubnet;

  /// Scan / Scan again / Stop, at the right of the header so the field row
  /// above lines up with the other tabs.
  final Widget action;
  final bool scanning;
  final List<DiscoveredProjector> found;
  final Set<String> existingIps;
  final Set<String> selected;

  /// What each header menu line ticks (`discoverFilterSets`): its count, its
  /// check and, for `all`, the projectors that can be ticked at all.
  final Map<DiscoverSelectFilter, Set<String>> filterSets;

  /// A click or Space on a row; the flag is Shift held.
  final void Function(String ip, bool range, {bool byKey}) onTap;
  final VoidCallback onToggleAll;
  final ValueChanged<DiscoverSelectFilter> onPickFilter;
  final VoidCallback onClear;

  /// Ctrl+A (Cmd+A) in the list.
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final current = currentFilter(filterSets, selected);
    SelectionMenuEntry<DiscoverSelectFilter> entry(
      DiscoverSelectFilter f,
      String label,
    ) => SelectionMenuEntry(
      value: f,
      label: label,
      count: filterSets[f]!.length,
      current: current == f,
    );
    final count = found.length;
    final headline = switch ((scanning, count)) {
      _ when subnet == null => 'Not scanned yet',
      (true, 0) => 'Scanning',
      (false, 0) => 'No projectors found',
      (_, 1) => '1 projector found',
      _ => '$count projectors found',
    };
    return DialogCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(
              children: [
                if (scanning)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    count > 0 ? Icons.check : Icons.search_off,
                    size: 18,
                    color: count > 0
                        ? AppStatusColors.of(context).success
                        : cs.onSurfaceVariant,
                  ),
                const SizedBox(width: 10),
                Text(headline, style: t.cardTitle),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    switch (subnet) {
                      final s? when scanning => TextSpan(
                        text: 'on ',
                        children: [
                          TextSpan(text: '$s.0/24', style: t.monoSmall),
                          const TextSpan(text: ', scanning'),
                        ],
                      ),
                      final s? => TextSpan(
                        text: 'on ',
                        children: [
                          TextSpan(text: '$s.0/24', style: t.monoSmall),
                          const TextSpan(text: ', scan complete'),
                        ],
                      ),
                      null when targetSubnet != null => TextSpan(
                        text: 'Press Scan to look on ',
                        // The subnet is an address: mono, like every IP.
                        children: [
                          TextSpan(
                            text: '$targetSubnet.0/24',
                            style: t.monoSmall,
                          ),
                        ],
                      ),
                      null => const TextSpan(),
                    },
                    style: t.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(height: 32, child: action),
              ],
            ),
          ),
          SizedBox(
            height: 2,
            child: scanning
                ? const LinearProgressIndicator(minHeight: 2)
                : Divider(height: 2, color: cs.outlineVariant),
          ),
          Expanded(
            child: SelectionListScope(
              onSelectAll: onSelectAll,
              // Tab goes by widget order, not by where a scrolled row is.
              child: FocusTraversalGroup(
                policy: SelectionTraversalPolicy(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _HeaderRow(
                      level: selectionLevel(
                        tickable: filterSets[DiscoverSelectFilter.all]!,
                        selected: selected,
                      ),
                      all: entry(DiscoverSelectFilter.all, 'Select all'),
                      filters: [
                        entry(DiscoverSelectFilter.online, 'Online'),
                        entry(DiscoverSelectFilter.noLogin, 'No login'),
                        entry(DiscoverSelectFilter.wrongLogin, 'Wrong login'),
                      ],
                      onToggleAll: onToggleAll,
                      onPickFilter: onPickFilter,
                      onClear: onClear,
                    ),
                    Expanded(
                      child: _ResultList(
                        found: found,
                        existingIps: existingIps,
                        selected: selected,
                        onTap: onTap,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The rows, with the scrollbar outside the fade so the thumb is never
/// dimmed at its ends.
class _ResultList extends StatefulWidget {
  const _ResultList({
    required this.found,
    required this.existingIps,
    required this.selected,
    required this.onTap,
  });

  final List<DiscoveredProjector> found;
  final Set<String> existingIps;
  final Set<String> selected;
  final void Function(String ip, bool range, {bool byKey}) onTap;

  @override
  State<_ResultList> createState() => _ResultListState();
}

class _ResultListState extends State<_ResultList> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      // The bar below replaces the automatic one, which would sit inside
      // the fade.
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Scrollbar(
        controller: _controller,
        child: ScrollFade(
          child: ListView.builder(
            controller: _controller,
            itemCount: widget.found.length,
            itemBuilder: (context, i) {
              final p = widget.found[i];
              final inProject = widget.existingIps.contains(p.ip);
              return _ResultRow(
                projector: p,
                inProject: inProject,
                selected: widget.selected.contains(p.ip),
                order: kSelectionRowOrderStart + i,
                onTap: inProject
                    ? null
                    : (range, {byKey = false}) =>
                          widget.onTap(p.ip, range, byKey: byKey),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.level,
    required this.all,
    required this.filters,
    required this.onToggleAll,
    required this.onPickFilter,
    required this.onClear,
  });

  final SelectionLevel level;
  final SelectionMenuEntry<DiscoverSelectFilter> all;
  final List<SelectionMenuEntry<DiscoverSelectFilter>> filters;
  final VoidCallback onToggleAll;
  final ValueChanged<DiscoverSelectFilter> onPickFilter;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = AppText.of(context).label;
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh.withValues(alpha: 0.5),
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: _checkCol,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: SelectionHeaderControl<DiscoverSelectFilter>(
                  checkboxKey: const ValueKey('discover-select-all'),
                  level: level,
                  all: all,
                  filters: filters,
                  onToggle: onToggleAll,
                  onPick: onPickFilter,
                  onClear: onClear,
                ),
              ),
            ),
          ),
          Expanded(child: Text('Projector', style: style)),
          SizedBox(
            width: _ipCol,
            child: Text('IP address', style: style),
          ),
          SizedBox(
            width: _statusCol,
            child: Text('Status', style: style),
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.projector,
    required this.inProject,
    required this.selected,
    required this.order,
    required this.onTap,
  });

  final DiscoveredProjector projector;
  final bool inProject;
  final bool selected;

  /// A click or Space; the flag is Shift held. Null for a projector already
  /// in the project.
  final RowTapCallback? onTap;

  /// Where the row's checkbox comes in the list's Tab order.
  final double order;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final p = projector;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () => onTap!(HardwareKeyboard.instance.isShiftPressed),
        // The checkbox is the row's one Tab stop, as in Network Setup.
        canRequestFocus: false,
        // The hover lights the row; a click leaves no ink and no flash.
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: _checkCol,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FocusTraversalOrder(
                      order: NumericFocusOrder(order),
                      child: SelectionCheckbox(
                        value: !inProject && selected,
                        onTap: onTap,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  p.modelKnown ? p.name : 'Model unknown',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // A row already in the project is disabled; an unknown
                  // model is only a quieter name.
                  style: t.body.copyWith(
                    fontWeight: inProject || !p.modelKnown
                        ? FontWeight.w400
                        : FontWeight.w500,
                    color: inProject
                        ? t.disabled
                        : !p.modelKnown
                        ? t.tertiary
                        : null,
                  ),
                ),
              ),
              SizedBox(
                width: _ipCol,
                child: Text(
                  p.ip,
                  style: inProject
                      ? t.mono.copyWith(color: t.disabled)
                      : t.mono,
                ),
              ),
              SizedBox(
                width: _statusCol,
                // Shrinks a badge rather than overflow where a font runs wide.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: inProject
                      ? StatusPill(
                          label: 'In project',
                          color: cs.onSurfaceVariant,
                        )
                      : ConnectionStatusBadge(status: p.status),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
