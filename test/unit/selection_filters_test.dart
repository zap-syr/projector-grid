import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/discover_selection.dart';
import 'package:projector_grid/features/workspace/domain/easynt_add_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_table.dart';
import 'package:projector_grid/features/workspace/domain/network_setup_selection.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

import '../helpers/easynt_fake_device.dart';

const _iface = '192.168.0.5';

// A mixed network: every kind of row the header menu has to tell apart.
final _devices = [
  // Not set up, on this subnet, no shared IP.
  easyntFakeDevice(mac: 'N1', ip: '192.168.0.20'),
  // Not set up, shares an IP with N3.
  easyntFakeDevice(mac: 'N2', ip: '192.168.0.8'),
  easyntFakeDevice(mac: 'N3', ip: '192.168.0.8'),
  // Not set up, other subnet.
  easyntFakeDevice(mac: 'N4', ip: '10.0.0.5'),
  // Set up, on this subnet: one of them is already in the project.
  easyntFakeDevice(
    mac: 'S1',
    ip: '192.168.0.21',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: 'S2',
    ip: '192.168.0.22',
    status: EasyntAccountStatus.setUp,
  ),
  // Set up, other subnet.
  easyntFakeDevice(
    mac: 'S3',
    ip: '192.168.1.40',
    status: EasyntAccountStatus.setUp,
  ),
  // Set up with no usable IP: counted as another subnet.
  easyntFakeDevice(mac: 'S4', ip: '0.0.0.0', status: EasyntAccountStatus.setUp),
  // Unsupported: never ticked by anything.
  easyntFakeDevice(
    mac: 'U1',
    ip: '192.168.0.60',
    protocol: '0003',
    status: EasyntAccountStatus.unsupported,
  ),
];

const _projectIps = {'192.168.0.21'};

Set<String> _macs(NetworkSelectFilter f) =>
    networkFilterMacs(f, _devices, _iface, _projectIps, setupAvailable: true);

