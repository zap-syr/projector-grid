import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/scroll_fade.dart';
import '../common/skeleton.dart';
import 'network_setup_columns.dart';
import 'network_setup_row.dart';

/// The units that answered, as a table: a header row and 48 px rows, sorted
/// by IP. Narrower than the columns need, it scrolls sideways (header and
/// rows together); the list scrolls down. With no unit yet it shows
/// skeleton rows under the header.
class NetworkSetupTable extends StatefulWidget {
  const NetworkSetupTable({
    super.key,
    required this.devices,
    required this.interfaceAddress,
    required this.selected,
    required this.onToggle,
    required this.onToggleAll,
    required this.onConfigure,
  });

  final List<EasyntDevice> devices;
  final String interfaceAddress;

  /// MACs of the ticked rows.
  final Set<String> selected;
  final void Function(String mac, bool on) onToggle;
  final ValueChanged<bool> onToggleAll;

  /// A row's pencil.
  final ValueChanged<EasyntDevice> onConfigure;

  @override
  State<NetworkSetupTable> createState() => _NetworkSetupTableState();
}

class _NetworkSetupTableState extends State<NetworkSetupTable> {
  final _horizontal = ScrollController();
  final _headerHorizontal = ScrollController();
  final _vertical = ScrollController();

  @override
  void initState() {
    super.initState();
    _horizontal.addListener(_followBody);
  }

  /// The header scrolls sideways with the rows: it is outside the body's
  /// scroll views so the vertical bar's track is the list's viewport alone.
  void _followBody() {
    if (!_headerHorizontal.hasClients) return;
    final max = _headerHorizontal.position.maxScrollExtent;
    _headerHorizontal.jumpTo(_horizontal.offset.clamp(0.0, max));
  }

  @override
  void dispose() {
    _horizontal.removeListener(_followBody);
    _horizontal.dispose();
    _headerHorizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final devices = sortEasyntDevices(widget.devices, widget.interfaceAddress);
    final shared = sharedIps(devices);
    final selectable = selectableMacs(devices);
    final allSelected =
        selectable.isNotEmpty && widget.selected.containsAll(selectable);
    final someSelected = widget.selected.isNotEmpty;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth, kNetworkTableMinWidth);
        final wide = width > constraints.maxWidth;
        // Two bars, each on the card's edge: the vertical one outside the
        // sideways scroll (it would sit off-screen at the far end of a wide
        // table), the sideways one always on while there is more to the right.
        return ScrollConfiguration(
          // The two bars below replace the automatic ones, which would draw
          // the list's at the end of the wide content.
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Column(
            children: [
              SizedBox(
                height: kNetworkHeaderHeight,
                child: SingleChildScrollView(
                  controller: _headerHorizontal,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: SizedBox(
                    width: width,
                    child: _HeaderRow(
                      allSelected: allSelected,
                      someSelected: someSelected,
                      enabled: selectable.isNotEmpty,
                      onToggleAll: widget.onToggleAll,
                    ),
                  ),
                ),
              ),
              // Under the header: the vertical bar's box is the body, so its
              // track runs from the first row to the card's bottom edge.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, body) => Scrollbar(
                    key: const ValueKey('network-setup-scrollbar-vertical'),
                    controller: _vertical,
                    notificationPredicate: (n) => n.depth == 1,
                    child: Scrollbar(
                      key: const ValueKey('network-setup-scrollbar-horizontal'),
                      controller: _horizontal,
                      thumbVisibility: wide,
                      child: SingleChildScrollView(
                        key: const ValueKey('network-setup-table-scroll'),
                        controller: _horizontal,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          key: const ValueKey('network-setup-table-content'),
                          width: width,
                          height: body.maxHeight,
                          child: Column(
                            children: [
                              Expanded(
                                child: devices.isEmpty
                                    ? const _SkeletonRows()
                                    : ScrollFade(
                                        child: ListView.builder(
                                          controller: _vertical,
                                          itemExtent: kNetworkRowHeight,
                                          itemCount: devices.length,
                                          itemBuilder: (context, i) {
                                            final d = devices[i];
                                            return NetworkSetupRow(
                                              key: ValueKey(
                                                'network-row-${d.mac}',
                                              ),
                                              device: d,
                                              interfaceAddress:
                                                  widget.interfaceAddress,
                                              shared:
                                                  d.ipAddress != null &&
                                                  shared.contains(d.ipAddress),
                                              selected: widget.selected
                                                  .contains(d.mac),
                                              onToggle: (on) =>
                                                  widget.onToggle(d.mac, on),
                                              onConfigure: () =>
                                                  widget.onConfigure(d),
                                            );
                                          },
                                        ),
                                      ),
                              ),
                              // The sideways bar draws at the bottom of the
                              // card: this strip is its own track, below the
                              // list's viewport, so no row is ever under the
                              // thumb.
                              if (wide)
                                const SizedBox(height: kNetworkScrollbarTrack),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
    final label = AppText.of(context).label;
    Widget text(String s) => Text(s, maxLines: 1, style: label);
    return Container(
      height: kNetworkHeaderHeight,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: NetworkSetupRowLayout(
        check: networkCheckbox(
          key: const ValueKey('network-select-all'),
          tristate: true,
          value: allSelected ? true : (someSelected ? null : false),
          onChanged: enabled ? (_) => onToggleAll(!allSelected) : null,
        ),
        model: text('Model'),
        ip: text('IP address'),
        mac: text('MAC'),
        serial: text('Serial'),
        account: text('Account'),
        action: const SizedBox.shrink(),
      ),
    );
  }
}

/// Three placeholder rows, fading 1 / 0.75 / 0.5, while nothing has answered.
class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget row(double opacity, double model) => Opacity(
      opacity: opacity,
      child: Container(
        height: kNetworkRowHeight,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
        ),
        child: NetworkSetupRowLayout(
          check: const SizedBox.shrink(),
          model: Skeleton(width: model, height: 11, radius: 5),
          ip: const Skeleton(width: 110, height: 11, radius: 5),
          mac: const Skeleton(width: 130, height: 11, radius: 5),
          serial: const Skeleton(width: 96, height: 11, radius: 5),
          account: const Skeleton(width: 84, height: 11, radius: 5),
          action: const SizedBox.shrink(),
        ),
      ),
    );
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [row(1, 130), row(0.75, 150), row(0.5, 120)],
    );
  }
}
