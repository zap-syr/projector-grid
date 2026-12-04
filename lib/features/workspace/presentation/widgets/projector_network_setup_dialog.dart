import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/easynt_service.dart';
import '../../domain/easynt_device.dart';
import '../../domain/easynt_table.dart';
import '../providers/app_settings_provider.dart';
import '../providers/easynt_service_provider.dart';
import 'add_projector/discover_tab.dart';
import 'common/app_dropdown.dart';
import 'common/dialog_parts.dart';
import 'common/skeleton.dart';
import 'dialog_title_bar.dart';
import 'network_setup/easynt_bulk_configure_dialog.dart';
import 'network_setup/easynt_configure_dialog.dart';
import 'network_setup/network_setup_results.dart';
import 'network_setup/network_setup_scan_button.dart';

/// Tools, Projector Network Setup: finds the projectors on a network by their
/// own broadcast reply, whatever IP they have, and lists them with their
/// network and account state. A row's pencil opens Configure projector.
///
/// A scan starts on its own when the dialog opens, on the interface picked
/// last time or else the first; the scan state lives here, like Discover's.
class ProjectorNetworkSetupDialog extends ConsumerStatefulWidget {
  const ProjectorNetworkSetupDialog({
    super.key,
    this.loadInterfaces = listNetInterfaces,
  });

  /// The machine's network interfaces; tests pass their own.
  final Future<List<NetInterface>> Function() loadInterfaces;

  @override
  ConsumerState<ProjectorNetworkSetupDialog> createState() =>
      _ProjectorNetworkSetupDialogState();
}

