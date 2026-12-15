import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/discover_selection.dart';
import '../../../domain/ip_input.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/protocol_service_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import '../common/list_selection_controller.dart';
import '../common/ring_focus.dart';
import '../projector_form/port_field.dart';
import '../projector_form/projector_login_card.dart';
import 'add_tab_shared.dart';
import 'discover_results.dart';

/// A network interface Discover can sweep: its name and IPv4 address.
typedef NetInterface = ({String name, String address});

Future<List<NetInterface>> listNetInterfaces() async {
  final interfaces = await NetworkInterface.list(
    includeLoopback: false,
    includeLinkLocal: false,
    type: InternetAddressType.IPv4,
  );
  return [
    for (final i in interfaces)
      if (i.addresses.isNotEmpty)
        (name: i.name, address: i.addresses.first.address),
  ];
}

/// Add Projectors, a sweep of the chosen interface's /24. Starts on its own
/// the first time the tab opens; the login goes with it so each projector
/// can say whether it takes that login. The interface starts on the one
/// remembered from the last pick (also used by Network Setup), else the first.
class DiscoverTab extends ConsumerStatefulWidget {
  const DiscoverTab({
    super.key,
    required this.existingIps,
    required this.login,
    required this.loadInterfaces,
    required this.onAdd,
  });

  final Set<String> existingIps;
  final AddLogin login;
  final Future<List<NetInterface>> Function() loadInterfaces;
  final AddProjectorsCallback onAdd;

