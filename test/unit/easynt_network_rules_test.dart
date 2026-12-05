import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_network_rules.dart';

import '../helpers/easynt_fake_device.dart';

const _iface = '192.168.0.5';

EasyntNetworkInput _input({
  bool dhcp = false,
  String ip = '192.168.0.20',
  String mask = '255.255.255.0',
  String gateway = '192.168.0.1',
  String dns1 = '192.168.0.1',
  String dns2 = '',
}) => EasyntNetworkInput(
  dhcp: dhcp,
  ip: ip,
  mask: mask,
  gateway: gateway,
  dns1: dns1,
  dns2: dns2,
);

EasyntNetworkContext _context({
  List<String> projectIps = const [],
  List<EasyntDevice> found = const [],
}) => EasyntNetworkContext(
  device: easyntFakeDevice(ip: '192.168.0.8'),
  interfaceAddress: _iface,
  foundUnits: found,
  projectIps: projectIps,
);

void main() {
  group('parseIpv4', () {
    test('four octets from 0 to 255', () {
      expect(parseIpv4('192.168.0.20'), 0xC0A80014);
      expect(parseIpv4('0.0.0.0'), 0);
      expect(parseIpv4('255.255.255.255'), 0xFFFFFFFF);
    });

    test('anything else is null', () {
      for (final bad in [
        '',
        '1.2.3',
        '1.2.3.4.5',
        '256.1.1.1',
        '1.2.3.-4',
        '1.2.3.+4',
        ' 1.2.3.4',
        '1.2.3.4 ',
        '1.2.3.4x',
        'a.b.c.d',
        '1..3.4',
        '01.2.3.4',
        '1.2.3.0004',
        '1234.1.1.1',
      ]) {
        expect(parseIpv4(bad), isNull, reason: bad);
      }
    });

    test('formatIpv4 is the inverse', () {
      expect(formatIpv4(0xC0A80014), '192.168.0.20');
      expect(formatIpv4(parseIpv4('10.0.0.255')!), '10.0.0.255');
    });
  });

  group('subnet masks', () {
    bool ok(String mask) => isHostSubnetMask(parseIpv4(mask)!);

    test('a run of ones then zeros is a mask', () {
      expect(ok('255.255.255.0'), isTrue);
      expect(ok('255.255.0.0'), isTrue);
      expect(ok('255.0.0.0'), isTrue);
      expect(ok('255.255.255.252'), isTrue);
      expect(ok('128.0.0.0'), isTrue);
    });

    test('a gap is not a mask', () {
      expect(ok('255.0.255.0'), isFalse);
      expect(ok('255.255.255.1'), isFalse);
      expect(ok('0.255.255.255'), isFalse);
      expect(ok('255.255.253.0'), isFalse);
    });

    test('no network bit or no room for a host is refused', () {
      expect(ok('0.0.0.0'), isFalse);
      expect(ok('255.255.255.255'), isFalse);
      expect(ok('255.255.255.254'), isFalse);
    });

    test('network and broadcast address', () {
      final ip = parseIpv4('192.168.10.77')!;
      final mask = parseIpv4('255.255.255.0')!;
      expect(formatIpv4(networkAddress(ip, mask)), '192.168.10.0');
      expect(formatIpv4(broadcastAddress(ip, mask)), '192.168.10.255');
      final wide = parseIpv4('255.255.0.0')!;
      expect(formatIpv4(broadcastAddress(ip, wide)), '192.168.255.255');
    });
  });

  group('errors block', () {
    test('a good set has none', () {
      final check = checkEasyntNetwork(_input(), _context());
      expect(check.valid, isTrue);
      expect(check.errors, isEmpty);
    });

    test('an empty or malformed IP address', () {
      var check = checkEasyntNetwork(_input(ip: ''), _context());
      expect(check.errors[EasyntNetworkField.ip], 'Enter an IP address');
      check = checkEasyntNetwork(_input(ip: '192.168.0'), _context());
      expect(check.errors[EasyntNetworkField.ip], kEasyntAddressError);
      check = checkEasyntNetwork(_input(ip: '192.168.0.256'), _context());
      expect(check.valid, isFalse);
    });

    test('an address no projector can have', () {
      for (final ip in [
        '0.0.0.5',
        '127.0.0.1',
        '224.0.0.1',
        '255.255.255.255',
      ]) {
        final check = checkEasyntNetwork(_input(ip: ip), _context());
        expect(
          check.errors.containsKey(EasyntNetworkField.ip),
          isTrue,
          reason: ip,
        );
      }
    });

    test('an empty or non-contiguous mask', () {
      var check = checkEasyntNetwork(_input(mask: ''), _context());
      expect(check.errors[EasyntNetworkField.mask], 'Enter a subnet mask');
      check = checkEasyntNetwork(_input(mask: '255.0.255.0'), _context());
      expect(check.errors[EasyntNetworkField.mask], kEasyntMaskError);
      check = checkEasyntNetwork(_input(mask: '0.0.0.0'), _context());
      expect(check.errors[EasyntNetworkField.mask], kEasyntMaskError);
      check = checkEasyntNetwork(_input(mask: '255.255.255.255'), _context());
      expect(check.errors[EasyntNetworkField.mask], kEasyntMaskError);
      check = checkEasyntNetwork(_input(mask: 'abc'), _context());
      expect(check.errors[EasyntNetworkField.mask], kEasyntMaskError);
    });

    test('the network and the broadcast address are blocked', () {
      var check = checkEasyntNetwork(_input(ip: '192.168.0.0'), _context());
      expect(
        check.errors[EasyntNetworkField.ip],
        'This is the network address of the subnet',
      );
      check = checkEasyntNetwork(_input(ip: '192.168.0.255'), _context());
      expect(
        check.errors[EasyntNetworkField.ip],
        'This is the broadcast address of the subnet',
      );
      // Under another mask the same text is a plain host.
      check = checkEasyntNetwork(
        _input(ip: '192.168.0.255', mask: '255.255.0.0'),
        _context(),
      );
      expect(check.valid, isTrue);
      check = checkEasyntNetwork(
        _input(ip: '192.168.255.255', mask: '255.255.0.0'),
        _context(),
      );
      expect(check.errors[EasyntNetworkField.ip], contains('broadcast'));
    });

    test('a gateway or DNS that is not an address; empty is fine', () {
      final check = checkEasyntNetwork(
        _input(gateway: '1.2.3', dns1: 'x', dns2: '1.2.3.999'),
        _context(),
      );
      expect(check.errors.keys, [
        EasyntNetworkField.gateway,
        EasyntNetworkField.dns1,
        EasyntNetworkField.dns2,
      ]);
      expect(
        checkEasyntNetwork(
          _input(gateway: '', dns1: '', dns2: ''),
          _context(),
        ).valid,
        isTrue,
      );
    });

    test('with DHCP on nothing is checked', () {
      final check = checkEasyntNetwork(
        _input(dhcp: true, ip: 'junk', mask: ''),
        _context(),
      );
      expect(check.valid, isTrue);
      expect(check.warnings, isEmpty);
    });
  });

  group('warnings do not block', () {
    test('a gateway outside the subnet', () {
      final check = checkEasyntNetwork(_input(gateway: '10.0.0.1'), _context());
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.gateway], [
        kEasyntGatewayOutsideWarning,
      ]);
    });

    test('an unset gateway or one inside the subnet is quiet', () {
      expect(
        checkEasyntNetwork(_input(gateway: '0.0.0.0'), _context()).warnings,
        isEmpty,
      );
      expect(
        checkEasyntNetwork(_input(gateway: ''), _context()).warnings,
        isEmpty,
      );
      expect(checkEasyntNetwork(_input(), _context()).warnings, isEmpty);
    });

    test('an IP already used by another found unit names it', () {
      final other = easyntFakeDevice(
        mac: 'B8208E0000F9',
        model: 'PT-FAKE2',
        ip: '192.168.0.20',
      );
      final check = checkEasyntNetwork(_input(), _context(found: [other]));
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.ip], [
        'Also used by PT-FAKE2 (192.168.0.20)',
      ]);
    });

    test('several units sharing the IP say how many more', () {
      final units = [
        for (final mac in ['B8208E0000F9', 'B8208E0000FA'])
          easyntFakeDevice(mac: mac, model: 'PT-FAKE2', ip: '192.168.0.20'),
      ];
      final check = checkEasyntNetwork(_input(), _context(found: units));
      expect(check.warnings[EasyntNetworkField.ip], [
        'Also used by PT-FAKE2 (192.168.0.20) and 1 more',
      ]);
    });

    test('the unit itself in the list is not another unit', () {
      final self = easyntFakeDevice(ip: '192.168.0.8');
      final check = checkEasyntNetwork(
        _input(ip: '192.168.0.8'),
        _context(found: [self]),
      );
      expect(check.warnings, isEmpty);
    });

    test('a project card at the IP warns, except this unit\'s own', () {
      var check = checkEasyntNetwork(
        _input(),
        _context(projectIps: ['192.168.0.20']),
      );
      expect(check.warnings[EasyntNetworkField.ip], [
        'Used by a projector in this project',
      ]);
      // The card at the unit's current address is the unit; it follows it.
      check = checkEasyntNetwork(
        _input(ip: '192.168.0.8'),
        _context(projectIps: ['192.168.0.8']),
      );
      expect(check.warnings, isEmpty);
    });

    test('another unit wins over a card, one line only', () {
      final other = easyntFakeDevice(mac: 'B8208E0000F9', ip: '192.168.0.20');
      final check = checkEasyntNetwork(
        _input(),
        _context(found: [other], projectIps: ['192.168.0.20']),
      );
      expect(check.warnings[EasyntNetworkField.ip], hasLength(1));
      expect(check.warnings[EasyntNetworkField.ip]!.single, startsWith('Also'));
    });

    test('another subnet than the PC', () {
      final check = checkEasyntNetwork(
        _input(ip: '10.0.0.50', gateway: '10.0.0.1', dns1: ''),
        _context(),
      );
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.ip], [
        kEasyntOtherSubnetWarning,
      ]);
    });

    test('the same subnet under the new mask is quiet', () {
      // Under /16 the PC's 192.168.0.5 and 192.168.7.9 share a network.
      final check = checkEasyntNetwork(
        _input(ip: '192.168.7.9', mask: '255.255.0.0', gateway: ''),
        _context(),
      );
      expect(check.warnings, isEmpty);
    });

    test('in use and another subnet are both said, in use first', () {
      final other = easyntFakeDevice(
        mac: 'B8208E0000F9',
        model: 'PT-FAKE2',
        ip: '10.0.0.50',
      );
      final check = checkEasyntNetwork(
        _input(ip: '10.0.0.50', gateway: ''),
        _context(found: [other]),
      );
      expect(check.warnings[EasyntNetworkField.ip], [
        'Also used by PT-FAKE2 (10.0.0.50)',
        kEasyntOtherSubnetWarning,
      ]);
    });

    test('no warning while the IP or mask has an error', () {
      final check = checkEasyntNetwork(
        _input(ip: '10.0.0.0', gateway: '172.16.0.1'),
        _context(),
      );
      expect(check.errors, isNotEmpty);
      expect(check.warnings, isEmpty);
    });
  });

  group('the change', () {
    test('static carries every field, an empty one as 0.0.0.0', () {
      final change = easyntNetworkChange(_input(gateway: '', dns2: ''));
      expect(change.dhcp, isFalse);
      expect(change.ip, '192.168.0.20');
      expect(change.mask, '255.255.255.0');
      expect(change.gateway, '0.0.0.0');
      expect(change.dns1, '192.168.0.1');
      expect(change.dns2, '0.0.0.0');
    });

    test('DHCP carries no static field', () {
      final change = easyntNetworkChange(_input(dhcp: true));
      expect(change.dhcp, isTrue);
      expect(change.ip, isNull);
      expect(change.mask, isNull);
    });
  });

  group('what differs from the unit', () {
    final unit = easyntFakeDevice(
      ip: '192.168.0.8',
      gateway: '192.168.0.1',
      dns1: '192.168.0.1',
    );

    test('the unit\'s own values are no change', () {
      final same = easyntNetworkChange(
        _input(ip: '192.168.0.8', gateway: '192.168.0.1', dns1: '192.168.0.1'),
      );
      expect(easyntNetworkDiffers(same, unit), isFalse);
    });

    test(
      'each field counts; an unset DNS 2 is one value however it is typed',
      () {
        for (final changed in [
          _input(
            ip: '192.168.0.9',
            gateway: '192.168.0.1',
            dns1: '192.168.0.1',
          ),
          _input(
            ip: '192.168.0.8',
            mask: '255.255.0.0',
            gateway: '192.168.0.1',
            dns1: '192.168.0.1',
          ),
          _input(
            ip: '192.168.0.8',
            gateway: '192.168.0.2',
            dns1: '192.168.0.1',
          ),
          _input(
            ip: '192.168.0.8',
            gateway: '192.168.0.1',
            dns1: '192.168.0.2',
          ),
          _input(
            ip: '192.168.0.8',
            gateway: '192.168.0.1',
            dns1: '192.168.0.1',
            dns2: '8.8.8.8',
          ),
        ]) {
          expect(
            easyntNetworkDiffers(easyntNetworkChange(changed), unit),
            isTrue,
          );
        }
        final zero = easyntNetworkChange(
          _input(
            ip: '192.168.0.8',
            gateway: '192.168.0.1',
            dns1: '192.168.0.1',
            dns2: '0.0.0.0',
          ),
        );
        expect(easyntNetworkDiffers(zero, unit), isFalse);
      },
    );

    test('DHCP differs only for a unit that is static', () {
      const dhcp = EasyntNetworkChange.dhcp();
      expect(easyntNetworkDiffers(dhcp, unit), isTrue);
      expect(easyntNetworkDiffers(dhcp, easyntFakeDevice(dhcp: true)), isFalse);
    });

    test('static on a unit that is on DHCP is a change even if equal', () {
      final onDhcp = easyntFakeDevice(ip: '192.168.0.8', dhcp: true);
      expect(
        easyntNetworkDiffers(
          easyntNetworkChange(_input(ip: '192.168.0.8', gateway: '')),
          onDhcp,
        ),
        isTrue,
      );
    });
  });

  group('what a fresh reply must show', () {
    final static20 = easyntNetworkChange(_input());

    test('static: the new IP and mask with DHCP off', () {
      expect(
        easyntNetworkShown(easyntFakeDevice(ip: '192.168.0.20'), static20),
        isTrue,
      );
      expect(
        easyntNetworkShown(easyntFakeDevice(ip: '192.168.0.8'), static20),
        isFalse,
      );
      expect(
        easyntNetworkShown(
          easyntFakeDevice(ip: '192.168.0.20', mask: '255.255.0.0'),
          static20,
        ),
        isFalse,
      );
      expect(
        easyntNetworkShown(
          easyntFakeDevice(ip: '192.168.0.20', dhcp: true),
          static20,
        ),
        isFalse,
      );
    });

    test('DHCP: DHCP on with a usable address', () {
      const dhcp = EasyntNetworkChange.dhcp();
      expect(
        easyntNetworkShown(
          easyntFakeDevice(ip: '192.168.0.31', dhcp: true),
          dhcp,
        ),
        isTrue,
      );
      expect(
        easyntNetworkShown(easyntFakeDevice(ip: '0.0.0.0', dhcp: true), dhcp),
        isFalse,
      );
      expect(easyntNetworkShown(easyntFakeDevice(), dhcp), isFalse);
    });

    test('messages say what was not seen', () {
      expect(
        easyntNetworkNotShownMessage(static20, null),
        'Not found at 192.168.0.20 after the change.',
      );
      expect(
        easyntNetworkNotShownMessage(
          static20,
          easyntFakeDevice(ip: '192.168.0.8'),
        ),
        'Not found at 192.168.0.20 after the change.',
      );
      const dhcp = EasyntNetworkChange.dhcp();
      expect(
        easyntNetworkNotShownMessage(dhcp, easyntFakeDevice()),
        'The projector still reports a static address.',
      );
      expect(
        easyntNetworkNotShownMessage(
          dhcp,
          easyntFakeDevice(ip: '0.0.0.0', dhcp: true),
        ),
        'DHCP is on, but the projector has no address yet.',
      );
    });
  });

  group('texts', () {
    test('the log line names the model and both addresses only', () {
      expect(
        easyntIpChangedLogText(
          model: 'PT-FAKE1',
          oldIp: '192.168.0.8',
          newIp: '192.168.0.20',
          cardsUpdated: 1,
        ),
        'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
        '192.168.0.20, project card updated',
      );
      expect(
        easyntIpChangedLogText(
          model: 'PT-FAKE1',
          oldIp: '192.168.0.8',
          newIp: '192.168.0.20',
          cardsUpdated: 0,
        ),
        'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
        '192.168.0.20',
      );
      expect(
        easyntIpChangedLogText(
          model: 'PT-FAKE1',
          oldIp: '192.168.0.8',
          newIp: '192.168.0.20',
          cardsUpdated: 2,
        ),
        endsWith(', 2 project cards updated'),
      );
    });

    test('the change text in the SET log', () {
      expect(
        easyntNetworkChangeText(easyntNetworkChange(_input()), '192.168.0.8'),
        'IP 192.168.0.8 -> 192.168.0.20',
      );
      expect(
        easyntNetworkChangeText(
          easyntNetworkChange(_input(ip: '192.168.0.8')),
          '192.168.0.8',
        ),
        'network settings',
      );
      expect(
        easyntNetworkChangeText(const EasyntNetworkChange.dhcp(), null),
        'DHCP on',
      );
    });

    test('the result line', () {
      expect(
        easyntNetworkAppliedMessage(
          dhcp: false,
          newIp: '192.168.0.20',
          moved: true,
          cardsUpdated: 1,
        ),
        'The projector is now at 192.168.0.20. Project card updated',
      );
      expect(
        easyntNetworkAppliedMessage(
          dhcp: true,
          newIp: '192.168.0.31',
          moved: true,
          cardsUpdated: 0,
        ),
        'DHCP is on, the projector is at 192.168.0.31',
      );
      expect(
        easyntNetworkAppliedMessage(
          dhcp: false,
          newIp: '192.168.0.8',
          moved: false,
          cardsUpdated: 0,
        ),
        'Network settings applied',
      );
    });
  });
}
