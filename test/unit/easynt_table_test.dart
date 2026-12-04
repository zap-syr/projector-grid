import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_table.dart';

import '../helpers/easynt_fake_device.dart';

void main() {
  group('formatMac', () {
    test('groups 12 hex characters in pairs, upper case', () {
      expect(formatMac('b8208e0000f2'), 'B8:20:8E:00:00:F2');
    });

    test('leaves anything that is not 12 characters as it is', () {
      expect(formatMac('B8208E'), 'B8208E');
    });
  });

  group('sortEasyntDevices', () {
    List<String> order(List<EasyntDevice> d) => [
      for (final x in sortEasyntDevices(d)) x.mac,
    ];

    test('orders IPs numerically, not as strings', () {
      expect(
        order([
          easyntFakeDevice(mac: 'A', ip: '192.168.0.10'),
          easyntFakeDevice(mac: 'B', ip: '192.168.0.9'),
          easyntFakeDevice(mac: 'C', ip: '10.0.4.15'),
        ]),
        ['C', 'B', 'A'],
      );
    });

    test('breaks a shared IP by MAC so those units group', () {
      expect(
        order([
          easyntFakeDevice(mac: 'B8208E0000F3', ip: '192.168.0.8'),
          easyntFakeDevice(mac: 'B8208E0000F1', ip: '192.168.0.8'),
          easyntFakeDevice(mac: 'B8208E0000F2', ip: '192.168.0.7'),
        ]),
        ['B8208E0000F2', 'B8208E0000F1', 'B8208E0000F3'],
      );
    });

    test('puts units without an IP last', () {
      expect(
        order([
          easyntFakeDevice(mac: 'A', ip: null),
          easyntFakeDevice(mac: 'B', ip: '192.168.0.200'),
        ]),
        ['B', 'A'],
      );
    });

    test('does not change the list it is given', () {
      final input = [
        easyntFakeDevice(mac: 'A', ip: '192.168.0.10'),
        easyntFakeDevice(mac: 'B', ip: '192.168.0.9'),
      ];
      sortEasyntDevices(input);
      expect(input.first.mac, 'A');
    });
  });

  group('sharedIps', () {
    test('holds the IPs two or more units report', () {
      final shared = sharedIps([
        easyntFakeDevice(mac: 'A', ip: '192.168.0.8'),
        easyntFakeDevice(mac: 'B', ip: '192.168.0.8'),
        easyntFakeDevice(mac: 'C', ip: '192.168.0.9'),
        easyntFakeDevice(mac: 'D', ip: null),
        easyntFakeDevice(mac: 'E', ip: null),
      ]);
      expect(shared, {'192.168.0.8'});
    });

    test('is empty when every IP is different', () {
      expect(
        sharedIps([
          easyntFakeDevice(mac: 'A', ip: '192.168.0.8'),
          easyntFakeDevice(mac: 'B', ip: '192.168.0.9'),
        ]),
        isEmpty,
      );
    });
  });

  group('isOtherSubnet', () {
    test('compares under the unit\'s own /24 mask', () {
      final same = easyntFakeDevice(ip: '192.168.0.250');
      final other = easyntFakeDevice(ip: '192.168.1.250');
      expect(isOtherSubnet(same, '192.168.0.5'), isFalse);
      expect(isOtherSubnet(other, '192.168.0.5'), isTrue);
    });

    test('a /16 mask makes the third octet irrelevant', () {
      final unit = easyntFakeDevice(ip: '192.168.1.250', mask: '255.255.0.0');
      expect(isOtherSubnet(unit, '192.168.0.5'), isFalse);
      expect(isOtherSubnet(unit, '192.169.0.5'), isTrue);
    });

    test('a unit with no mask is taken as /24', () {
      final unit = easyntFakeDevice(ip: '192.168.1.250', mask: null);
      expect(isOtherSubnet(unit, '192.168.0.5'), isTrue);
      final near = easyntFakeDevice(ip: '192.168.0.250', mask: null);
      expect(isOtherSubnet(near, '192.168.0.5'), isFalse);
    });

    test('a unit with no IP cannot be placed, so it is not flagged', () {
      expect(isOtherSubnet(easyntFakeDevice(ip: null), '192.168.0.5'), isFalse);
    });
  });

  group('selection', () {
    final devices = [
      easyntFakeDevice(mac: 'A', ip: '192.168.0.8'),
      easyntFakeDevice(
        mac: 'B',
        ip: '192.168.0.9',
        status: EasyntAccountStatus.setUp,
      ),
      easyntFakeDevice(mac: 'C', ip: '10.0.4.15'),
      easyntFakeDevice(
        mac: 'D',
        ip: '192.168.0.60',
        protocol: '0003',
        status: EasyntAccountStatus.unsupported,
      ),
      easyntFakeDevice(mac: 'E', ip: '192.168.0.11'),
    ];

    test('notSetUpCount counts every not-set-up unit', () {
      expect(notSetUpCount(devices), 3);
    });

    test('selectable skips another subnet and unsupported units', () {
      expect(selectableMacs(devices, '192.168.0.5'), {'A', 'B', 'E'});
    });

    test('notSetUpSelectable is the enabled not-set-up units only', () {
      expect(notSetUpSelectableMacs(devices, '192.168.0.5'), {'A', 'E'});
    });
  });

  group('texts', () {
    test('answeredSummary has a singular and a none form', () {
      expect(answeredSummary(0), 'No projectors answered');
      expect(answeredSummary(1), '1 projector answered');
      expect(answeredSummary(7), '7 projectors answered');
    });

    test('otherSubnetNotice is null unless every unit is elsewhere', () {
      final here = easyntFakeDevice(mac: 'A', ip: '192.168.0.9');
      final there = easyntFakeDevice(mac: 'B', ip: '10.0.4.15');
      expect(otherSubnetNotice([], '192.168.0.5'), isNull);
      expect(otherSubnetNotice([here, there], '192.168.0.5'), isNull);
    });

    test('otherSubnetNotice picks the singular for one unit', () {
      final there = easyntFakeDevice(mac: 'B', ip: '10.0.4.15');
      final notice = otherSubnetNotice([there], '192.168.0.5')!;
      expect(
        notice.strip,
        'It answered the broadcast but is on another subnet, so it is not '
        'reachable until its IP is changed. Use Configure to put it on this '
        'subnet.',
      );
      expect(notice.footer, 'Change its IP to this subnet before adding it');
    });

    test('otherSubnetNotice picks the plural for several units', () {
      final notice = otherSubnetNotice([
        easyntFakeDevice(mac: 'B', ip: '10.0.4.15'),
        easyntFakeDevice(mac: 'C', ip: '10.0.4.16'),
      ], '192.168.0.5')!;
      expect(
        notice.strip,
        'They answered the broadcast but are on another subnet, so they are '
        'not reachable until their IP is changed. Use Configure to put them '
        'on this subnet.',
      );
      expect(
        notice.footer,
        'Change their IP to this subnet before adding them',
      );
    });
  });
}