class _ProjectorNetworkSetupDialogState
    extends ConsumerState<ProjectorNetworkSetupDialog> {
  static const _tick = Duration(milliseconds: 100);

  /// Null while the list loads, or when it could not be read.
  List<NetInterface>? _interfaces;
  String? _address;

  /// Why the list could not be read; Scan tries again.
  String? _interfaceError;

  /// The address of the running or last scan.
  String? _scannedAddress;
  var _phase = NetworkScanPhase.idle;
  String? _error;
  StreamSubscription<EasyntDevice>? _scan;
  Timer? _ticker;
  final _elapsed = ValueNotifier<int>(0);

  /// What answered, by MAC (a unit answers once per scan).
  final Map<String, EasyntDevice> _found = {};
  final Set<String> _selected = {};

  var _scannedOnce = false;

  /// Stop was pressed while the interface list was still loading.
  var _loadStopped = false;

  /// True for the double-click interval after the scan button changed its
  /// label, so a double click does one thing: the second press would
  /// otherwise land on the button's other action.
  var _pressLocked = false;
  Timer? _pressLock;

  @override
  void initState() {
    super.initState();
    _loadInterfaces();
  }

  @override
  void dispose() {
    _scan?.cancel();
    _ticker?.cancel();
    _pressLock?.cancel();
    _elapsed.dispose();
    super.dispose();
  }

  void _lockPress() {
    _pressLocked = true;
    _pressLock?.cancel();
    _pressLock = Timer(kDoubleTapTimeout, () => _pressLocked = false);
  }

  Future<void> _loadInterfaces() async {
    final List<NetInterface> interfaces;
    try {
      interfaces = await widget.loadInterfaces();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _interfaceError = _message(e);
        _loadStopped = false;
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _interfaces = interfaces;
      _interfaceError = null;
      // The adapter picked last time, if it is still there; otherwise the
      // first one, leaving the remembered address for a later launch.
      final remembered = ref.read(appSettingsProvider).networkSetupInterface;
      _address = interfaces.any((i) => i.address == remembered)
          ? remembered
          : interfaces.firstOrNull?.address;
    });
    if (_loadStopped) {
      // Stop was pressed while the list was loading: no scan after all.
      _loadStopped = false;
      final address = _address;
      if (address != null) {
        _lockPress();
        setState(() {
          _scannedAddress = address;
          _scannedOnce = true;
          _phase = NetworkScanPhase.stopped;
        });
      }
      return;
    }
    // Discovery only reads, so it starts without a click.
    _startScan();
  }

  /// Scan, Stop and Scan again are one button.
  void _onScanPressed() {
    if (_pressLocked) return;
    if (_loading) {
      _loadStopped = true;
    } else if (_phase == NetworkScanPhase.scanning) {
      _stopScan();
    } else if (_noNetwork) {
      // A cable plugged in, an adapter turned on: read the list again.
      setState(() {
        _interfaceError = null;
        _interfaces = null;
      });
      _loadInterfaces();
    } else {
      _startScan();
    }
  }

  void _startScan() {
    final address = _address;
    if (address == null) return;
    _scan?.cancel();
    _ticker?.cancel();
    _lockPress();
    setState(() {
      _scannedAddress = address;
      _scannedOnce = true;
      _phase = NetworkScanPhase.scanning;
      _error = null;
      _found.clear();
      _selected.clear();
      _elapsed.value = 0;
    });
    _ticker = Timer.periodic(_tick, (timer) {
      _elapsed.value += _tick.inMilliseconds;
      if (_elapsed.value >= kEasyntDiscoveryWait.inMilliseconds) {
        timer.cancel();
      }
    });
    _scan = ref
        .read(easyntServiceProvider)
        .discover(interfaceAddress: address)
        .listen(
          (device) {
            if (!mounted) return;
            setState(() => _found[device.mac] = device);
          },
          onError: (Object e) {
            if (!mounted) return;
            _scan?.cancel();
            _end(NetworkScanPhase.failed, error: _message(e));
          },
          onDone: () {
            if (!mounted) return;
            _end(NetworkScanPhase.done);
          },
        );
  }

  /// Keeps what was found; the service closes its socket on cancel. Stopped
  /// before any reply, the scan cannot say that nothing answered.
  void _stopScan() {
    _scan?.cancel();
    _end(_found.isEmpty ? NetworkScanPhase.stopped : NetworkScanPhase.done);
  }

  void _end(NetworkScanPhase phase, {String? error}) {
    _scan = null;
    _ticker?.cancel();
    _lockPress();
    setState(() {
      _phase = phase;
      _error = error;
    });
  }

  static String _message(Object e) {
    if (e is SocketException) {
      final os = e.osError?.message ?? '';
      return os.isNotEmpty ? os : e.message;
    }
    return '$e';
  }

  void _pickInterface(String address) {
    // The dropdown reports a pick of the entry already chosen too.
    if (address == _address) return;
    setState(() => _address = address);
    ref.read(appSettingsProvider.notifier).setNetworkSetupInterface(address);
    _startScan();
  }

  List<EasyntDevice> get _devices => _found.values.toList();

  /// A running scan goes on behind the sub-dialog. A verified SET brings the
  /// unit's fresh reply, which replaces its row where it is (the selection is
  /// by MAC, so it stays); a SET that applied but was not seen again starts a
  /// new scan.
  Future<void> _configure(EasyntDevice device) async {
    final address = _scannedAddress;
    if (address == null) return;
    final result = await EasyntConfigureDialog.show(
      context,
      device: device,
      interfaceAddress: address,
    );
    if (!mounted || result == null) return;
    final fresh = result.device;
    if (fresh != null) {
      setState(() => _replace(fresh));
    } else if (result.rescan) {
      _startScan();
    }
  }

  /// Puts [fresh] where its unit's row is (found by MAC, so the selection,
  /// which is by MAC too, stays).
  void _replace(EasyntDevice fresh) {
    final key = _found.keys.firstWhere(
      (mac) => mac.toUpperCase() == fresh.mac.toUpperCase(),
      orElse: () => '',
    );
    if (key.isNotEmpty) _found[key] = fresh;
  }

  /// `Configure (N)`: the ticked units, in table order, through the bulk form
  /// and its result. A running scan goes on behind them. The confirmed units'
  /// rows take their fresh replies; a unit that may have changed without
  /// being confirmed starts a new scan.
  Future<void> _configureSelected() async {
    final address = _scannedAddress;
    if (address == null) return;
    final ticked = sortEasyntDevices([
      for (final d in _devices)
        if (_selected.contains(d.mac) && isSelectable(d)) d,
    ], address);
    if (ticked.isEmpty) return;
    final result = await EasyntBulkConfigureDialog.run(
      context,
      devices: ticked,
      interfaceAddress: address,
    );
    if (!mounted || result == null) return;
    if (result.rescan) {
      _startScan();
    } else {
      setState(() => result.devices.forEach(_replace));
    }
  }

  void _toggle(String mac, bool on) =>
      setState(() => on ? _selected.add(mac) : _selected.remove(mac));

  void _toggleAll(bool on) => setState(() {
    _selected.clear();
    if (on) _selected.addAll(selectableMacs(_devices));
  });

  void _selectNotSetUp() => setState(() {
    _selected
      ..clear()
      ..addAll(notSetUpSelectableMacs(_devices));
  });

  /// No interface to scan on: none is active, or the list could not be read.
  bool get _noNetwork =>
      _interfaceError != null || (_interfaces?.isEmpty ?? false);

  /// The interface list is being read. The dialog already looks like a scan
  /// that has begun, so nothing flips when the list arrives and the scan
  /// starts.
  bool get _loading => _interfaces == null && _interfaceError == null;

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    final address = _scannedAddress;
    final notice = _phase == NetworkScanPhase.done && address != null
        ? otherSubnetNotice(devices, address)
        : null;
    final addable = address == null
        ? <String>{}
        : addableMacs(devices, _selected, address);
    // Nothing ticked yet: the notice says what to do first. Once units are
    // ticked the footer says how many of them can go into the project.
    final Widget? message = notice != null && _selected.isEmpty
        ? Text(notice.footer)
        : devices.isNotEmpty
        ? Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${_selected.length}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      ' selected${selectionTail(_selected.length, addable.length)}',
                ),
              ],
            ),
          )
        : _phase == NetworkScanPhase.scanning || _loading
        ? const Text('Listening for replies')
        : null;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          key: const ValueKey('network-setup-dialog'),
          width: math.min(1020, constraints.maxWidth),
          height: math.min(700, constraints.maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const DialogTitleBar(
                icon: Icons.language,
                title: 'Projector Network Setup',
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _networkRow(context),
                      const SizedBox(height: 16),
                      Expanded(
                        child: NetworkSetupResults(
                          phase: _noNetwork
                              ? NetworkScanPhase.noNetwork
                              : _loading
                              ? NetworkScanPhase.scanning
                              : _phase,
                          devices: devices,
                          interfaceAddress: address,
                          error: _error,
                          elapsedMs: _elapsed,
                          selected: _selected,
                          onToggle: _toggle,
                          onToggleAll: _toggleAll,
                          onSelectNotSetUp: _selectNotSetUp,
                          onConfigure: _configure,
                          onConfigureSelected: _configureSelected,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              DialogFooter(
                message: message,
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                  // Wired up with the Configure dialog; shown now so nothing
                  // moves when it is.
                  FilledButton.icon(
                    key: const ValueKey('network-add-selected'),
                    onPressed: null,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add selected'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _networkRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final interfaces = _interfaces;
    final interfaceError = _interfaceError;
    Widget warning(String text) => SizedBox(
      height: dialogFieldHeight,
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cs.error),
            ),
          ),
        ],
      ),
    );
    final Widget network;
    if (interfaceError != null) {
      network = warning('Could not list network interfaces: $interfaceError');
    } else if (interfaces == null) {
      // The field's own size, so it fills in place when the list arrives.
      network = const Skeleton(
        key: ValueKey('network-setup-network-loading'),
        height: dialogFieldHeight,
        radius: 10,
      );
    } else if (interfaces.isEmpty) {
      network = warning('No active network interfaces found');
    } else {
      network = AppDropdown<String>(
        key: const ValueKey('network-setup-network'),
        value: _address,
        items: [
          for (final i in interfaces)
            AppDropdownItem(
              value: i.address,
              label: '${i.name} (${i.address})',
              menuTitle: i.name,
              detail: i.address,
            ),
        ],
        onChanged: _pickInterface,
      );
    }
    final scanning = _phase == NetworkScanPhase.scanning || _loading;
    return Row(
      key: const ValueKey('network-setup-header'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: LabeledField(label: 'Network', child: network),
        ),
        const SizedBox(width: 12),
        NetworkSetupScanButton(
          action: scanning
              ? NetworkScanAction.stop
              : _scannedOnce
              ? NetworkScanAction.again
              : NetworkScanAction.scan,
          onPressed: scanning || _noNetwork || _address != null
              ? _onScanPressed
              : null,
        ),
      ],
    );
  }
}
