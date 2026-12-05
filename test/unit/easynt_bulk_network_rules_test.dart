import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_network_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_card_moves.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_network_rules.dart';

import '../helpers/easynt_fake_device.dart';

const _pc = '192.168.0.50';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

/// A unit [i] that shares the reset address 192.168.0.8 unless given one.
EasyntDevice _unit(
  int i, {
  String ip = '192.168.0.8',
  String? gateway,
  String model = 'PT-FAKE1',
  String mask = '255.255.255.0',
}) => easyntFakeDevice(
  mac: _mac(i),
  model: model,
  name: 'FAKE$i',
  ip: ip,
  mask: mask,
  gateway: gateway,
);

List<EasyntDevice> _units(int n) => [for (var i = 1; i <= n; i++) _unit(i)];

EasyntBulkNetworkCheck _check(
  List<EasyntDevice> devices, {
  String start = '192.168.0.101',
  String mask = '255.255.255.0',
  String gateway = '',
  List<EasyntDevice> found = const [],
  List<String> cards = const [],
}) => checkEasyntBulkNetwork(
  input: EasyntBulkNetworkInput(startIp: start, mask: mask, gateway: gateway),
  devices: devices,
  context: EasyntBulkNetworkContext(
    interfaceAddress: _pc,
    foundUnits: found.isEmpty ? devices : found,
    projectIps: cards,
  ),
);

