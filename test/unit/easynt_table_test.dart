import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_table.dart';

import '../helpers/easynt_fake_device.dart';

const _iface = '192.168.0.5';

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
      for (final x in sortEasyntDevices(d, _iface)) x.mac,
    ];

    test('orders IPs numerically, not as strings', () {
      expect(
        order([
          easyntFakeDevice(mac: 'A', ip: '192.168.0.10'),
          easyntFakeDevice(mac: 'B', ip: '192.168.0.9'),
          easyntFakeDevice(mac: 'C', ip: '192.168.0.100'),
        ]),
        ['B', 'A', 'C'],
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

    test('units on the chosen network come first, then the others, then '
        'unsupported ones', () {
      expect(
        order([
          easyntFakeDevice(
            mac: 'U',
            ip: '192.168.0.2',
            protocol: '0003',
            status: EasyntAccountStatus.unsupported,
          ),
          easyntFakeDevice(mac: 'O', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'H', ip: '192.168.0.200'),
          easyntFakeDevice(mac: 'G', ip: '192.168.0.9'),
        ]),
        ['G', 'H', 'O', 'U'],
      );
    });

    test('units with no usable IP sit with the other subnets, last in '
        'their group', () {
      expect(
        order([
          easyntFakeDevice(mac: 'N', ip: null),
          easyntFakeDevice(mac: 'Z', ip: '0.0.0.0'),
          easyntFakeDevice(mac: 'O', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'H', ip: '192.168.0.9'),
        ]),
        ['H', 'Z', 'O', 'N'],
      );
    });

    test('does not change the list it is given', () {
      final input = [
        easyntFakeDevice(mac: 'A', ip: '192.168.0.10'),
        easyntFakeDevice(mac: 'B', ip: '192.168.0.9'),
      ];
      sortEasyntDevices(input, _iface);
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

    test('an IP that is no address at all is not shared', () {
      expect(
        sharedIps([
          easyntFakeDevice(mac: 'A', ip: '0.0.0.0', mask: '0.0.0.0'),
          easyntFakeDevice(mac: 'B', ip: '0.0.0.0', mask: '0.0.0.0'),
        ]),
        isEmpty,
      );
    });
  });

  group('subnet', () {
    test('compares under the unit\'s own /24 mask', () {
      final same = easyntFakeDevice(ip: '192.168.0.250');
      final other = easyntFakeDevice(ip: '192.168.1.250');
      expect(isOtherSubnet(same, _iface), isFalse);
      expect(isOtherSubnet(other, _iface), isTrue);
    });

    test('a /16 mask makes the third octet irrelevant', () {
      final unit = easyntFakeDevice(ip: '192.168.1.250', mask: '255.255.0.0');
      expect(isOtherSubnet(unit, _iface), isFalse);
      expect(isOtherSubnet(unit, '192.169.0.5'), isTrue);
    });

    test('a unit with no mask is taken as /24', () {
      final unit = easyntFakeDevice(ip: '192.168.1.250', mask: null);
      expect(isOtherSubnet(unit, _iface), isTrue);
      final near = easyntFakeDevice(ip: '192.168.0.250', mask: null);
      expect(isOtherSubnet(near, _iface), isFalse);
    });

    test('no IP, 0.0.0.0 or a 0.0.0.0 mask count as another subnet', () {
      expect(isOtherSubnet(easyntFakeDevice(ip: null), _iface), isTrue);
      expect(
        isOtherSubnet(easyntFakeDevice(ip: '0.0.0.0', mask: '0.0.0.0'), _iface),
        isTrue,
      );
      expect(
        isOtherSubnet(
          easyntFakeDevice(ip: '10.1.2.3', mask: '0.0.0.0'),
          _iface,
        ),
        isTrue,
      );
    });

    test('only a unit with a usable IP gets the other subnet pill', () {
      expect(
        showsOtherSubnetPill(easyntFakeDevice(ip: '10.0.4.15'), _iface),
        isTrue,
      );
      expect(
        showsOtherSubnetPill(easyntFakeDevice(ip: '192.168.0.9'), _iface),
        isFalse,
      );
      expect(showsOtherSubnetPill(easyntFakeDevice(ip: null), _iface), isFalse);
      expect(
        showsOtherSubnetPill(easyntFakeDevice(ip: '0.0.0.0'), _iface),
        isFalse,
      );
      expect(
        showsOtherSubnetPill(
          easyntFakeDevice(ip: '10.1.2.3', mask: '0.0.0.0'),
          _iface,
        ),
        isFalse,
      );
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
      easyntFakeDevice(mac: 'F', ip: '192.168.0.8'),
    ];

    test('notSetUpCount counts every not-set-up unit', () {
      expect(notSetUpCount(devices), 4);
    });

    test('every unit but an unsupported one can be ticked', () {
      expect(selectableMacs(devices, setupAvailable: true), {
        'A',
        'B',
        'C',
        'E',
        'F',
      });
    });

    test('the not set up chip selects the not-set-up units it counts', () {
      expect(notSetUpSelectableMacs(devices, setupAvailable: true), {
        'A',
        'C',
        'E',
        'F',
      });
      expect(
        notSetUpSelectableMacs(devices, setupAvailable: true).length,
        notSetUpCount(devices),
      );
    });

    test('without the setup account a not-set-up unit cannot be ticked', () {
      expect(selectableMacs(devices, setupAvailable: false), {'B'});
      expect(notSetUpSelectableMacs(devices, setupAvailable: false), isEmpty);
      for (final d in devices) {
        expect(
          isSelectable(d, setupAvailable: false),
          d.canSet && d.accountStatus != EasyntAccountStatus.notSetUp,
          reason: d.mac,
        );
      }
    });

    test('the setup notice shows only for a unit the build would block', () {
      expect(showsSetupUnavailableNotice(devices, setupAvailable: true), false);
      expect(showsSetupUnavailableNotice(devices, setupAvailable: false), true);
      // A set-up unit and an unsupported one are not blocked by the build.
      expect(
        showsSetupUnavailableNotice([
          devices[1],
          devices[3],
        ], setupAvailable: false),
        false,
      );
      expect(
        showsSetupUnavailableNotice(const [], setupAvailable: false),
        false,
      );
    });

    test('addable: ticked, on this subnet, without a shared IP', () {
      expect(
        addableMacs(
          devices,
          {'A', 'B', 'C', 'E', 'F'},
          _iface,
          setupAvailable: true,
        ),
        {'B', 'E'},
      );
    });

    test('addable never holds a unit that is not ticked', () {
      expect(addableMacs(devices, {'B'}, _iface, setupAvailable: true), {'B'});
      expect(
        addableMacs(devices, <String>{}, _iface, setupAvailable: true),
        isEmpty,
      );
    });

    test('footer says what Add selected does for none, one, some and none '
        'addable', () {
      String say(int selected, int addable) =>
          selectionFooter(selected: selected, addable: addable);
      expect(say(0, 0), 'Select projectors to configure or add them');
      expect(say(1, 1), 'The selected projector can be added');
      expect(say(3, 2), '2 of the selected can be added');
      expect(say(3, 3), '3 of the selected can be added');
      expect(say(3, 0), 'None of the selected can be added');
    });

    test('selectionFooter says the selected projector cannot be added for one '
        'unit', () {
      expect(
        selectionFooter(selected: 1, addable: 0),
        'The selected projector cannot be added',
      );
      expect(
        selectionFooter(selected: 2, addable: 0),
        'None of the selected can be added',
      );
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
      expect(otherSubnetNotice([], _iface, setupAvailable: true), isNull);
      expect(
        otherSubnetNotice([here, there], _iface, setupAvailable: true),
        isNull,
      );
    });

    test('otherSubnetNotice picks the singular for one unit', () {
      final there = easyntFakeDevice(mac: 'B', ip: '10.0.4.15');
      final notice = otherSubnetNotice([there], _iface, setupAvailable: true)!;
      expect(
        notice.strip,
        'It answered the broadcast but is on another subnet, so it is not '
        'reachable until its IP is changed. Select it and use Configure to '
        'put it on this subnet.',
      );
      expect(notice.footer, 'Change its IP to this subnet before adding it');
    });

    test('otherSubnetNotice picks the plural for several units', () {
      final notice = otherSubnetNotice(
        [
          easyntFakeDevice(mac: 'B', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'C', ip: '10.0.4.16'),
        ],
        _iface,
        setupAvailable: true,
      )!;
      expect(
        notice.strip,
        'They answered the broadcast but are on another subnet, so they are '
        'not reachable until their IP is changed. Select them and use '
        'Configure to put them on this subnet.',
      );
      expect(
        notice.footer,
        'Change their IP to this subnet before adding them',
      );
    });

    test('otherSubnetNotice drops the Configure sentence when no unit can be '
        'selected', () {
      final one = otherSubnetNotice(
        [easyntFakeDevice(mac: 'B', ip: '10.0.4.15')],
        _iface,
        setupAvailable: false,
      )!;
      expect(
        one.strip,
        'It answered the broadcast but is on another subnet, so it is not '
        'reachable until its IP is changed.',
      );
      expect(one.footer, 'Change its IP to this subnet before adding it');

      final several = otherSubnetNotice(
        [
          easyntFakeDevice(mac: 'B', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'C', ip: '10.0.4.16'),
        ],
        _iface,
        setupAvailable: false,
      )!;
      expect(
        several.strip,
        'They answered the broadcast but are on another subnet, so they are '
        'not reachable until their IP is changed.',
      );
      expect(
        several.footer,
        'Change their IP to this subnet before adding them',
      );

      // Unsupported units can never be selected, whatever the build.
      for (final available in [true, false]) {
        final unsupported = otherSubnetNotice(
          [
            easyntFakeDevice(
              mac: 'U',
              ip: '10.0.4.17',
              protocol: '0003',
              status: EasyntAccountStatus.unsupported,
            ),
          ],
          _iface,
          setupAvailable: available,
        )!;
        expect(unsupported.strip, isNot(contains('use Configure')));
      }
    });

    test('otherSubnetNotice keeps the Configure sentence when a unit can be '
        'selected', () {
      // A set-up unit is selectable even without the setup account.
      final setUp = otherSubnetNotice(
        [
          easyntFakeDevice(
            mac: 'S',
            ip: '10.0.4.15',
            status: EasyntAccountStatus.setUp,
          ),
        ],
        _iface,
        setupAvailable: false,
      )!;
      expect(
        setUp.strip,
        endsWith('Select it and use Configure to put it on this subnet.'),
      );

      // Not-set-up units are selectable while setup is available.
      final notSetUp = otherSubnetNotice(
        [
          easyntFakeDevice(mac: 'B', ip: '10.0.4.15'),
          easyntFakeDevice(mac: 'C', ip: '10.0.4.16'),
        ],
        _iface,
        setupAvailable: true,
      )!;
      expect(
        notSetUp.strip,
        endsWith('Select them and use Configure to put them on this subnet.'),
      );

      // One selectable unit among the others is enough.
      final mixed = otherSubnetNotice(
        [
          easyntFakeDevice(mac: 'B', ip: '10.0.4.15'),
          easyntFakeDevice(
            mac: 'S',
            ip: '10.0.4.16',
            status: EasyntAccountStatus.setUp,
          ),
        ],
        _iface,
        setupAvailable: false,
      )!;
      expect(mixed.strip, contains('and use Configure'));
    });
  });
}