void main() {
  group('Network Setup filters', () {
    test('Select all is every unit that can be ticked, never Unsupported', () {
      expect(_macs(NetworkSelectFilter.all), {
        'N1',
        'N2',
        'N3',
        'N4',
        'S1',
        'S2',
        'S3',
        'S4',
      });
    });

    test('Not set up is the units without a login that can be ticked', () {
      expect(_macs(NetworkSelectFilter.notSetUp), {'N1', 'N2', 'N3', 'N4'});
    });

    test('Set up is the units with a login that can be ticked', () {
      expect(_macs(NetworkSelectFilter.setUp), {'S1', 'S2', 'S3', 'S4'});
    });

    test('Can be added is on this subnet, no shared IP, not in the project, '
        'and set up', () {
      expect(_macs(NetworkSelectFilter.canBeAdded), {'S2'});
    });

    test('Other subnet includes a unit with no usable IP', () {
      expect(_macs(NetworkSelectFilter.otherSubnet), {'N4', 'S3', 'S4'});
    });

    test('Not set up and Set up together are Select all', () {
      expect(
        _macs(NetworkSelectFilter.notSetUp)
            .union(_macs(NetworkSelectFilter.setUp)),
        _macs(NetworkSelectFilter.all),
      );
    });

    test('ticking a filter gives the counts the footer and Add selected '
        'report: Can be added all can be added', () {
      final picked = _macs(NetworkSelectFilter.canBeAdded);
      final addable = addableMacs(
        _devices,
        picked,
        _iface,
        setupAvailable: true,
      );
      expect(addable, picked);
      expect(
        addableUnitCount([
          for (final d in _devices)
            if (addable.contains(d.mac)) d,
        ], _projectIps),
        picked.length,
      );
    });

    test('Can be added leaves out a unit the project already holds', () {
      final inProject = networkFilterMacs(
        NetworkSelectFilter.canBeAdded,
        _devices,
        _iface,
        const {},
        setupAvailable: true,
      );
      expect(inProject, {'S1', 'S2'});
    });

    test('without the setup account no filter ticks a not-set-up unit', () {
      final sets = networkFilterSets(
        _devices,
        _iface,
        _projectIps,
        setupAvailable: false,
      );
      const notSetUp = {'N1', 'N2', 'N3', 'N4'};
      for (final entry in sets.entries) {
        expect(
          entry.value.intersection(notSetUp),
          isEmpty,
          reason: '${entry.key}',
        );
      }
      expect(sets[NetworkSelectFilter.notSetUp], isEmpty);
      expect(sets[NetworkSelectFilter.all], {'S1', 'S2', 'S3', 'S4'});
      expect(sets[NetworkSelectFilter.setUp], {'S1', 'S2', 'S3', 'S4'});
      expect(sets[NetworkSelectFilter.canBeAdded], {'S2'});
      expect(sets[NetworkSelectFilter.otherSubnet], {'S3', 'S4'});
    });

    test('Select all ticks nothing when only Unsupported answered', () {
      final only = [
        easyntFakeDevice(
          mac: 'U1',
          protocol: '0003',
          status: EasyntAccountStatus.unsupported,
        ),
      ];
      for (final f in NetworkSelectFilter.values) {
        expect(
          networkFilterMacs(f, only, _iface, const {}, setupAvailable: true),
          isEmpty,
        );
      }
    });

    test('networkFilterSets holds every filter', () {
      final sets = networkFilterSets(
        _devices,
        _iface,
        _projectIps,
        setupAvailable: true,
      );
      expect(sets.keys, NetworkSelectFilter.values);
      expect(sets[NetworkSelectFilter.all], _macs(NetworkSelectFilter.all));
    });
  });

  group('Discover filters', () {
    const found = <FoundUnit>[
      (ip: '192.168.0.1', status: ConnectionStatus.connected),
      (ip: '192.168.0.2', status: ConnectionStatus.connected),
      (ip: '192.168.0.3', status: ConnectionStatus.unprotected),
      (ip: '192.168.0.4', status: ConnectionStatus.unauthorized),
      (ip: '192.168.0.5', status: ConnectionStatus.unauthorized),
      (ip: '192.168.0.6', status: ConnectionStatus.connected),
    ];
    const inProject = {'192.168.0.2', '192.168.0.5'};

    Set<String> ips(DiscoverSelectFilter f) =>
        discoverFilterIps(f, found, inProject);

    test('Select all is the projectors not in the project', () {
      expect(ips(DiscoverSelectFilter.all), {
        '192.168.0.1',
        '192.168.0.3',
        '192.168.0.4',
        '192.168.0.6',
      });
    });

    test('Online, No login and Wrong login pick by status and skip the '
        'projectors already in the project', () {
      expect(ips(DiscoverSelectFilter.online), {'192.168.0.1', '192.168.0.6'});
      expect(ips(DiscoverSelectFilter.noLogin), {'192.168.0.3'});
      expect(ips(DiscoverSelectFilter.wrongLogin), {'192.168.0.4'});
    });

    test('the three statuses together are Select all', () {
      expect(
        ips(DiscoverSelectFilter.online)
            .union(ips(DiscoverSelectFilter.noLogin))
            .union(ips(DiscoverSelectFilter.wrongLogin)),
        ips(DiscoverSelectFilter.all),
      );
    });

    test('a filter nothing matches is an empty set', () {
      expect(
        discoverFilterIps(DiscoverSelectFilter.noLogin, const [
          (ip: '192.168.0.1', status: ConnectionStatus.connected),
        ], const {}),
        isEmpty,
      );
    });

    test('discoverFilterSets holds every filter', () {
      final sets = discoverFilterSets(found, inProject);
      expect(sets.keys, DiscoverSelectFilter.values);
      expect(
        sets[DiscoverSelectFilter.online],
        ips(DiscoverSelectFilter.online),
      );
    });
  });
}
