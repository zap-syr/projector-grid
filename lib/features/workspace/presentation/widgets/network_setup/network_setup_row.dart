import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import 'network_setup_columns.dart';

/// The checkbox of a unit row and of the header: no ink and no highlight of
/// its own (the hover covers the whole row), except a keyboard focus ring.
Widget networkCheckbox({
  Key? key,
  required bool? value,
  required ValueChanged<bool?>? onChanged,
  bool tristate = false,
}) {
  return Checkbox(
    key: key,
    value: value,
    tristate: tristate,
    onChanged: onChanged,
    visualDensity: VisualDensity.compact,
    overlayColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.focused) ? null : Colors.transparent,
    ),
  );
}

/// One discovered unit. A click anywhere on the row toggles its checkbox when
/// the unit can be picked; the whole row lights on hover.
class NetworkSetupRow extends StatefulWidget {
  const NetworkSetupRow({
    super.key,
    required this.device,
    required this.interfaceAddress,
    required this.shared,
    required this.selected,
    required this.onToggle,
  });

  final EasyntDevice device;

  /// The address the scan went out on, to tell which units are on its network.
  final String interfaceAddress;

  /// Another unit reports the same IP.
  final bool shared;
  final bool selected;
  final ValueChanged<bool> onToggle;

  @override
  State<NetworkSetupRow> createState() => _NetworkSetupRowState();
}

class _NetworkSetupRowState extends State<NetworkSetupRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final unsupported = !d.canSet;
    final other = isOtherSubnet(d, widget.interfaceAddress);
    final selectable = isSelectable(d);
    final background = widget.selected
        ? cs.primary.withValues(alpha: 0.10)
        : _hovered && selectable
        ? cs.primary.withValues(alpha: 0.05)
        : Colors.transparent;

    // MAC and serial stay quiet so the IP, the value to act on, leads.
    final quietColor = unsupported ? t.disabled : t.tertiary;
    final sc = AppStatusColors.of(context);
    final ipColor = widget.shared
        ? sc.warning
        : other
        ? t.tertiary
        : unsupported
        ? t.disabled
        : t.primary;

    return MouseRegion(
      cursor: selectable ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selectable ? () => widget.onToggle(!widget.selected) : null,
        child: Container(
          height: kNetworkRowHeight,
          decoration: BoxDecoration(
            color: background,
            border: Border(
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          child: NetworkSetupRowLayout(
            check: CustomTooltip(
              message: 'Protocol ${d.protocol} is not supported yet',
              enabled: !selectable,
              child: networkCheckbox(
                value: widget.selected,
                onChanged: selectable
                    ? (v) => widget.onToggle(v ?? false)
                    : null,
              ),
            ),
            // The column flexes, so a long model or name can still be cut:
            // the tooltip has them whole.
            model: CustomTooltip(
              message: d.model,
              detail: d.name.isEmpty ? null : d.name,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.model,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      fontWeight: FontWeight.w500,
                      height: 1.25,
                      color: unsupported ? t.disabled : null,
                    ),
                  ),
                  if (d.name.isNotEmpty)
                    Text(
                      d.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(
                        height: 1.25,
                        color: unsupported ? t.disabled : null,
                      ),
                    ),
                ],
              ),
            ),
            ip: _ipCell(context, ipColor),
            mac: Text(
              formatMac(d.mac),
              maxLines: 1,
              style: t.mono.copyWith(color: quietColor),
            ),
            serial: Text(
              d.serial,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.mono.copyWith(color: quietColor),
            ),
            account: _accountPill(context),
            action: CustomTooltip(
              message: unsupported
                  ? 'Protocol ${d.protocol} is not supported yet'
                  : 'Configure',
              child: IconButton(
                key: ValueKey('network-edit-${d.mac}'),
                // Wired up with the Configure dialog; shown now so nothing
                // moves when it is.
                onPressed: null,
                icon: const Icon(Icons.edit_outlined, size: 18),
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                style: IconButton.styleFrom(
                  minimumSize: const Size(30, 30),
                  maximumSize: const Size(30, 30),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ipCell(BuildContext context, Color color) {
    final d = widget.device;
    final t = AppText.of(context);
    final ip = d.ipAddress;
    // One pill: the other subnet explains why the unit cannot be added, and
    // a shared IP still shows in the amber text.
    final pill = showsOtherSubnetPill(d, widget.interfaceAddress)
        ? CustomTooltip(
            message:
                'Answered the broadcast but is on another subnet; not '
                'routable until its IP is changed',
            child: StatusPill(label: 'other subnet', color: t.secondary),
          )
        : widget.shared
        ? CustomTooltip(
            message: 'Shares $ip with other units; told apart by MAC',
            child: StatusPill(
              label: 'shared',
              color: AppStatusColors.of(context).warning,
            ),
          )
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            ip ?? '-',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.mono.copyWith(color: color),
          ),
        ),
        if (pill != null) ...[const SizedBox(width: 8), pill],
      ],
    );
  }

  Widget _accountPill(BuildContext context) {
    final d = widget.device;
    final t = AppText.of(context);
    return switch (d.accountStatus) {
      EasyntAccountStatus.notSetUp => StatusPill(
        label: 'Not set up',
        color: AppStatusColors.of(context).warning,
        icon: Icons.lock_open,
      ),
      EasyntAccountStatus.setUp => StatusPill(
        label: 'Set up',
        color: t.secondary,
        icon: Icons.lock_outline,
      ),
      EasyntAccountStatus.unsupported => CustomTooltip(
        message:
            'Protocol ${d.protocol}; setting the account is not supported yet',
        child: StatusPill(label: 'Unsupported', color: t.tertiary),
      ),
    };
  }
}
