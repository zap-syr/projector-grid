import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/easynt_service.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/network_setup_selection.dart';
import '../common/dialog_parts.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import 'activation_key_guard.dart';
import 'network_setup_columns.dart';
import 'network_setup_table.dart';

/// Where a scan is.
enum NetworkScanPhase {
  /// Nothing scanned yet.
  idle,
  scanning,

  /// Finished, or stopped by the user after a reply: what was found is on
  /// show.
  done,

  /// Stopped by the user before any reply, so nothing can be said about the
  /// network.
  stopped,
  failed,

  /// No network interface to scan on (none active, or the list could not be
  /// read).
  noNetwork,
}

/// The height of the card's header line in every state, so the chip and the
/// selection bar coming and going never resize it.
const double _headerHeight = 52;

/// The one card of the dialog: a header line with the scan's result, a
/// progress slot, a notice when every unit is elsewhere, and the table, the
/// skeleton rows or the empty state. The card has the same size in every
/// state.
class NetworkSetupResults extends StatelessWidget {
  const NetworkSetupResults({
    super.key,
    required this.phase,
    required this.devices,
    required this.interfaceAddress,
    required this.error,
    required this.elapsedMs,
    required this.selected,
    required this.setupAvailable,
    required this.filterSets,
    required this.onTap,
    required this.onToggleAll,
    required this.onPickFilter,
    required this.onClear,
    required this.onSelectAll,
    required this.onSelectNotSetUp,
    required this.onConfigure,
    required this.onConfigureSelected,
    required this.onClearFromBar,
    required this.configureFocus,
    required this.headerCheckFocus,
    required this.activationGuard,
  });

  final NetworkScanPhase phase;
  final List<EasyntDevice> devices;

  /// The address of the running or last scan, null before the first.
  final String? interfaceAddress;

  /// The OS message of a failed scan.
  final String? error;

  /// Milliseconds into the discovery window.
  final ValueListenable<int> elapsedMs;
  final Set<String> selected;

  /// Whether this build can set up a unit that is not set up yet. Without it
  /// those units cannot be ticked or configured and a notice says why.
  final bool setupAvailable;

  /// What each header menu line ticks, see `networkFilterSets`.
  final Map<NetworkSelectFilter, Set<String>> filterSets;

  /// A click or Space on a row; the flag is Shift held.
  final void Function(String mac, bool range, {bool byKey}) onTap;
  final VoidCallback onToggleAll;
  final ValueChanged<NetworkSelectFilter> onPickFilter;
  final VoidCallback onClear;
  final VoidCallback onSelectAll;
  final VoidCallback onSelectNotSetUp;

  /// A row's pencil.
  final ValueChanged<EasyntDevice> onConfigure;

  /// The selection bar's `Configure`: the ticked units.
  final VoidCallback onConfigureSelected;

  /// The selection bar's `Clear`.
  final VoidCallback onClearFromBar;

  /// The bar's Configure button, so the owner can hand it the focus.
  final FocusNode configureFocus;

  /// The table header's checkbox, which takes the focus when Clear goes.
  final FocusNode headerCheckFocus;

  /// Keeps a held Enter or Space from pressing Configure when it gets the
  /// focus.
  final ActivationKeyGuard activationGuard;

