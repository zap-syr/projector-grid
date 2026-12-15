import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/easynt_service.dart';
import '../../domain/easynt_add_rules.dart';
import '../../domain/easynt_device.dart';
import '../../domain/easynt_packets.dart';
import '../../domain/easynt_table.dart';
import '../../domain/network_setup_selection.dart';
import '../../domain/projector_node.dart';
import '../providers/app_settings_provider.dart';
import '../providers/device_setup_account_provider.dart';
import '../providers/easynt_service_provider.dart';
import '../providers/workspace_provider.dart';
import 'add_projector/discover_tab.dart';
import 'common/app_dropdown.dart';
import 'common/dialog_parts.dart';
import 'common/focus_ring.dart';
import 'common/list_selection_controller.dart';
import 'common/ring_focus.dart';
import 'common/skeleton.dart';
import 'dialog_title_bar.dart';
import 'network_setup/activation_key_guard.dart';
import 'network_setup/easynt_add_dialog.dart';
import 'network_setup/easynt_bulk_configure_dialog.dart';
import 'network_setup/easynt_configure_dialog.dart';
import 'network_setup/network_setup_results.dart';
import 'network_setup/network_setup_scan_button.dart';
import 'network_setup/press_lock.dart';

/// The project's IPs as one string, for `select`: a set would never compare
/// equal and rebuild the dialog on every telemetry tick.
String _projectIpsKey(List<ProjectorNode> nodes) =>
    (nodes.map((n) => n.ipAddress).toList()..sort()).join(',');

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

  /// The ticked rows (by MAC) and the Shift anchor.
  final _sel = ListSelectionController();
  Set<String> get _selected => _sel.selected;

  /// The logins this session set on units and the unit confirmed, by upper
  /// case MAC: what Add selected uses for them. In memory only, dropped with
  /// the dialog, never logged and never saved except as an added node's login.
  final Map<String, EasyntAccount> _setJustNow = {};

  var _scannedOnce = false;

  /// Stop was pressed while the interface list was still loading.
  var _loadStopped = false;

  /// True for the double-click interval after the scan button changed its
  /// label, so a double click does one thing: the second press would
  /// otherwise land on the button's other action.
  var _pressLocked = false;
  Timer? _pressLock;

  /// The selection bar's Configure takes the focus now and then (after the
  /// not set up chip from the keyboard, after a Configure dialog closes), and
  /// the table's header checkbox when Clear goes. The guard keeps a key still
  /// held from pressing what takes the focus.
  final _configureFocus = FocusNode(debugLabel: 'network setup configure');
  final _headerCheckFocus = FocusNode(debugLabel: 'network setup select all');
  final _guard = ActivationKeyGuard();

  /// Locked for a double-click interval after the bar appears: Configure comes
  /// up where the chip was, and the second click of a double click on the
  /// chip must not open the dialog.
  final _barLock = PressLock();

  @override
  void initState() {
    super.initState();
    _guard.attach();
    _loadInterfaces();
  }

  @override
  void dispose() {
    _scan?.cancel();
    _ticker?.cancel();
    _pressLock?.cancel();
    _barLock.dispose();
    _guard.detach();
    _configureFocus.dispose();
    _headerCheckFocus.dispose();
    _sel.dispose();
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
      _sel.reset();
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
  ///
  /// [fromBar] is the selection bar's Configure: when the keyboard pressed it,
  /// the focus comes back to it once the dialog has closed.
  Future<void> _configure(EasyntDevice device, {bool fromBar = false}) async {
    final address = _scannedAddress;
    if (address == null) return;
    final refocus = fromBar && FocusRing.keyboardDriven;
    final result = await EasyntConfigureDialog.show(
      context,
      device: device,
      interfaceAddress: address,
      foundUnits: _devices,
    );
    if (!mounted) return;
    _guard.recordEscape();
    if (result != null) {
      _rememberLogins(
        confirmed: {
          if (result.account != null) addMacKey(device.mac): result.account!,
        },
        uncertain: {if (result.accountUncertain) addMacKey(device.mac)},
      );
      final fresh = result.device;
      if (fresh != null) {
        setState(() => _replace(fresh));
      } else if (result.rescan) {
        _startScan();
      }
    }
    if (refocus) _focusConfigure();
  }

  /// Moves the focus to the bar's Configure once the frame that shows it has
  /// been laid out; nothing when the bar is not there (a new scan cleared the
  /// selection).
  void _focusConfigure() {
    // The key that led here may still be down.
    _guard.record();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _configureFocus.context != null) {
        _configureFocus.requestFocus();
      }
    });
  }

  /// The bar's Configure: the single dialog for one ticked unit, as its row's
  /// pencil opens it, the bulk one for more.
  void _onBarConfigure() {
    if (_barLock.locked) return;
    final ticked = _devices.where((d) => _selected.contains(d.mac)).toList();
    if (ticked.length == 1) {
      _configure(ticked.single, fromBar: true);
    } else {
      _configureSelected(fromBar: true);
    }
  }

  /// Puts [fresh] where its unit's row is (found by MAC, so the selection,
  /// which is by MAC too, stays). The unit keeps the MAC spelling the row and
  /// the selection already use, whatever case the reply gave it.
  void _replace(EasyntDevice fresh) {
    final key = _found.keys.firstWhere(
      (mac) => addMacKey(mac) == addMacKey(fresh.mac),
      orElse: () => '',
    );
    if (key.isNotEmpty) _found[key] = fresh.copyWith(mac: key);
  }

  /// The bar's Configure for two or more units: the ticked units, in table
  /// order, through the bulk form and its result. A running scan goes on
  /// behind them. The confirmed units' rows take their fresh replies; a unit
  /// that may have changed without being confirmed starts a new scan. The
  /// selection stays. [fromBar] as for [_configure].
  Future<void> _configureSelected({bool fromBar = false}) async {
    final address = _scannedAddress;
    if (address == null) return;
    final ticked = sortEasyntDevices([
      for (final d in _devices)
        if (_selected.contains(d.mac) &&
            isSelectable(d, setupAvailable: _setupAvailable))
          d,
    ], address);
    if (ticked.isEmpty) return;
    final refocus = fromBar && FocusRing.keyboardDriven;
    final result = await EasyntBulkConfigureDialog.run(
      context,
      devices: ticked,
      interfaceAddress: address,
      foundUnits: _devices,
    );
    if (!mounted) return;
    _guard.recordEscape();
    if (result != null) {
      _rememberLogins(confirmed: result.accounts, uncertain: result.uncertain);
      if (result.rescan) {
        _startScan();
      } else {
        setState(() => result.devices.forEach(_replace));
      }
    }
    if (refocus) _focusConfigure();
  }

  /// Keeps the logins units confirmed this session, and forgets one for a
  /// unit that was sent a new login and did not confirm it: what is kept for
  /// it may no longer be its login.
  void _rememberLogins({
    required Map<String, EasyntAccount> confirmed,
    required Set<String> uncertain,
  }) {
    _setJustNow.removeWhere((mac, _) => uncertain.contains(mac));
    _setJustNow.addAll(confirmed);
  }

  /// `Add selected`: the ticked units that can be added go through the Add
  /// dialog. The units it put into the project leave the selection.
  Future<void> _addSelected() async {
    final address = _scannedAddress;
    if (address == null) return;
    final macs = addableMacs(
      _devices,
      _selected,
      address,
      setupAvailable: _setupAvailable,
    );
    final units = sortEasyntDevices([
      for (final d in _devices)
        if (macs.contains(d.mac)) d,
    ], address);
    if (units.isEmpty) return;
    final added = await EasyntAddDialog.show(
      context,
      devices: units,
      setJustNow: Map.of(_setJustNow),
    );
    if (!mounted) return;
    _guard.recordEscape();
    if (added == null || added.isEmpty) return;
    setState(
      () => _sel.removeAll([
        for (final mac in _selected)
          if (added.contains(addMacKey(mac))) mac,
      ]),
    );
  }

  /// The rows' MACs as the table lists them, for a Shift range.
  List<String> _tableOrder(String address) => [
    for (final d in sortEasyntDevices(_devices, address)) d.mac,
  ];

  /// Applies a change of the selection. The bar comes up where the not set up
  /// chip was, so for a double-click interval after it appears its Configure
  /// takes no press: the second click of a double click must not reach it.
  /// A key does not double click, so the keyboard is not held up.
  void _changeSelection(VoidCallback change) {
    final had = _selected.isNotEmpty;
    final byKey = FocusRing.keyboardDriven;
    setState(change);
    if (!had && _selected.isNotEmpty && !byKey) _barLock.lock();
  }

  /// A click or Space on a row; [range] is Shift.
  void _onRowTap(String mac, bool range, {bool byKey = false}) {
    final address = _scannedAddress;
    if (address == null) return;
    _changeSelection(
      () => _sel.tap(
        order: _tableOrder(address),
        tickable: selectableMacs(_devices, setupAvailable: _setupAvailable),
        id: mac,
        range: range,
        byKey: byKey,
      ),
    );
  }

  void _toggleAll() => _changeSelection(
    () => _sel.toggleHeader(
      selectableMacs(_devices, setupAvailable: _setupAvailable),
    ),
  );

  void _selectAll() => _changeSelection(
    () => _sel.selectAll(
      selectableMacs(_devices, setupAvailable: _setupAvailable),
    ),
  );

  void _clearSelection() => setState(_sel.clear);

  /// The bar's Clear. From the keyboard the focus goes to the table's header
  /// checkbox, the selection's own control, as the bar it was on is gone.
  void _clearFromBar() {
    final byKey = FocusRing.keyboardDriven;
    _clearSelection();
    if (!byKey) return;
    _guard.record();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _headerCheckFocus.context != null) {
        _headerCheckFocus.requestFocus();
      }
    });
  }

  /// A header menu line: the selection becomes exactly what it counts.
  void _pickFilter(NetworkSelectFilter filter) {
    final address = _scannedAddress;
    if (address == null) return;
    _changeSelection(
      () => _sel.pick(
        networkFilterMacs(
          filter,
          _devices,
          address,
          _projectIps(),
          setupAvailable: _setupAvailable,
        ),
      ),
    );
  }

  /// The amber chip: one click ticks exactly the units it counts. It leaves
  /// with the selection it makes, so from the keyboard the focus moves to the
  /// bar's Configure, the next step.
  void _selectNotSetUp() {
    final byKey = FocusRing.keyboardDriven;
    _changeSelection(
      () => _sel.pick(
        notSetUpSelectableMacs(_devices, setupAvailable: _setupAvailable),
        fromMenu: false,
      ),
    );
    if (byKey && _selected.isNotEmpty) _focusConfigure();
  }

  /// Whether this build can set up projectors that are not set up yet.
  bool get _setupAvailable => ref.read(deviceSetupAccountProvider) != null;

  Set<String> _projectIps() => {
    for (final n in ref.read(workspaceProvider)) n.ipAddress,
  };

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
    final setupAvailable = ref.watch(deviceSetupAccountProvider) != null;
    final notice = _phase == NetworkScanPhase.done && address != null
        ? otherSubnetNotice(devices, address, setupAvailable: setupAvailable)
        : null;
    // The units the Add dialog lists, and how many of them it will add: the
    // project's IPs are watched so the count follows an add or an undo. The
    // joined string compares by value, so a telemetry tick does not rebuild.
    ref.watch(workspaceProvider.select(_projectIpsKey));
    final projectIps = _projectIps();
    final filterSets = networkFilterSets(
      devices,
      address ?? '',
      projectIps,
      setupAvailable: setupAvailable,
    );
    final listedMacs = address == null
        ? <String>{}
        : addableMacs(
            devices,
            _selected,
            address,
            setupAvailable: setupAvailable,
          );
    final listed = [
      for (final d in devices)
        if (listedMacs.contains(d.mac)) d,
    ];
    final addableCount = addableUnitCount(listed, projectIps);
    // Nothing ticked yet: the notice says what to do first. Once units are
    // ticked the footer says how many of them can go into the project.
    final Widget? message = notice != null && _selected.isEmpty
        ? Text(notice.footer)
        : devices.isNotEmpty
        ? Text(
            selectionFooter(selected: _selected.length, addable: addableCount),
          )
        : _phase == NetworkScanPhase.scanning || _loading
        ? const Text('Listening for replies')
        : null;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onDialogKey,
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
                            setupAvailable: setupAvailable,
                            filterSets: filterSets,
                            onTap: _onRowTap,
                            onToggleAll: _toggleAll,
                            onPickFilter: _pickFilter,
                            onClear: _clearSelection,
                            onSelectAll: _selectAll,
                            onSelectNotSetUp: _selectNotSetUp,
                            onConfigure: _configure,
                            onConfigureSelected: _onBarConfigure,
                            onClearFromBar: _clearFromBar,
                            configureFocus: _configureFocus,
                            headerCheckFocus: _headerCheckFocus,
                            activationGuard: _guard,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DialogFooter(
                  message: message,
                  actions: [
                    RingFocus(
                      radius: RingFocus.buttonRadius,
                      child: TextButton(
                        style: RingFocus.style(),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ),
                    RingFocus(
                      radius: RingFocus.buttonRadius,
                      child: FilledButton.icon(
                        key: const ValueKey('network-add-selected'),
                        style: RingFocus.style(),
                        onPressed: addableCount == 0 ? null : _addSelected,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add selected'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The Escape that closed a child dialog is still down when the focus comes
  /// back here: its repeats would close this dialog too. They stop here until
  /// the key is let go; a new press passes.
  KeyEventResult _onDialogKey(FocusNode node, KeyEvent event) =>
      event.logicalKey == LogicalKeyboardKey.escape && _guard.escapeHeld
      ? KeyEventResult.handled
      : KeyEventResult.ignored;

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
