import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_configure_rules.dart'
    show easyntCheckFailedMessage;
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_network_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_table.dart'
    show hasUsableIp;
import 'package:projector_grid/features/workspace/domain/ip_input.dart'
    show isValidIpv4;

import '../helpers/easynt_fake_device.dart';

const _iface = '192.168.0.5';
const _pcWarning = 'This PC uses this address';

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

    // What static20 asks for: the new IP, mask and the gateway and DNS 1 of
    // _input(); the reply has to carry them all.
    EasyntDevice reply({
      String ip = '192.168.0.20',
      String mask = '255.255.255.0',
      bool dhcp = false,
    }) => easyntFakeDevice(
      ip: ip,
      mask: mask,
      dhcp: dhcp,
      gateway: '192.168.0.1',
      dns1: '192.168.0.1',
    );

    test('static: every address that was sent, with DHCP off', () {
      expect(easyntNetworkShown(reply(), static20), isTrue);
      expect(easyntNetworkShown(reply(ip: '192.168.0.8'), static20), isFalse);
      expect(easyntNetworkShown(reply(mask: '255.255.0.0'), static20), isFalse);
      expect(easyntNetworkShown(reply(dhcp: true), static20), isFalse);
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
        'Now at 192.168.0.20. Project card updated',
      );
      expect(
        easyntNetworkAppliedMessage(
          dhcp: true,
          newIp: '192.168.0.31',
          moved: true,
          cardsUpdated: 0,
        ),
        'DHCP is on, now at 192.168.0.31',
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

  group('round 2 of the network rules', () {
    test('QA-084 the PC\'s own address as the new IP is warned about', () {
      final check = checkEasyntNetwork(_input(ip: _iface), _context());
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.ip], contains(_pcWarning));
    });

    test('QA-084 another address is quiet about the PC', () {
      final check = checkEasyntNetwork(_input(), _context());
      expect(check.warnings[EasyntNetworkField.ip] ?? const [], isEmpty);
    });

    group('QA-088 a reply shows every field that was sent', () {
      // The unit as the SET left it, with the gateway and DNS 1 of _input().
      EasyntDevice reply({
        String ip = '192.168.0.20',
        String gateway = '192.168.0.1',
        String dns1 = '192.168.0.1',
        String? dns2,
        bool dhcp = false,
      }) => easyntFakeDevice(
        ip: ip,
        gateway: gateway,
        dns1: dns1,
        dns2: dns2,
        dhcp: dhcp,
      );

      final change = easyntNetworkChange(_input());

      test('the full set is shown', () {
        expect(easyntNetworkShown(reply(), change), isTrue);
      });

      test('a gateway that is still the old one is not shown', () {
        final asked = easyntNetworkChange(_input(gateway: '192.168.0.254'));
        expect(easyntNetworkShown(reply(), asked), isFalse);
        expect(
          easyntNetworkShown(reply(gateway: '192.168.0.254'), asked),
          isTrue,
        );
      });

      test('a DNS that is still the old one is not shown', () {
        final asked = easyntNetworkChange(
          _input(dns1: '8.8.8.8', dns2: '8.8.4.4'),
        );
        expect(easyntNetworkShown(reply(), asked), isFalse);
        expect(
          easyntNetworkShown(reply(dns1: '8.8.8.8', dns2: '8.8.4.4'), asked),
          isTrue,
        );
        expect(
          easyntNetworkShown(reply(dns1: '8.8.8.8'), asked),
          isFalse,
          reason: 'DNS 2 not shown',
        );
      });

      test('an unset gateway or DNS is shown as unset', () {
        final asked = easyntNetworkChange(
          _input(gateway: '', dns1: '', dns2: ''),
        );
        final unset = easyntFakeDevice(ip: '192.168.0.20');
        expect(easyntNetworkShown(unset, asked), isTrue);
        expect(easyntNetworkShown(reply(), asked), isFalse);
      });
    });

    group('QA-089 a gateway or DNS no host can have', () {
      String? gatewayError(String gateway) => checkEasyntNetwork(
        _input(gateway: gateway),
        _context(),
      ).errors[EasyntNetworkField.gateway];

      test('the gateway cannot be the projector itself', () {
        expect(
          gatewayError('192.168.0.20'),
          'The gateway cannot be the projector\'s own address',
        );
      });

      test('the gateway cannot be the network or broadcast address', () {
        expect(
          gatewayError('192.168.0.0'),
          'This is the network address of the subnet',
        );
        expect(
          gatewayError('192.168.0.255'),
          'This is the broadcast address of the subnet',
        );
      });

      test('a gateway in 0.x, 127.x or 224 and up is refused, 0.0.0.0 and '
          'empty are unset', () {
        for (final g in [
          '0.0.0.5',
          '127.0.0.1',
          '224.0.0.1',
          '239.1.1.1',
          '255.255.255.255',
        ]) {
          expect(
            gatewayError(g),
            'A projector cannot use this address',
            reason: g,
          );
        }
        expect(gatewayError('0.0.0.0'), isNull);
        expect(gatewayError(''), isNull);
        expect(gatewayError('192.168.0.1'), isNull);
        expect(gatewayError('10.0.0.1'), isNull, reason: 'a warning only');
      });

      test('a DNS in the same ranges is refused', () {
        for (final field in ['dns1', 'dns2']) {
          for (final dns in [
            '0.1.2.3',
            '127.0.0.1',
            '224.0.0.1',
            '255.255.255.255',
          ]) {
            final check = checkEasyntNetwork(
              _input(
                dns1: field == 'dns1' ? dns : '',
                dns2: field == 'dns2' ? dns : '',
              ),
              _context(),
            );
            expect(
              check.errors[field == 'dns1'
                  ? EasyntNetworkField.dns1
                  : EasyntNetworkField.dns2],
              'A projector cannot use this address',
              reason: '$field $dns',
            );
          }
        }
        final ok = checkEasyntNetwork(
          _input(dns1: '0.0.0.0', dns2: '8.8.8.8'),
          _context(),
        );
        expect(ok.valid, isTrue);
      });
    });

    test('QA-090 isValidIpv4 and parseIpv4 agree on every odd form', () {
      for (final text in [
        '192.168.0.20',
        '0.0.0.0',
        '255.255.255.255',
        '',
        '1.2.3',
        '1.2.3.4.5',
        '256.1.1.1',
        '-1.0.0.1',
        '+1.2.3.4',
        ' 1.2.3.4',
        '1.2.3.4\n',
        '010.0.0.1',
        '192.168.0.1/24',
        '1.2.3.4x',
      ]) {
        expect(isValidIpv4(text), parseIpv4(text) != null, reason: text);
      }
    });

    test('QA-090 a reported address with a sign or a leading zero is not '
        'usable', () {
      for (final ip in ['+1.2.3.4', '01.2.3.4', '1.2.3.+4', '1.2.3']) {
        expect(hasUsableIp(easyntFakeDevice(ip: ip)), isFalse, reason: ip);
      }
      expect(hasUsableIp(easyntFakeDevice(ip: '1.2.3.4')), isTrue);
    });

    test('QA-091 a link-local address after DHCP is not the DHCP answer', () {
      const dhcp = EasyntNetworkChange.dhcp();
      expect(
        easyntNetworkShown(
          easyntFakeDevice(
            ip: '169.254.10.20',
            mask: '255.255.0.0',
            dhcp: true,
          ),
          dhcp,
        ),
        isFalse,
      );
      expect(
        easyntNetworkShown(
          easyntFakeDevice(ip: '169.253.10.20', dhcp: true),
          dhcp,
        ),
        isTrue,
      );
    });

    test('QA-091 the result names the link-local address', () {
      expect(
        easyntNetworkNotShownMessage(
          const EasyntNetworkChange.dhcp(),
          easyntFakeDevice(
            ip: '169.254.10.20',
            mask: '255.255.0.0',
            dhcp: true,
          ),
        ),
        'DHCP is on, but no DHCP server gave the projector an address '
        '(169.254.10.20)',
      );
      expect(isLinkLocalAddress('169.254.0.1'), isTrue);
      expect(isLinkLocalAddress('169.255.0.1'), isFalse);
      expect(isLinkLocalAddress(null), isFalse);
    });

    test('QA-088 a unit seen at the asked address with other settings says '
        'so', () {
      final change = easyntNetworkChange(_input(gateway: '192.168.0.254'));
      expect(
        easyntNetworkNotShownMessage(
          change,
          easyntFakeDevice(ip: '192.168.0.20', gateway: '192.168.0.1'),
        ),
        'The projector still reports the old network settings.',
      );
    });

    test('UI-R-102 only the messages for an unfinished field are format '
        'messages', () {
      for (final m in [
        kEasyntAddressError,
        kEasyntMaskError,
        'Enter an IP address',
        'Enter a subnet mask',
      ]) {
        expect(isEasyntFormatError(m), isTrue, reason: m);
      }
      for (final m in [
        'This is the network address of the subnet',
        'This is the broadcast address of the subnet',
        'A projector cannot use this address',
        kEasyntGatewayIsUnitError,
      ]) {
        expect(isEasyntFormatError(m), isFalse, reason: m);
      }
    });

    group('which cards follow a unit', () {
      final unit = easyntFakeDevice(ip: '192.168.0.8');
      final twin = easyntFakeDevice(mac: 'B8208E0000F9', ip: '192.168.0.8');
      final other = easyntFakeDevice(mac: 'B8208E0000F8', ip: '192.168.0.9');

      EasyntCardMove move({
        List<EasyntDevice> found = const [],
        List<String> cards = const ['192.168.0.8'],
        String newIp = '192.168.0.20',
      }) => easyntCardMove(
        device: unit,
        newIp: newIp,
        foundUnits: found,
        projectIps: cards,
      );

      test('a card at the old address follows a unit that was alone there', () {
        expect(move(), EasyntCardMove.move);
        expect(move(found: [unit, other]), EasyntCardMove.move);
      });

      test('QA-086 another unit on the old address keeps the card', () {
        expect(move(found: [unit, twin]), EasyntCardMove.shared);
        expect(move(found: [twin]), EasyntCardMove.shared);
      });

      test('QA-087 a card already at the new address keeps the card', () {
        expect(
          move(cards: ['192.168.0.8', '192.168.0.20']),
          EasyntCardMove.taken,
        );
      });

      test('no card at the old address, or no move, is none', () {
        expect(move(cards: ['192.168.0.9']), EasyntCardMove.none);
        expect(move(newIp: '192.168.0.8'), EasyntCardMove.none);
        expect(
          easyntCardMove(
            device: easyntFakeDevice(ip: null),
            newIp: '192.168.0.20',
            foundUnits: const [],
            projectIps: const ['192.168.0.8'],
          ),
          EasyntCardMove.none,
        );
      });

      test('the reasons', () {
        expect(
          easyntCardNotMovedReason(
            EasyntCardMove.shared,
            oldIp: '192.168.0.8',
            newIp: '192.168.0.20',
          ),
          'several projectors used 192.168.0.8',
        );
        expect(
          easyntCardNotMovedReason(
            EasyntCardMove.taken,
            oldIp: '192.168.0.8',
            newIp: '192.168.0.20',
          ),
          '192.168.0.20 is already in the project',
        );
        expect(
          easyntCardNotMovedReason(
            EasyntCardMove.move,
            oldIp: '192.168.0.8',
            newIp: '192.168.0.20',
          ),
          isNull,
        );
      });
    });

    test('QA-086 / QA-087 / QA-094 the log and result lines', () {
      expect(
        easyntIpChangedLogText(
          model: 'PT-FAKE1',
          oldIp: '192.168.0.8',
          newIp: '192.168.0.20',
          cardsUpdated: 0,
          cardNotMovedReason: 'several projectors used 192.168.0.8',
        ),
        'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
        '192.168.0.20, project card not updated: several projectors used '
        '192.168.0.8',
      );
      expect(
        easyntNetworkAppliedMessage(
          dhcp: false,
          newIp: '192.168.0.20',
          moved: true,
          cardsUpdated: 0,
          cardNotMovedReason: '192.168.0.20 is already in the project',
        ),
        'Now at 192.168.0.20. Card not updated: 192.168.0.20 is already in '
        'the project',
      );
      expect(
        easyntIpUnconfirmedLogText(model: 'PT-FAKE1', newIp: '192.168.0.20'),
        'Projector Network Setup: PT-FAKE1 IP change to 192.168.0.20 not '
        'confirmed, project card not updated',
      );
    });

    group('QA-095 how far a reply shows a change', () {
      // The unit before: .8 with gateway and DNS 1 192.168.0.1.
      final before = easyntFakeDevice(
        ip: '192.168.0.8',
        gateway: '192.168.0.1',
        dns1: '192.168.0.1',
      );

      EasyntDevice reply({
        String ip = '192.168.0.20',
        String mask = '255.255.255.0',
        String gateway = '192.168.0.1',
        String dns1 = '192.168.0.1',
        bool dhcp = false,
      }) => easyntFakeDevice(
        ip: ip,
        mask: mask,
        gateway: gateway,
        dns1: dns1,
        dhcp: dhcp,
      );

      EasyntNetworkSeen seen(EasyntDevice fresh, EasyntNetworkChange change) =>
          easyntNetworkSeen(fresh, change, before);

      test('everything shown is confirmed', () {
        expect(
          seen(reply(), easyntNetworkChange(_input())),
          EasyntNetworkSeen.confirmed,
        );
      });

      test('a move seen by IP and mask with another DNS or gateway is '
          'confirmed with a note', () {
        final dns = easyntNetworkChange(_input(dns1: '192.168.0.53'));
        expect(seen(reply(), dns), EasyntNetworkSeen.confirmedOtherSettings);
        final gateway = easyntNetworkChange(_input(gateway: '192.168.0.254'));
        expect(
          seen(reply(), gateway),
          EasyntNetworkSeen.confirmedOtherSettings,
        );
      });

      test('a stale reply, or DHCP still on, is not yet', () {
        final change = easyntNetworkChange(_input());
        expect(
          seen(reply(ip: '192.168.0.8'), change),
          EasyntNetworkSeen.notYet,
        );
        expect(
          seen(reply(mask: '255.255.0.0'), change),
          EasyntNetworkSeen.notYet,
        );
        expect(seen(reply(dhcp: true), change), EasyntNetworkSeen.notYet);
      });

      test('a change that leaves IP and mask alone needs every field', () {
        final change = easyntNetworkChange(
          _input(ip: '192.168.0.8', gateway: '192.168.0.254'),
        );
        expect(
          seen(reply(ip: '192.168.0.8'), change),
          EasyntNetworkSeen.notYet,
        );
        expect(
          seen(reply(ip: '192.168.0.8', gateway: '192.168.0.254'), change),
          EasyntNetworkSeen.confirmed,
        );
      });

      test('DHCP: only an address a server gave', () {
        const dhcp = EasyntNetworkChange.dhcp();
        expect(
          seen(reply(ip: '192.168.0.31', dhcp: true), dhcp),
          EasyntNetworkSeen.confirmed,
        );
        expect(
          seen(reply(ip: '169.254.10.20', dhcp: true), dhcp),
          EasyntNetworkSeen.notYet,
        );
      });

      test('the lines say it', () {
        expect(
          easyntNetworkAppliedMessage(
            dhcp: false,
            newIp: '192.168.0.20',
            moved: true,
            cardsUpdated: 1,
            otherNotShown: true,
          ),
          'Now at 192.168.0.20. Project card updated. '
          'Gateway or DNS not shown as set',
        );
        expect(
          easyntIpChangedLogText(
            model: 'PT-FAKE1',
            oldIp: '192.168.0.8',
            newIp: '192.168.0.20',
            cardsUpdated: 1,
            otherNotShown: true,
          ),
          'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
          '192.168.0.20, project card updated, gateway or DNS not shown as '
          'set',
        );
      });
    });

    group('QA-097 an address still being typed or one that never will be', () {
      test('prefixes of an address', () {
        for (final t in [
          '',
          '1',
          '19',
          '192',
          '192.',
          '192.168.',
          '192.168.0.',
          '192.168.0.2',
          '192.168.0.255',
          '0',
          '0.',
          '10.0.0.1',
          '255.255.255.255',
        ]) {
          expect(isIpv4Prefix(t), isTrue, reason: '"$t"');
        }
      });

      test('what can never become one', () {
        for (final t in [
          '192.168.0.1/24',
          '192.168.0.300',
          '256',
          '300.',
          '01',
          '010.0.0.1',
          '192.168.0.20 ',
          ' 192.168.0.20',
          '1.2.3.4.5',
          '192.168.0.1.',
          '1..2',
          '.',
          '.1',
          'abc',
          '-1',
          '1,2',
          '192.168.0.256',
        ]) {
          expect(isIpv4Prefix(t), isFalse, reason: '"$t"');
        }
      });

      test('prefixes of a subnet mask', () {
        for (final t in [
          '',
          '2',
          '255',
          '255.',
          '255.255.',
          '255.255.255.',
          '255.255.255.0',
          '255.255.255.252',
          '255.128',
          '128.0.0.0',
          '2',
        ]) {
          expect(isHostMaskPrefix(t), isTrue, reason: '"$t"');
        }
      });

      test('what can never become a mask', () {
        for (final t in [
          '255.0.255.0',
          '255.255.255.255',
          '255.255.255.254',
          '0.0.0.0',
          '0',
          '255.255.255.3',
          '10.',
          '255.255.255.0 ',
          'x',
        ]) {
          expect(isHostMaskPrefix(t), isFalse, reason: '"$t"');
        }
      });

      test('by field', () {
        expect(
          easyntTextCanBecomeValid(EasyntNetworkField.mask, '255.255.'),
          isTrue,
        );
        expect(
          easyntTextCanBecomeValid(EasyntNetworkField.ip, '255.255.'),
          isTrue,
        );
        expect(
          easyntTextCanBecomeValid(EasyntNetworkField.mask, '10.'),
          isFalse,
        );
        expect(
          easyntTextCanBecomeValid(EasyntNetworkField.gateway, '1.2.3.4.5'),
          isFalse,
        );
      });
    });

    test('MISS 1 a link-local static IP is warned about instead of another '
        'subnet', () {
      final check = checkEasyntNetwork(
        _input(ip: '169.254.10.20', mask: '255.255.0.0'),
        _context(),
      );
      expect(check.valid, isTrue);
      expect(check.warnings[EasyntNetworkField.ip], [kEasyntLinkLocalWarning]);
      expect(
        kEasyntLinkLocalWarning,
        'Link-local address: other devices may not reach it',
      );
    });

    test('the check that threw says the change went in', () {
      expect(
        easyntCheckFailedMessage(const SocketException('no route')),
        'Applied, but the check failed: no route',
      );
    });

    test('the unconfirmed line by kind of change', () {
      String text(EasyntNetworkChange change) =>
          easyntNetworkUnconfirmedLogText(
            model: 'PT-FAKE1',
            change: change,
            currentIp: '192.168.0.8',
          );
      expect(
        text(easyntNetworkChange(_input())),
        'Projector Network Setup: PT-FAKE1 IP change to 192.168.0.20 not '
        'confirmed, project card not updated',
      );
      expect(
        text(const EasyntNetworkChange.dhcp()),
        'Projector Network Setup: PT-FAKE1 DHCP change not confirmed, '
        'project card not updated',
      );
      expect(
        text(easyntNetworkChange(_input(ip: '192.168.0.8'))),
        'Projector Network Setup: PT-FAKE1 network settings change not '
        'confirmed',
      );
    });

    test('QA-099 a confirmed settings-only change names the model only', () {
      expect(
        easyntNetworkSettingsConfirmedLogText(model: 'PT-FAKE1'),
        'Projector Network Setup: PT-FAKE1 network settings confirmed',
      );
    });
  });
}
