import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/projector_node.dart';
import '../common/dialog_parts.dart';
import '../common/scroll_fade.dart';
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

const _checkCol = 44.0;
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
    required this.onToggle,
    required this.onToggleAll,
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
  final void Function(String ip, bool on) onToggle;
  final ValueChanged<bool> onToggleAll;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final newIps = [
      for (final p in found)
        if (!existingIps.contains(p.ip)) p.ip,
    ];
    final allSelected = newIps.isNotEmpty && selected.length == newIps.length;
    final t = AppText.of(context);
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
          _HeaderRow(
            allSelected: allSelected,
            someSelected: selected.isNotEmpty,
            enabled: newIps.isNotEmpty,
            onToggleAll: onToggleAll,
          ),
          Expanded(
            child: _ResultList(
              found: found,
              existingIps: existingIps,
              selected: selected,
              onToggle: onToggle,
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
    required this.onToggle,
  });

  final List<DiscoveredProjector> found;
  final Set<String> existingIps;
  final Set<String> selected;
  final void Function(String ip, bool on) onToggle;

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
                onToggle: inProject
                    ? null
                    : (on) => widget.onToggle(p.ip, on),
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
    required this.allSelected,
    required this.someSelected,
    required this.enabled,
    required this.onToggleAll,
  });

  final bool allSelected;
  final bool someSelected;
  final bool enabled;
  final ValueChanged<bool> onToggleAll;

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
            child: Checkbox(
              tristate: true,
              visualDensity: VisualDensity.compact,
              value: allSelected ? true : (someSelected ? null : false),
              onChanged: enabled ? (_) => onToggleAll(!allSelected) : null,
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
    required this.onToggle,
  });

  final DiscoveredProjector projector;
  final bool inProject;
  final bool selected;

  /// Null for a projector already in the project.
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final p = projector;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onToggle == null ? null : () => onToggle!(!selected),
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
                child: Checkbox(
                  visualDensity: VisualDensity.compact,
                  value: !inProject && selected,
                  onChanged: onToggle == null
                      ? null
                      : (v) => onToggle!(v ?? false),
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
