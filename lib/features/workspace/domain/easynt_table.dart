/// Pure helpers behind the Projector Network Setup table: how a unit is
/// shown, ordered, flagged and counted. Widgets only call these.
library;

import 'easynt_device.dart';
import '../../../core/net/ipv4.dart';
import 'ip_sort.dart';

/// `B8208E0000F2` as `B8:20:8E:00:00:F2`. Anything that is not 12 characters
/// is returned as it came.
String formatMac(String mac) {
  if (mac.length != 12) return mac;
  final upper = mac.toUpperCase();
  return [for (var i = 0; i < 12; i += 2) upper.substring(i, i + 2)].join(':');
}

int? _ipToInt(String? ip) => ip == null ? null : parseIpv4(ip);

const int _slash24 = 0xFFFFFF00;

/// Whether the unit reports an address the app could reach: an IP that is
/// not `0.0.0.0`, under a mask that is not `0.0.0.0` (that mask would put
/// every address on every network).
bool hasUsableIp(EasyntDevice device) {
  final ip = _ipToInt(device.ipAddress);
  if (ip == null || ip == 0) return false;
  final mask = device.subnetMask;
  return mask == null || _ipToInt(mask) != 0;
}

/// Whether [device] is not on the network of [interfaceAddress]: its IP is
/// elsewhere under the unit's own subnet mask (/24 when it reports none), or
/// it has no usable IP at all.
bool isOtherSubnet(EasyntDevice device, String interfaceAddress) {
  if (!hasUsableIp(device)) return true;
  final unit = _ipToInt(device.ipAddress)!;
  final iface = _ipToInt(interfaceAddress);
  if (iface == null) return true;
  final mask = _ipToInt(device.subnetMask) ?? _slash24;
  return (unit & mask) != (iface & mask);
}

/// Whether the row says `other subnet`: a real address that is elsewhere. A
/// unit with no usable IP is gated the same way but has nothing to say.
bool showsOtherSubnetPill(EasyntDevice device, String interfaceAddress) =>
    hasUsableIp(device) && isOtherSubnet(device, interfaceAddress);

/// The table's order: the units on the chosen network, then those on
/// another subnet (or with no usable IP), then the unsupported ones; each
/// group by IP numerically, then by MAC so units that share an IP stay
/// together, a unit without an IP last. Returns a new list.
List<EasyntDevice> sortEasyntDevices(
  Iterable<EasyntDevice> devices,
  String interfaceAddress,
) {
  int group(EasyntDevice d) => !d.canSet
      ? 2
      : isOtherSubnet(d, interfaceAddress)
      ? 1
      : 0;
  final sorted = devices.toList();
  sorted.sort((a, b) {
    final byGroup = group(a).compareTo(group(b));
    if (byGroup != 0) return byGroup;
    final ipA = a.ipAddress;
    final ipB = b.ipAddress;
    if (ipA == null || ipB == null) {
      if (ipA != null) return -1;
      if (ipB != null) return 1;
    } else {
      final byIp = ipSortKey(ipA).compareTo(ipSortKey(ipB));
      if (byIp != 0) return byIp;
    }
    return a.mac.compareTo(b.mac);
  });
  return sorted;
}

/// The IPs that two or more units report. An address no unit could be
/// reached at (see [hasUsableIp]) is shared by nobody.
Set<String> sharedIps(Iterable<EasyntDevice> devices) {
  final seen = <String>{};
  final shared = <String>{};
  for (final d in devices) {
    final ip = d.ipAddress;
    if (ip != null && hasUsableIp(d) && !seen.add(ip)) shared.add(ip);
  }
  return shared;
}

/// Whether a row's checkbox can be ticked and its Configure pencil used: every
/// unit the app can set, on any network, so it can be configured out of the
/// wrong one. A unit that is not set up needs the device setup account, so it
/// counts only while [setupAvailable]. Every count, chip, filter and button
/// goes through this one rule.
bool isSelectable(EasyntDevice device, {required bool setupAvailable}) =>
    device.canSet &&
    (setupAvailable || device.accountStatus != EasyntAccountStatus.notSetUp);