  @override
  ConsumerState<DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends ConsumerState<DiscoverTab> {
  final _port = TextEditingController(text: '$defaultNtcontrolPort');

  /// Null while the list loads.
  List<NetInterface>? _interfaces;
  String? _address;

  StreamSubscription<Map<String, dynamic>>? _scan;

  /// The /24 of the last scan (`192.168.0`), null before the first.
  String? _scannedSubnet;
  int _scannedPort = defaultNtcontrolPort;

  /// The login the scan probed with: its statuses only hold for that login.
  ({String login, String password})? _scannedLogin;
  final List<DiscoveredProjector> _found = [];

  /// The ticked projectors (by IP) and the Shift anchor.
  final _sel = ListSelectionController();
  Set<String> get _selected => _sel.selected;

  bool get _scanning => _scan != null;

  @override
  void initState() {
    super.initState();
    _port.addListener(() => setState(() {}));
    _loadInterfaces();
  }

  @override
  void dispose() {
    _scan?.cancel();
    _sel.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _loadInterfaces() async {
    final interfaces = await widget.loadInterfaces();
    if (!mounted) return;
    // The adapter picked last time (shared with Network Setup), if it is
    // still there; otherwise the first one, leaving the stored address alone.
    final remembered = ref.read(appSettingsProvider).networkSetupInterface;
    setState(() {
      _interfaces = interfaces;
      _address = interfaces.any((i) => i.address == remembered)
          ? remembered
          : interfaces.firstOrNull?.address;
    });
  }

  void _startScan() {
    final address = _address;
    final port = parsePort(_port.text);
    if (address == null || port == null) return;
    _scan?.cancel();
    final subnet = _subnetOf(address)!;
    final login = (
      login: widget.login.login.text,
      password: widget.login.password.text,
    );
    setState(() {
      _scannedSubnet = subnet;
      _scannedPort = port;
      _scannedLogin = login;
      _found.clear();
      _sel.reset();
    });
    _scan = ref
        .read(protocolServiceProvider)
        .scanNetwork(subnet, port, login: login.login, password: login.password)
        .listen(
          (result) {
            if (!mounted) return;
            final p = DiscoveredProjector.fromScan(result);
            setState(() {
              _found.add(p);
              // A new projector starts ticked as the scan finds it, until the
              // user changes the selection during this scan.
              if (!widget.existingIps.contains(p.ip)) _sel.addFound(p.ip);
            });
          },
          onDone: () {
            if (mounted) setState(() => _scan = null);
          },
        );
  }

  void _stopScan() {
    _scan?.cancel();
    setState(() => _scan = null);
  }

  List<DiscoveredProjector> get _newFound => [
    for (final p in _found)
      if (!widget.existingIps.contains(p.ip)) p,
  ];

  List<FoundUnit> get _foundUnits => [
    for (final p in _found) (ip: p.ip, status: p.status),
  ];

  Set<String> get _tickable => discoverFilterIps(
    DiscoverSelectFilter.all,
    _foundUnits,
    widget.existingIps,
  );

  void _onRowTap(String ip, bool range, {bool byKey = false}) => setState(
    () => _sel.tap(
      order: [for (final p in _found) p.ip],
      tickable: _tickable,
      id: ip,
      range: range,
      byKey: byKey,
    ),
  );

  void _pickFilter(DiscoverSelectFilter filter) => setState(
    () => _sel.pick(discoverFilterIps(filter, _foundUnits, widget.existingIps)),
  );

  void _submit() {
    final picked = [
      for (final p in _newFound)
        if (_selected.contains(p.ip)) p,
    ];
    if (picked.isEmpty) return;
    // A login edited after the scan makes its statuses stale ("Wrong login"
    // fixed, or a good one mistyped): add as not yet probed so the
    // workspace checks each projector again with the login it now has.
    final loginUnchanged =
        _scannedLogin ==
        (login: widget.login.login.text, password: widget.login.password.text);
    widget.onAdd([
      for (final p in picked)
        widget.login.config(
          p.ip,
          _scannedPort,
          name: p.name,
          status: loginUnchanged ? p.status.scanStatus : 'offline',
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final newCount = _newFound.length;
    final selectedCount = _selected.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: addTabPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _networkRow(context),
                const SizedBox(height: addTabLoginGap),
                CompactProjectorLogin(
                  login: widget.login.login,
                  password: widget.login.password,
                  lastUsed: widget.login.lastUsed,
                ),
                const SizedBox(height: addTabSectionGap),
                Expanded(
                  child: DiscoverResults(
                    subnet: _scannedSubnet,
                    scanning: _scanning,
                    found: _found,
                    existingIps: widget.existingIps,
                    selected: _selected,
                    filterSets: discoverFilterSets(
                      _foundUnits,
                      widget.existingIps,
                    ),
                    onTap: _onRowTap,
                    onToggleAll: () =>
                        setState(() => _sel.toggleHeader(_tickable)),
                    onPickFilter: _pickFilter,
                    onClear: () => setState(_sel.clear),
                    onSelectAll: () =>
                        setState(() => _sel.selectAll(_tickable)),
                    targetSubnet: _subnetOf(_address),
                    action: _scanButton(),
                  ),
                ),
              ],
            ),
          ),
        ),
        DialogFooter(
          message: newCount == 0
              ? null
              : Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$selectedCount',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: ' of $newCount new selected'),
                    ],
                  ),
                ),
          actionLabel: addManyLabel,
          widestActionLabel: addManyLabel,
          actionIcon: Icons.add,
          onAction: selectedCount > 0 && !_scanning ? _submit : null,
        ),
      ],
    );
  }

  Widget _networkRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final interfaces = _interfaces;
    final Widget network;
    if (interfaces == null) {
      network = const SizedBox(height: 40);
    } else if (interfaces.isEmpty) {
      network = SizedBox(
        height: 40,
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'No active network interfaces found',
                style: TextStyle(color: cs.error),
              ),
            ),
          ],
        ),
      );
    } else {
      network = AppDropdown<String>(
        key: const ValueKey('discover-network'),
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
        onChanged: (a) {
          setState(() => _address = a);
          ref.read(appSettingsProvider.notifier).setNetworkSetupInterface(a);
        },
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          // The empty help line keeps this row as tall as on the other
          // tabs, and a Port error from shifting the results card.
          child: LabeledField(
            label: 'Network',
            help: const FieldHelp(''),
            child: network,
          ),
        ),
        const SizedBox(width: addTabFieldGap),
        SizedBox(
          width: addTabPortWidth,
          child: PortField(
            controller: _port,
            onSubmitted: _canScan ? _startScan : null,
          ),
        ),
      ],
    );
  }

  bool get _canScan => _address != null && parsePort(_port.text) != null;

  /// `192.168.0` of an interface address: the /24 a scan sweeps.
  static String? _subnetOf(String? address) =>
      address?.substring(0, address.lastIndexOf('.'));

  Widget _scanButton() {
    const style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );
    return RingFocus(
      radius: RingFocus.buttonRadius,
      child: _scanning
          ? FilledButton.tonalIcon(
              style: RingFocus.style(style),
              onPressed: _stopScan,
              icon: const Icon(Icons.stop, size: 18),
              label: const Text('Stop'),
            )
          : FilledButton.tonalIcon(
              style: RingFocus.style(style),
              onPressed: _canScan ? _startScan : null,
              icon: const Icon(Icons.radar, size: 18),
              label: Text(_scannedSubnet == null ? 'Scan' : 'Scan again'),
            ),
    );
  }
}