  @override
  Widget build(BuildContext context) {
    final address = interfaceAddress;
    final notice = phase == NetworkScanPhase.done && address != null
        ? otherSubnetNotice(devices, address, setupAvailable: setupAvailable)
        : null;
    final Widget body;
    if (phase == NetworkScanPhase.noNetwork) {
      body = const _EmptyState(
        title: 'No network to scan',
        text:
            'Connect a network cable or turn on a network adapter, then '
            'press Scan.',
      );
    } else if (devices.isNotEmpty || phase == NetworkScanPhase.scanning) {
      // No address yet while the interface list loads: only the skeleton rows
      // show then, which need none.
      body = NetworkSetupTable(
        devices: devices,
        interfaceAddress: address ?? '',
        selected: selected,
        setupAvailable: setupAvailable,
        filterSets: filterSets,
        onTap: onTap,
        onToggleAll: onToggleAll,
        onPickFilter: onPickFilter,
        onClear: onClear,
        onSelectAll: onSelectAll,
        onConfigure: onConfigure,
        headerCheckFocus: headerCheckFocus,
      );
    } else if (address == null) {
      body = const SizedBox.shrink();
    } else if (phase == NetworkScanPhase.done) {
      body = const _EmptyState(
        title: 'No projectors answered',
        text:
            'Check the cable, that the projectors are on, and that the '
            'chosen network reaches them.',
      );
    } else if (phase == NetworkScanPhase.stopped) {
      body = _EmptyState(
        icon: Icons.stop_circle_outlined,
        title: 'No reply before the scan was stopped',
        text:
            'Scan again to listen for ${kEasyntDiscoveryWait.inSeconds} '
            'seconds.',
      );
    } else if (phase == NetworkScanPhase.failed) {
      body = const _EmptyState(
        icon: Icons.error_outline,
        title: 'Scan failed',
        text: 'Check that the network is connected, then press Scan again.',
      );
    } else {
      body = const SizedBox.shrink();
    }
    return DialogCard(
      key: const ValueKey('network-setup-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: const ValueKey('network-setup-card-header'),
            height: _headerHeight,
            // One line in both states: the bar takes the scan result's place
            // in one frame, and the table under it does not move.
            child: selected.isEmpty
                ? _HeaderLine(
                    phase: phase,
                    count: devices.length,
                    notSetUp: notSetUpCount(devices),
                    setupAvailable: setupAvailable,
                    interfaceAddress: address,
                    error: error,
                    elapsedMs: elapsedMs,
                    onSelectNotSetUp: onSelectNotSetUp,
                  )
                : _SelectionBar(
                    count: selected.length,
                    unit: selected.length == 1
                        ? devices
                              .where((d) => d.mac == selected.single)
                              .firstOrNull
                        : null,
                    configureFocus: configureFocus,
                    activationGuard: activationGuard,
                    onClear: onClearFromBar,
                    onConfigure: onConfigureSelected,
                  ),
          ),
          _ProgressSlot(
            scanning: phase == NetworkScanPhase.scanning,
            elapsedMs: elapsedMs,
          ),
          if (notice != null)
            _NoticeStrip(
              stripKey: const ValueKey('network-setup-strip'),
              text: notice.strip,
            ),
          if (phase != NetworkScanPhase.noNetwork &&
              showsSetupUnavailableNotice(
                devices,
                setupAvailable: setupAvailable,
              ))
            const _NoticeStrip(
              stripKey: ValueKey('network-setup-unavailable-strip'),
              text: kNetworkSetupUnavailableNotice,
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _HeaderLine extends StatelessWidget {
  const _HeaderLine({
    required this.phase,
    required this.count,
    required this.notSetUp,
    required this.setupAvailable,
    required this.interfaceAddress,
    required this.error,
    required this.elapsedMs,
    required this.onSelectNotSetUp,
  });

  final NetworkScanPhase phase;
  final int count;
  final int notSetUp;

  /// Whether this build can set up a unit that is not set up yet; the chip is
  /// built disabled without it.
  final bool setupAvailable;
  final String? interfaceAddress;
  final String? error;
  final ValueListenable<int> elapsedMs;
  final VoidCallback onSelectNotSetUp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final sc = AppStatusColors.of(context);
    final scanning = phase == NetworkScanPhase.scanning;

    final Widget icon = switch (phase) {
      NetworkScanPhase.scanning => SizedBox.square(
        dimension: 18,
        child: Center(
          child: SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
          ),
        ),
      ),
      NetworkScanPhase.done when count > 0 => Icon(
        Icons.check,
        size: 18,
        color: sc.success,
      ),
      NetworkScanPhase.done => Icon(
        Icons.search_off,
        size: 18,
        color: t.secondary,
      ),
      NetworkScanPhase.stopped => Icon(
        Icons.stop,
        size: 18,
        color: t.secondary,
      ),
      NetworkScanPhase.failed => Icon(
        Icons.error_outline,
        size: 18,
        color: cs.error,
      ),
      NetworkScanPhase.noNetwork => Icon(
        Icons.error_outline,
        size: 18,
        color: cs.error,
      ),
      NetworkScanPhase.idle => Icon(Icons.search, size: 18, color: t.tertiary),
    };
    final summary = switch (phase) {
      NetworkScanPhase.idle => 'Not scanned yet',
      NetworkScanPhase.scanning => 'Scanning',
      NetworkScanPhase.done => answeredSummary(count),
      NetworkScanPhase.stopped => 'Scan stopped',
      NetworkScanPhase.failed => 'Scan failed',
      NetworkScanPhase.noNetwork => 'No network to scan',
    };
    // The address in the mono role, like every IP in the app.
    final sub = switch (phase) {
      // Scanning with no address yet: the interface list is still loading.
      NetworkScanPhase.scanning when interfaceAddress == null =>
        const TextSpan(),
      NetworkScanPhase.scanning ||
      NetworkScanPhase.done ||
      NetworkScanPhase.stopped => TextSpan(
        text: 'broadcast on ',
        children: [TextSpan(text: interfaceAddress, style: t.monoSmall)],
      ),
      NetworkScanPhase.failed => TextSpan(text: error ?? ''),
      NetworkScanPhase.idle || NetworkScanPhase.noNetwork => const TextSpan(),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Text(summary, style: t.cardTitle),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.description,
            ),
          ),
          const SizedBox(width: 12),
          if (scanning)
            ValueListenableBuilder<int>(
              valueListenable: elapsedMs,
              builder: (context, ms, _) {
                final left = ((kEasyntDiscoveryWait.inMilliseconds - ms) / 1000)
                    .ceil()
                    .clamp(0, kEasyntDiscoveryWait.inSeconds);
                return Text('$left s', style: t.description);
              },
            )
          else if (notSetUp > 0)
            _NotSetUpChip(
              count: notSetUp,
              onPressed: setupAvailable ? onSelectNotSetUp : null,
            ),
        ],
      ),
    );
  }
}