void main() {
  group('range builder', () {
    int ip(String s) => parseIpv4(s)!;
    int mask(String s) => parseIpv4(s)!;

    test('counts up from the start', () {
      final ips = easyntSequentialIps(
        ip('192.168.0.101'),
        mask('255.255.255.0'),
        3,
      );
      expect(ips.map(formatIpv4), [
        '192.168.0.101',
        '192.168.0.102',
        '192.168.0.103',
      ]);
    });

    test('stops before the broadcast address of a /24', () {
      final ips = easyntSequentialIps(
        ip('192.168.0.250'),
        mask('255.255.255.0'),
        8,
      );
      expect(ips.map(formatIpv4).last, '192.168.0.254');
      expect(ips, hasLength(5));
    });

    test('a /23 runs through .255 and .0, which are hosts there', () {
      final ips = easyntSequentialIps(
        ip('192.168.0.254'),
        mask('255.255.254.0'),
        4,
      );
      expect(ips.map(formatIpv4), [
        '192.168.0.254',
        '192.168.0.255',
        '192.168.1.0',
        '192.168.1.1',
      ]);
    });

    test('a /23 ends before its own broadcast address', () {
      final ips = easyntSequentialIps(
        ip('192.168.1.253'),
        mask('255.255.254.0'),
        10,
      );
      expect(ips.map(formatIpv4), ['192.168.1.253', '192.168.1.254']);
    });

    test('a /16 only skips its own network and broadcast addresses', () {
      // .0.255 and .1.0 are ordinary hosts of a /16.
      final ips = easyntSequentialIps(ip('10.1.0.254'), mask('255.255.0.0'), 4);
      expect(ips.map(formatIpv4), [
        '10.1.0.254',
        '10.1.0.255',
        '10.1.1.0',
        '10.1.1.1',
      ]);
      expect(
        easyntSequentialIps(ip('10.1.0.1'), mask('255.255.0.0'), 600),
        hasLength(600),
      );
    });

    test('a /16 ends before its broadcast address', () {
      final ips = easyntSequentialIps(
        ip('172.16.255.253'),
        mask('255.255.0.0'),
        9,
      );
      expect(ips.map(formatIpv4), ['172.16.255.253', '172.16.255.254']);
    });
  });

  group('the fields', () {
    test('a clean set of fields makes one address per unit', () {
      final check = _check(_units(8));
      expect(check.valid, isTrue);
      expect(check.assigned.first, '192.168.0.101');
      expect(check.assigned.last, '192.168.0.108');
      expect(check.rangeHelp, 'New IPs: 192.168.0.101 to 192.168.0.108');
    });

    test('the range help for one unit names the one address', () {
      final check = _check(_units(1));
      expect(check.rangeHelp, 'New IP: 192.168.0.101');
    });

    test('a range past the subnet is an error with N of M', () {
      final check = _check(_units(8), start: '192.168.0.250');
      expect(check.valid, isFalse);
      expect(
        check.errors[EasyntNetworkField.ip],
        'Only 5 of 8 addresses fit in the subnet',
      );
      expect(
        check.rangeHelp,
        'New IPs: 192.168.0.250 to 192.168.0.254 (5 of 8)',
      );
      // The units past the end have no address.
      expect(check.assigned.sublist(5), everyElement(isNull));
    });

    test('a start on the last host address fits one of many', () {
      final check = _check(_units(3), start: '192.168.0.254');
      expect(
        check.errors[EasyntNetworkField.ip],
        'Only 1 of 3 addresses fit in the subnet',
      );
    });

    test('a /23 range across .255 and .0 fits', () {
      final check = _check(
        _units(4),
        start: '192.168.0.254',
        mask: '255.255.254.0',
      );
      expect(check.valid, isTrue);
      expect(check.assigned, [
        '192.168.0.254',
        '192.168.0.255',
        '192.168.1.0',
        '192.168.1.1',
      ]);
    });

    test('a start on the network or broadcast address is refused', () {
      expect(
        _check(_units(2), start: '192.168.0.0').errors[EasyntNetworkField.ip],
        'This is the network address of the subnet',
      );
      expect(
        _check(_units(2), start: '192.168.0.255').errors[EasyntNetworkField.ip],
        'This is the broadcast address of the subnet',
      );
      // No range is made from a refused start.
      expect(
        _check(_units(2), start: '192.168.0.0').assigned,
        everyElement(isNull),
      );
    });

    test('an address that is not one, or a mask that is not contiguous', () {
      expect(
        _check(_units(2), start: '192.168.0').errors[EasyntNetworkField.ip],
        kEasyntAddressError,
      );
      expect(
        _check(_units(2), start: '').errors[EasyntNetworkField.ip],
        'Enter an IP address',
      );
      expect(
        _check(_units(2), mask: '255.0.255.0').errors[EasyntNetworkField.mask],
        kEasyntMaskError,
      );
      expect(
        _check(_units(2), mask: '').errors[EasyntNetworkField.mask],
        'Enter a subnet mask',
      );
      expect(
        _check(_units(2), mask: '').rangeHelp,
        kEasyntBulkRangeNeedsFields,
      );
    });

    test('a gateway that is one of the new addresses is refused', () {
      final check = _check(_units(4), gateway: '192.168.0.103');
      expect(
        check.errors[EasyntNetworkField.gateway],
        kEasyntGatewayIsUnitError,
      );
      // Outside the range it is fine.
      expect(_check(_units(4), gateway: '192.168.0.1').errors, isEmpty);
    });

    test('the gateway may stay empty', () {
      final check = _check(_units(2), gateway: '');
      expect(check.errors, isEmpty);
      expect(check.warnings[EasyntNetworkField.gateway], isNull);
    });
  });

  group('warnings', () {
    test('a gateway outside the new subnet only warns', () {
      final check = _check(_units(2), gateway: '192.168.1.1');
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.gateway], [
        kEasyntBulkGatewayOutsideWarning,
      ]);
      expect(kEasyntBulkGatewayOutsideWarning, contains('new addresses'));
    });

    test('a move to another subnet than this PC warns in the plural', () {
      final check = _check(_units(8), start: '10.0.5.101');
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.ip], [
        'These projectors will be on another subnet than this PC',
      ]);
    });

    test('one unit gets the singular wording', () {
      final check = _check(_units(1), start: '10.0.5.101');
      expect(check.warnings[EasyntNetworkField.ip], [
        kEasyntOtherSubnetWarning,
      ]);
    });

    test('a start on the PC subnet has no subnet warning', () {
      expect(_check(_units(3)).warnings, isEmpty);
    });

    test('a link-local start says link-local, not another subnet', () {
      final check = _check(_units(2), start: '169.254.10.20');
      expect(check.warnings[EasyntNetworkField.ip], [kEasyntLinkLocalWarning]);
    });

    test('H: the range hits found units, a warning with the count', () {
      final devices = _units(3);
      final check = _check(
        devices,
        found: [
          ...devices,
          _unit(21, ip: '192.168.0.102'),
          _unit(22, ip: '192.168.0.103'),
        ],
      );
      expect(check.inUse, 2);
      expect(check.warnings[EasyntNetworkField.ip], [
        '2 new IPs are in use: see Review',
      ]);
    });

    test('H: one hit is the singular form', () {
      final check = _check(
        _units(2),
        found: [
          ..._units(2),
          _unit(21, ip: '192.168.0.101'),
        ],
      );
      expect(check.warnings[EasyntNetworkField.ip], [
        '1 new IP is in use: see Review',
      ]);
    });

    test('H: found units that are selected do not count', () {
      // Unit 1 holds .101 now and is selected: it moves away.
      final devices = [
        _unit(1, ip: '192.168.0.101'),
        _unit(2, ip: '192.168.0.102'),
      ];
      final check = _check(devices, found: devices);
      expect(check.inUse, 0);
      expect(check.warnings[EasyntNetworkField.ip], isNull);
      expect(check.issues, everyElement(isEmpty));
    });

    test('I: no gateway typed and the units move to another subnet', () {
      final devices = [
        _unit(1, gateway: '192.168.0.1'),
        _unit(2, gateway: '192.168.0.1'),
      ];
      final check = _check(devices, start: '10.0.5.101', gateway: '');
      expect(check.warnings[EasyntNetworkField.gateway], [
        'Kept gateways are outside the new subnet',
      ]);
    });

    test('I: one stranded gateway is the singular form', () {
      final devices = [_unit(1, gateway: '192.168.0.1'), _unit(2)];
      final check = _check(devices, start: '10.0.5.101');
      expect(check.warnings[EasyntNetworkField.gateway], [
        'The kept gateway is outside the new subnet',
      ]);
    });

    test('I: a kept gateway that is still on the subnet is no warning', () {
      final devices = [_unit(1, gateway: '192.168.0.1'), _unit(2)];
      expect(_check(devices).warnings[EasyntNetworkField.gateway], isNull);
    });

    test('I: no warning when a gateway is typed (the outside one is)', () {
      final devices = [_unit(1, gateway: '192.168.0.1')];
      final check = _check(devices, start: '10.0.5.101', gateway: '10.0.5.1');
      expect(check.warnings[EasyntNetworkField.gateway], isNull);
    });
  });

  group('conflicts in Review', () {
    test(
      'a found unit that is not selected blocks, with the shipped reason',
      () {
        final devices = _units(3);
        final other = easyntFakeDevice(
          mac: _mac(30),
          model: 'PT-RZ34K',
          ip: '192.168.0.102',
        );
        final check = _check(devices, found: [...devices, other]);
        expect(check.issues[0], isEmpty);
        expect(check.issues[1], [
          const EasyntRowIssue(
            EasyntIssueTone.error,
            'Also used by PT-RZ34K (192.168.0.102)',
          ),
        ]);
        expect(check.issues[2], isEmpty);
      },
    );

    test('a project card has the address: a warning, not a block', () {
      final check = _check(_units(3), cards: ['192.168.0.103']);
      expect(check.issues[2], [
        const EasyntRowIssue(
          EasyntIssueTone.warning,
          'Used by a projector in this project',
        ),
      ]);
      expect(check.valid, isTrue);
    });

    test('a found unit wins over a card on the same address', () {
      final devices = _units(1);
      final other = easyntFakeDevice(mac: _mac(30), ip: '192.168.0.101');
      final check = _check(
        devices,
        found: [...devices, other],
        cards: ['192.168.0.101'],
      );
      expect(check.issues.single.first.tone, EasyntIssueTone.error);
      expect(check.issues.single, hasLength(2));
    });

    test('a selected unit\'s own current address is not a conflict', () {
      // Unit 2 is at .103 now and unit 3 gets .103: unit 2 moves away.
      final devices = [
        _unit(1, ip: '192.168.0.8'),
        _unit(2, ip: '192.168.0.103'),
        _unit(3, ip: '192.168.0.9'),
      ];
      final check = _check(devices, cards: ['192.168.0.103']);
      expect(check.assigned, [
        '192.168.0.101',
        '192.168.0.102',
        '192.168.0.103',
      ]);
      expect(check.issues[2], isEmpty);
    });

    test('a new address equal to the current one is shown alone, no issue', () {
      final devices = [_unit(1, ip: '192.168.0.101'), _unit(2)];
      final check = _check(
        devices,
        cards: ['192.168.0.101'],
        found: [...devices],
      );
      expect(check.assigned.first, '192.168.0.101');
      expect(check.issues.first, isEmpty);
      // The address, mask and gateway stay: nothing is sent to it.
      expect(check.changes.first, isNull);
      expect(check.changes.last, isNotNull);
    });

    test('this PC\'s address in the range warns', () {
      final check = _check(_units(2), start: _pc);
      expect(check.issues.first, [
        const EasyntRowIssue(EasyntIssueTone.warning, kEasyntPcAddressWarning),
      ]);
    });

    test('QA-115 a kept address that other found units share warns, in the '
        'single dialog\'s words, and never blocks', () {
      // Six reset units on .8, the first three selected, start .8: unit 1
      // keeps it, units 4 to 6 still have it.
      final all = _units(6);
      final check = _check(
        all.take(3).toList(),
        start: '192.168.0.8',
        found: all,
      );
      expect(check.assigned.first, '192.168.0.8');
      expect(check.issues.first, [
        const EasyntRowIssue(
          EasyntIssueTone.warning,
          'Also used by PT-FAKE1 (192.168.0.8) and 2 more',
        ),
      ]);
      expect(check.issues.skip(1), everyElement(isEmpty));
      expect(check.valid, isTrue);
      // It is not one of the new addresses that are in use.
      expect(check.inUse, 0);
      expect(check.changes.first, isNull);
    });

    test('QA-115 a kept address that only selected units had is fine', () {
      final devices = _units(3);
      final check = _check(devices, start: '192.168.0.8');
      expect(check.issues.first, isEmpty);
    });

    test('QA-115 a unit that moves off a shared address has no issue for the '
        'address it leaves', () {
      final all = _units(4);
      final check = _check(all.take(2).toList(), found: all);
      expect(check.issues, everyElement(isEmpty));
    });

    test('rows are in the units\' order', () {
      final check = _check([_unit(5), _unit(2), _unit(9)]);
      expect(check.assigned, [
        '192.168.0.101',
        '192.168.0.102',
        '192.168.0.103',
      ]);
    });
  });

  group('the change a unit is sent', () {
    test('gateway empty keeps the unit\'s own', () {
      final unit = _unit(1, gateway: '192.168.0.1');
      final change = _check([unit]).changes.single!;
      expect(change.ip, '192.168.0.101');
      expect(change.mask, '255.255.255.0');
      expect(change.gateway, '192.168.0.1');
      expect(change.dhcp, isFalse);
    });

    test('a unit with no gateway keeps none', () {
      final change = _check([_unit(1)]).changes.single!;
      expect(change.gateway, '0.0.0.0');
    });

    test('a typed gateway is sent to every unit', () {
      final changes = _check(_units(2), gateway: '192.168.0.1').changes;
      expect(
        [for (final c in changes) c!.gateway],
        ['192.168.0.1', '192.168.0.1'],
      );
    });

    test('DNS stays what each unit has', () {
      final unit = easyntFakeDevice(
        mac: _mac(1),
        ip: '192.168.0.8',
        dns1: '8.8.8.8',
      );
      final change = _check([unit]).changes.single!;
      expect(change.dns1, '8.8.8.8');
      expect(change.dns2, '0.0.0.0');
    });

    test('a different mask alone is a change', () {
      final unit = _unit(1, ip: '192.168.0.101');
      final change = _check([unit], mask: '255.255.254.0').changes.single;
      expect(change, isNotNull);
    });
  });

  group('the bulk check', () {
    EasyntBulkCheck bulk(
      List<EasyntDevice> devices, {
      String start = '192.168.0.101',
      String gateway = '',
      String pattern = '',
    }) => checkEasyntBulk(
      devices: devices,
      pattern: pattern,
      start: '1',
      login: 'zq7login',
      password: 'zq7secret',
      currentLogin: '',
      currentPassword: '',
      network: EasyntBulkNetworkInput(
        startIp: start,
        mask: '255.255.255.0',
        gateway: gateway,
      ),
      networkContext: EasyntBulkNetworkContext(
        interfaceAddress: _pc,
        foundUnits: devices,
      ),
    );

    test('the addresses go to the units in order and into the jobs', () {
      final check = bulk(_units(3), gateway: '192.168.0.1');
      expect(
        [for (final u in check.units) u.newIp],
        ['192.168.0.101', '192.168.0.102', '192.168.0.103'],
      );
      final jobs = check.jobs;
      expect(jobs.first.network!.ip, '192.168.0.101');
      expect(jobs.first.gatewayKept, isFalse);
      expect(jobs.first.sentGateway, '192.168.0.1');
      expect(jobs.first.movesIp, isTrue);
    });

    test('an empty gateway is kept: the SET leaves it to the unit', () {
      final job = bulk(_units(2)).jobs.first;
      expect(job.gatewayKept, isTrue);
      expect(job.sentGateway, isNull);
    });

    test('a range error holds Review back', () {
      final check = bulk(_units(8), start: '192.168.0.250');
      expect(check.canReview, isFalse);
      expect(check.fieldsValid, isFalse);
    });

    test('a conflict does not hold Review back, it holds Configure', () {
      final devices = _units(2);
      final other = easyntFakeDevice(mac: _mac(30), ip: '192.168.0.102');
      final check = checkEasyntBulk(
        devices: devices,
        pattern: '',
        start: '1',
        login: 'zq7login',
        password: 'zq7secret',
        currentLogin: '',
        currentPassword: '',
        network: const EasyntBulkNetworkInput(
          startIp: '192.168.0.101',
          mask: '255.255.255.0',
          gateway: '',
        ),
        networkContext: EasyntBulkNetworkContext(
          interfaceAddress: _pc,
          foundUnits: [...devices, other],
        ),
      );
      expect(check.canReview, isTrue);
      expect(check.canConfigure, isFalse);
      expect(check.blockedUnits.single.device.mac, _mac(2));
    });

    test('a card warning does not hold Configure back', () {
      final devices = _units(2);
      final check = checkEasyntBulk(
        devices: devices,
        pattern: '',
        start: '1',
        login: 'zq7login',
        password: 'zq7secret',
        currentLogin: '',
        currentPassword: '',
        network: const EasyntBulkNetworkInput(
          startIp: '192.168.0.101',
          mask: '255.255.255.0',
          gateway: '',
        ),
        networkContext: EasyntBulkNetworkContext(
          interfaceAddress: _pc,
          foundUnits: devices,
          projectIps: const ['192.168.0.102'],
        ),
      );
      expect(check.canConfigure, isTrue);
      expect(check.warningCount, 1);
      expect(check.blockedUnits, isEmpty);
    });

    test('K: a refused name blocks like a taken address', () {
      final check = bulk(_units(3), pattern: 'TOOLONGNAME{n}');
      expect(check.blockedUnits, hasLength(3));
      expect(check.canConfigure, isFalse);
      expect(check.units.first.problems.first.tone, EasyntIssueTone.error);
    });

    test('a name error and an address error are both listed, errors first', () {
      final devices = _units(1);
      final other = easyntFakeDevice(mac: _mac(30), ip: '192.168.0.101');
      final check = checkEasyntBulk(
        devices: devices,
        pattern: 'TOOLONGNAME',
        start: '1',
        login: 'zq7login',
        password: 'zq7secret',
        currentLogin: '',
        currentPassword: '',
        network: const EasyntBulkNetworkInput(
          startIp: '192.168.0.101',
          mask: '255.255.255.0',
          gateway: '',
        ),
        networkContext: EasyntBulkNetworkContext(
          interfaceAddress: _pc,
          foundUnits: [...devices, other],
          projectIps: const ['192.168.0.101'],
        ),
      );
      final problems = check.units.single.problems;
      expect(problems.first.text, 'Up to 8 characters');
      expect(problems.map((p) => p.tone), [
        EasyntIssueTone.error,
        EasyntIssueTone.error,
        EasyntIssueTone.warning,
      ]);
    });

    test('a unit whose address stays has no network change, and no change at '
        'all when it is set up and nothing else is asked', () {
      final devices = [_unit(1, ip: '192.168.0.101')];
      final check = checkEasyntBulk(
        devices: [
          easyntFakeDevice(
            mac: _mac(1),
            ip: '192.168.0.101',
            status: EasyntAccountStatus.setUp,
          ),
        ],
        pattern: '',
        start: '1',
        login: '',
        password: '',
        currentLogin: 'zq7current',
        currentPassword: 'zq7oldpass',
        network: const EasyntBulkNetworkInput(
          startIp: '192.168.0.101',
          mask: '255.255.255.0',
          gateway: '',
        ),
        networkContext: const EasyntBulkNetworkContext(interfaceAddress: _pc),
      );
      expect(devices, isNotEmpty);
      expect(check.units.single.keepsIp, isTrue);
      expect(check.units.single.networkChange, isNull);
      expect(check.hasChange, isFalse);
      expect(check.jobs.single.noChange, isTrue);
    });

    test(
      'a set up unit given only an address is a change, not "no change"',
      () {
        final check = checkEasyntBulk(
          devices: [
            easyntFakeDevice(
              mac: _mac(1),
              ip: '192.168.0.8',
              status: EasyntAccountStatus.setUp,
            ),
          ],
          pattern: '',
          start: '1',
          login: '',
          password: '',
          currentLogin: 'zq7current',
          currentPassword: 'zq7oldpass',
          network: const EasyntBulkNetworkInput(
            startIp: '192.168.0.101',
            mask: '255.255.255.0',
            gateway: '',
          ),
          networkContext: const EasyntBulkNetworkContext(interfaceAddress: _pc),
        );
        expect(check.hasChange, isTrue);
        expect(check.changeCount, 1);
        expect(check.jobs.single.noChange, isFalse);
      },
    );
  });

  group('rows of units that were given an address', () {
    EasyntBulkJob job({String gateway = ''}) {
      final devices = [_unit(1)];
      return checkEasyntBulk(
        devices: devices,
        pattern: '',
        start: '1',
        login: 'zq7login',
        password: 'zq7secret',
        currentLogin: '',
        currentPassword: '',
        network: EasyntBulkNetworkInput(
          startIp: '192.168.0.101',
          mask: '255.255.255.0',
          gateway: gateway,
        ),
        networkContext: const EasyntBulkNetworkContext(interfaceAddress: _pc),
      ).jobs.single;
    }

    EasyntDevice reply(
      EasyntBulkJob j, {
      String? ip,
      String? gateway,
      String mask = '255.255.255.0',
    }) => easyntFakeDevice(
      mac: j.device.mac,
      ip: ip ?? j.network!.ip,
      mask: mask,
      gateway: gateway,
      status: EasyntAccountStatus.setUp,
    );

    test('seen at the new address with everything as sent: Configured', () {
      final j = job(gateway: '192.168.0.1');
      final row = easyntRowAfterCheck(j, reply(j, gateway: '192.168.0.1'));
      expect(row.outcome, EasyntRowOutcome.configured);
      expect(row.fresh!.ipAddress, '192.168.0.101');
    });

    test('a kept gateway the unit does not have is nothing to show', () {
      final j = job();
      final row = easyntRowAfterCheck(j, reply(j));
      expect(row.outcome, EasyntRowOutcome.configured);
    });

    test('not seen at all: Not confirmed, where it was looked for', () {
      final row = easyntRowAfterCheck(job(), null);
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(row.detail, 'Not found at 192.168.0.101 after the change.');
      expect(row.fresh, isNull);
    });

    test(
      'seen with its old address: Not confirmed, and no card may follow',
      () {
        final j = job();
        final row = easyntRowAfterCheck(j, reply(j, ip: '192.168.0.8'));
        expect(row.outcome, EasyntRowOutcome.notConfirmed);
        expect(row.detail, 'Not found at 192.168.0.101 after the change.');
        expect(row.fresh, isNull);
      },
    );

    test('at the new address with the old mask or gateway is the same', () {
      final j = job(gateway: '192.168.0.1');
      final row = easyntRowAfterCheck(j, reply(j, gateway: '192.168.0.77'));
      // The address and mask show: it moved. The gateway does not.
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(row.detail, kEasyntBulkOtherNotShownMessage);
      expect(row.fresh!.ipAddress, '192.168.0.101');
      expect(row.maybeChanged, isTrue);
      // The old mask: not the move either.
      final old = easyntRowAfterCheck(
        j,
        reply(j, gateway: '192.168.0.1', mask: '255.255.0.0'),
      );
      expect(old.fresh, isNull);
      expect(
        old.detail,
        'The projector still reports the old network settings.',
      );
    });

    test('Retry: a reply that shows the old address is written again', () {
      final j = job();
      expect(
        easyntRetryVerdict(
          j,
          easyntRowAfterCheck(j, null),
          reply(j, ip: '192.168.0.8'),
        ).sendSet,
        isTrue,
      );
    });

    test('Retry: a reply that shows the new address settles the row', () {
      final j = job();
      final verdict = easyntRetryVerdict(
        j,
        easyntRowAfterCheck(j, null),
        reply(j),
      );
      expect(verdict.sendSet, isFalse);
      expect(verdict.row!.outcome, EasyntRowOutcome.configured);
    });

    test('Retry: a timeout with no reply stays a timeout, no SET', () {
      final j = job();
      final timeout = easyntRowAfterSet(
        j,
        const EasyntSetAttempt(status: EasyntSetStatus.noAck),
      );
      final verdict = easyntRetryVerdict(j, timeout, null);
      expect(verdict.sendSet, isFalse);
      expect(verdict.row!.outcome, EasyntRowOutcome.responseTimeout);
    });

    test('Retry: a timeout whose reply shows the old address is rewritten', () {
      final j = job();
      final timeout = easyntRowAfterSet(
        j,
        const EasyntSetAttempt(status: EasyntSetStatus.noAck),
      );
      expect(
        easyntRetryVerdict(j, timeout, reply(j, ip: '192.168.0.8')).sendSet,
        isTrue,
      );
      expect(
        easyntRetryVerdict(j, timeout, reply(j)).row!.outcome,
        EasyntRowOutcome.configured,
      );
    });
  });

  group('wording', () {
    test('the log line says the move, the mask and the gateway', () {
      final kept = easyntBulkNetworkLogText(
        const EasyntNetworkChange.static(
          ip: '192.168.0.121',
          mask: '255.255.255.0',
          gateway: '192.168.0.1',
          dns1: '0.0.0.0',
          dns2: '0.0.0.0',
        ),
        currentIp: '192.168.0.8',
        currentGateway: '192.168.0.1',
        gatewayKept: true,
      );
      expect(
        kept,
        'IP 192.168.0.8 -> 192.168.0.121, mask 255.255.255.0, '
        'gateway kept (192.168.0.1)',
      );
      final set = easyntBulkNetworkLogText(
        const EasyntNetworkChange.static(
          ip: '192.168.0.121',
          mask: '255.255.255.0',
          gateway: '192.168.0.254',
          dns1: '0.0.0.0',
          dns2: '0.0.0.0',
        ),
        currentIp: '192.168.0.8',
        currentGateway: null,
        gatewayKept: false,
      );
      expect(set, endsWith('gateway 192.168.0.254'));
      expect(
        easyntBulkNetworkLogText(
          const EasyntNetworkChange.static(
            ip: '192.168.0.121',
            mask: '255.255.255.0',
            gateway: '0.0.0.0',
            dns1: '0.0.0.0',
            dns2: '0.0.0.0',
          ),
          currentIp: '192.168.0.8',
          currentGateway: null,
          gatewayKept: true,
        ),
        endsWith('gateway kept (none)'),
      );
    });

    EasyntCardOutcome out(
      int unit,
      List<String> ids, {
      EasyntCardStay? stay,
      String oldIp = '192.168.0.8',
      String newIp = '192.168.0.121',
    }) => EasyntCardOutcome(
      unit: unit,
      oldIp: oldIp,
      newIp: newIp,
      cardIds: ids,
      stay: stay,
    );

    test('QA-112 the card line counts what moved and says why the rest did '
        'not, with no address', () {
      expect(easyntBulkCardLine(const []), isNull);
      expect(
        easyntBulkCardLine([
          out(0, ['a']),
        ]),
        '1 project card updated',
      );
      expect(
        easyntBulkCardLine([
          out(0, ['a']),
          out(1, ['b']),
        ]),
        '2 project cards updated',
      );
      expect(
        easyntBulkCardLine([
          out(0, ['a']),
          out(1, ['b']),
          out(2, ['c'], stay: EasyntCardStay.shared),
        ]),
        '2 project cards updated. 1 card not updated: several projectors '
        'used the old address',
      );
      expect(
        easyntBulkCardLine([
          out(2, ['c'], stay: EasyntCardStay.taken),
        ]),
        '1 card not updated: the new address is already in the project',
      );
    });

    test('QA-112 one kind is counted once, whatever the addresses', () {
      final line = easyntBulkCardLine([
        for (var i = 0; i < 44; i++)
          out(
            i,
            ['c$i'],
            stay: EasyntCardStay.taken,
            oldIp: '192.168.0.${101 + i}',
            newIp: '192.168.0.${102 + i}',
          ),
      ]);
      expect(
        line,
        '44 cards not updated: the new address is already in the project',
      );
    });

    test('QA-112 two kinds are counted each and joined with a semicolon', () {
      expect(
        easyntBulkCardLine([
          out(0, ['a'], stay: EasyntCardStay.shared),
          out(1, ['a'], stay: EasyntCardStay.shared),
          out(2, ['b', 'c'], stay: EasyntCardStay.taken),
        ]),
        // A card that several units shared is one card.
        '3 cards not updated: several projectors used the old address (1); '
        'the new address is already in the project (2)',
      );
    });

    test('QA-112 the tooltip lists the cards per unit with their addresses, '
        'at most eight lines', () {
      expect(easyntBulkCardDetail(const []), isNull);
      expect(
        easyntBulkCardDetail([
          out(0, ['a'], oldIp: '192.168.0.10', newIp: '192.168.0.11'),
          out(
            1,
            ['b', 'c'],
            stay: EasyntCardStay.taken,
            oldIp: '192.168.0.12',
            newIp: '192.168.0.13',
          ),
          out(2, ['d'], stay: EasyntCardStay.shared),
          out(3, ['d'], stay: EasyntCardStay.shared),
        ]),
        '192.168.0.10 to 192.168.0.11: 1 card updated\n'
        // UI-R-118: each address once; the reason is the line's own wording.
        '192.168.0.12 to 192.168.0.13: 2 cards not updated, the new address '
        'is already in the project\n'
        '192.168.0.8: 1 card not updated, several projectors used the old '
        'address',
      );
      final many = easyntBulkCardDetail([
        for (var i = 0; i < 20; i++) out(i, ['c$i']),
      ])!;
      expect(many.split('\n'), hasLength(9));
      expect(many, endsWith('and 12 more, see the event log'));
    });
  });
}
