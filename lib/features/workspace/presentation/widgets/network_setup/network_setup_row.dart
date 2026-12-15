import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/ring_focus.dart';
import '../common/selection_checkbox.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import 'account_pill.dart';
import 'network_setup_columns.dart';

/// One discovered unit. A click anywhere on the row toggles its checkbox when
/// the unit can be picked (Shift extends a range from the anchor); the whole
/// row lights on hover.
class NetworkSetupRow extends StatefulWidget {
  const NetworkSetupRow({
    super.key,
    required this.device,
    required this.interfaceAddress,
    required this.shared,
    required this.selected,
    required this.setupAvailable,
    required this.order,
    required this.onTap,
    required this.onConfigure,
  });

  final EasyntDevice device;

  /// The address the scan went out on, to tell which units are on its network.
  final String interfaceAddress;

  /// Another unit reports the same IP.
  final bool shared;
  final bool selected;

  /// Whether this build can set up a unit that is not set up yet. Without it
  /// such a row cannot be ticked and its pencil is off.
  final bool setupAvailable;

  /// Where the row's checkbox comes in the table's Tab order (its pencil is
  /// the next); a row's position on screen does not decide it.
  final double order;

  /// A click or Space; the flag is Shift held.
  final RowTapCallback onTap;

  /// The pencil: opens Configure projector for this unit.
  final VoidCallback onConfigure;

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
    final selectable = isSelectable(d, setupAvailable: widget.setupAvailable);
    // Why a row that cannot be used cannot: its protocol, else this build.
    final unavailableReason = unsupported
        ? 'Protocol ${d.protocol} is not supported yet'
        : kNetworkSetupUnavailableTip;
    final background = widget.selected
        ? networkSelectedFill(cs)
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
        onTap: selectable
            ? () => widget.onTap(HardwareKeyboard.instance.isShiftPressed)
            : null,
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
            check: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: CustomTooltip(
                message: unavailableReason,
                enabled: !selectable,
                child: FocusTraversalOrder(
                  order: NumericFocusOrder(widget.order),
                  child: SelectionCheckbox(
                    value: widget.selected,
                    onTap: selectable ? widget.onTap : null,
                  ),
                ),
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
                      color: selectable ? null : t.disabled,
                    ),
                  ),
                  if (d.name.isNotEmpty)
                    Text(
                      d.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(
                        height: 1.25,
                        color: selectable ? null : t.disabled,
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
            account: AccountPill(device: d),
            action: CustomTooltip(
              message: selectable ? 'Configure' : unavailableReason,
              child: FocusTraversalOrder(
                order: NumericFocusOrder(widget.order + 1),
                child: RingFocus(
                  // The theme's compact density takes 8 px off the 30: the
                  // face is a 22 px circle.
                  radius: 11,
                  child: IconButton(
                    key: ValueKey('network-edit-${d.mac}'),
                    onPressed: selectable ? widget.onConfigure : null,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    style: RingFocus.style(
                      IconButton.styleFrom(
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
}