/// The header line with one or more units ticked: the same 52 px, tinted like
/// the ticked rows. `N selected` takes the summary's place (with one unit,
/// its model and IP take the description's), `Clear` and the tonal
/// `Configure` stay at the right end, one rect whatever the count: the labels
/// never change. It opens the single dialog for one unit, the bulk one for
/// more.
class _SelectionBar extends StatefulWidget {
  const _SelectionBar({
    required this.count,
    required this.unit,
    required this.configureFocus,
    required this.activationGuard,
    required this.onClear,
    required this.onConfigure,
  });

  final int count;

  /// The ticked unit when exactly one is ticked.
  final EasyntDevice? unit;
  final FocusNode configureFocus;
  final ActivationKeyGuard activationGuard;
  final VoidCallback onClear;
  final VoidCallback onConfigure;

  @override
  State<_SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends State<_SelectionBar> {
  final _clearFocus = FocusNode(debugLabel: 'network selection clear');

  @override
  void dispose() {
    _clearFocus.dispose();
    super.dispose();
  }

  // No fade when the bar comes or goes, so no button animates its colour in.
  // The shared focus ring is the one focus look, so the face stays as it is
  // on focus; null for every other state falls back to the theme's own hover
  // and pressed overlays.
  static final _style = ButtonStyle(
    animationDuration: Duration.zero,
    // The theme's compact density would take 8 px off the 32.
    visualDensity: VisualDensity.standard,
    minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
    overlayColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.focused) ? Colors.transparent : null,
    ),
  );

  static ButtonStyle _padded(double horizontal) => _style.copyWith(
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: horizontal),
    ),
  );

  /// The ring goes around the 32 px face, inside the 52 px line, so the
  /// button keeps its rect.
  Widget _ringed(FocusNode node, Widget button) => ListenableBuilder(
    listenable: node,
    builder: (context, child) => FocusRing(
      focused: node.hasFocus,
      outside: true,
      distance: 2,
      radius: 16,
      child: child!,
    ),
    child: button,
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final device = widget.unit;
    return ColoredBox(
      key: const ValueKey('network-selection-bar'),
      color: networkSelectedFill(cs),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
        child: Row(
          children: [
            Icon(Icons.check_box, size: 18, color: cs.primary),
            const SizedBox(width: 10),
            Text('${widget.count} selected', style: t.cardTitle),
            const SizedBox(width: 10),
            // Always here, so Clear and Configure sit at the same place for
            // one unit and for several.
            Expanded(
              child: device == null
                  ? const SizedBox.shrink()
                  : Text.rich(
                      TextSpan(
                        text: '${device.model} (',
                        children: [
                          TextSpan(
                            text: device.ipAddress ?? '-',
                            style: t.monoSmall,
                          ),
                          const TextSpan(text: ')'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.description,
                    ),
            ),
            const SizedBox(width: 12),
            CustomTooltip(
              message: 'Clear selection',
              child: _ringed(
                _clearFocus,
                TextButton(
                  key: const ValueKey('network-clear-selection'),
                  focusNode: _clearFocus,
                  style: _padded(12),
                  onPressed: widget.onClear,
                  child: const Text('Clear'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ActivationKeyGuarded(
              guard: widget.activationGuard,
              child: _ringed(
                widget.configureFocus,
                FilledButton.tonalIcon(
                  key: const ValueKey('network-configure'),
                  focusNode: widget.configureFocus,
                  style: _padded(14),
                  onPressed: widget.onConfigure,
                  icon: const Icon(Icons.tune, size: 16),
                  label: const Text('Configure'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `3 not set up`: an amber chip that ticks exactly the units without a
/// login that can be picked. A null [onPressed] builds it disabled: neutral
/// fill, dimmed label and dot, no click, hover or focus. Keyboard focus is
/// the shared ring around the chip.
class _NotSetUpChip extends StatelessWidget {
  const _NotSetUpChip({required this.count, required this.onPressed});

  final int count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final sc = AppStatusColors.of(context);
    final t = AppText.of(context);
    final enabled = onPressed != null;
    final color = enabled ? sc.warning : t.disabled;
    final content = SizedBox(
      height: 28,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Text('$count not set up', style: t.label.copyWith(color: color)),
          ],
        ),
      ),
    );
    return CustomTooltip(
      message: enabled
          ? 'Select the units that are not set up'
          : kNetworkSetupUnavailableTip,
      // Outside the Material: its own clip would cut the ring drawn on it.
      child: RingFocus(
        radius: 14,
        child: Material(
          key: const ValueKey('network-not-set-up-chip'),
          color: enabled
              ? sc.warningContainer
              : DialogSurfaces.of(context).soft,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: enabled
              ? InkWell(
                  onTap: onPressed,
                  // No ink and no press highlight: a click that changes
                  // nothing visible must not flash. Hover stays; the ring is
                  // the keyboard focus look.
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: Colors.transparent,
                  focusColor: Colors.transparent,
                  child: content,
                )
              : content,
        ),
      ),
    );
  }
}

/// A 3 px slot under the header: the countdown bar while scanning, a hairline
/// after, so the table never moves when a scan starts or ends.
class _ProgressSlot extends StatelessWidget {
  const _ProgressSlot({required this.scanning, required this.elapsedMs});

  final bool scanning;
  final ValueListenable<int> elapsedMs;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 3,
      child: scanning
          ? ValueListenableBuilder<int>(
              valueListenable: elapsedMs,
              builder: (context, ms, _) => LinearProgressIndicator(
                value: (ms / kEasyntDiscoveryWait.inMilliseconds).clamp(
                  0.0,
                  1.0,
                ),
                minHeight: 3,
                borderRadius: BorderRadius.zero,
                backgroundColor: cs.outlineVariant,
              ),
            )
          : Align(
              alignment: Alignment.bottomCenter,
              child: Divider(height: 1, thickness: 1, color: cs.outlineVariant),
            ),
    );
  }
}

/// Said once, in the card, when every unit that answered is on another subnet.
class _NoticeStrip extends StatelessWidget {
  const _NoticeStrip({required this.stripKey, required this.text});

  /// The key of the strip's box, so a test can measure it.
  final Key stripKey;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    // Information, not state: a neutral fill, so blue stays for what is
    // selected.
    return Container(
      key: stripKey,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline, size: 16, color: t.secondary),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: t.description.copyWith(color: t.primary, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.title,
    required this.text,
    this.icon = Icons.wifi_off,
  });

  final String title;
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DialogIconTile(icon, size: 52, muted: true),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: t.body.copyWith(
                fontWeight: FontWeight.w600,
                color: t.secondary,
              ),
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: t.description,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