/// The MACs of every row whose checkbox is enabled.
Set<String> selectableMacs(
  Iterable<EasyntDevice> devices, {
  required bool setupAvailable,
}) => {
  for (final d in devices)
    if (isSelectable(d, setupAvailable: setupAvailable)) d.mac,
};

/// The MACs of the units that are not set up yet and can be ticked.
Set<String> notSetUpSelectableMacs(
  Iterable<EasyntDevice> devices, {
  required bool setupAvailable,
}) => {
  for (final d in devices)
    if (d.accountStatus == EasyntAccountStatus.notSetUp &&
        isSelectable(d, setupAvailable: setupAvailable))
      d.mac,
};

/// The tooltip of a control a build without the device setup account has
/// switched off.
const String kNetworkSetupUnavailableTip = 'Not available in this build';

/// What the card says once, when this build cannot set up units that are not
/// set up yet.
const String kNetworkSetupUnavailableNotice =
    'Setting up new projectors is not available in this build, so units that '
    'are not set up cannot be selected.';

/// Whether the card shows [kNetworkSetupUnavailableNotice]: the build cannot
/// set up new units and the list holds one it would have let the user pick.
bool showsSetupUnavailableNotice(
  Iterable<EasyntDevice> devices, {
  required bool setupAvailable,
}) =>
    !setupAvailable &&
    devices.any(
      (d) => d.canSet && d.accountStatus == EasyntAccountStatus.notSetUp,
    );

/// How many units have no login yet.
int notSetUpCount(Iterable<EasyntDevice> devices) => devices
    .where((d) => d.accountStatus == EasyntAccountStatus.notSetUp)
    .length;

/// The ticked units that can go into the project: on the chosen network and
/// without an IP another unit shares.
Set<String> addableMacs(
  Iterable<EasyntDevice> devices,
  Set<String> selected,
  String interfaceAddress, {
  required bool setupAvailable,
}) {
  final shared = sharedIps(devices);
  return {
    for (final d in devices)
      if (selected.contains(d.mac) &&
          isSelectable(d, setupAvailable: setupAvailable) &&
          !isOtherSubnet(d, interfaceAddress) &&
          !shared.contains(d.ipAddress))
        d.mac,
  };
}

/// What the footer says about the ticked units: only what `Add selected`
/// does with them, the count once ([addable] of the [selected] ones).
String selectionFooter({required int selected, required int addable}) {
  if (selected == 0) return 'Select projectors to configure or add them';
  if (addable == 0) {
    return selected == 1
        ? 'The selected projector cannot be added'
        : 'None of the selected can be added';
  }
  if (selected == 1) return 'The selected projector can be added';
  return '$addable of the selected can be added';
}

/// The result line of a finished scan.
String answeredSummary(int count) => switch (count) {
  0 => 'No projectors answered',
  1 => '1 projector answered',
  _ => '$count projectors answered',
};

/// What the card and the footer say when every unit that answered is on
/// another subnet.
typedef OtherSubnetNotice = ({String strip, String footer});

/// Null unless there is at least one unit and all of them are on another
/// subnet than [interfaceAddress]. The strip points at Configure only while
/// some unit can be selected ([isSelectable]); without one there is no
/// Configure to use.
OtherSubnetNotice? otherSubnetNotice(
  List<EasyntDevice> devices,
  String interfaceAddress, {
  required bool setupAvailable,
}) {
  if (devices.isEmpty) return null;
  if (!devices.every((d) => isOtherSubnet(d, interfaceAddress))) return null;
  final canConfigure = devices.any(
    (d) => isSelectable(d, setupAvailable: setupAvailable),
  );
  final single = devices.length == 1;
  final reach = single
      ? 'It answered the broadcast but is on another subnet, so it is not '
            'reachable until its IP is changed.'
      : 'They answered the broadcast but are on another subnet, so they are '
            'not reachable until their IP is changed.';
  // Configure is in the selection bar, which only shows once something is
  // ticked, so the sentence says to select first.
  final hint = single
      ? ' Select it and use Configure to put it on this subnet.'
      : ' Select them and use Configure to put them on this subnet.';
  return (
    strip: canConfigure ? '$reach$hint' : reach,
    footer: single
        ? 'Change its IP to this subnet before adding it'
        : 'Change their IP to this subnet before adding them',
  );
}
