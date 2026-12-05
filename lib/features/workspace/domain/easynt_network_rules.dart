/// Pure rules behind the Network settings of Configure projector: what an
/// address, a subnet mask and a gateway have to look like before a SET may
/// carry them (blocking errors), what only deserves a word (warnings), what
/// a unit's next reply must show for the change to count as done, and the
/// event log text. The dialog only calls these.
library;

import 'easynt_configure_rules.dart' show kEasyntNotSeenMessage;
import 'easynt_device.dart';
import 'easynt_table.dart';

/// The fields of the section, in the order they are on screen.
enum EasyntNetworkField { ip, mask, gateway, dns1, dns2 }

const int _all = 0xFFFFFFFF;

/// A dotted IPv4 address as a number, or null when [text] is anything else:
/// exactly four groups of digits, each 0 to 255, no sign, no spaces and no
/// leading zero (`010` reads as octal in some tools, so it is not guessed).
int? parseIpv4(String text) {
  final parts = text.split('.');
  if (parts.length != 4) return null;
  var value = 0;
  for (final p in parts) {
    if (!RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(p)) return null;
    final octet = int.parse(p);
    if (octet > 255) return null;
    value = (value << 8) | octet;
  }
  return value;
}

/// The dotted form of [value].
String formatIpv4(int value) =>
    [for (var shift = 24; shift >= 0; shift -= 8) (value >> shift) & 0xFF]
        .join('.');

/// Whether [mask] is a run of ones followed by a run of zeros, with at least
/// one network bit and two host bits.
///
/// `0.0.0.0` would put every address on one network, and `255.255.255.255`
/// and `255.255.255.254` leave no address for a host (the network and the
/// broadcast address take both), so none of them can be a projector's mask.
bool isHostSubnetMask(int mask) {
  if (mask == 0) return false;
  final hostBits = ~mask & _all;
  // Ones then zeros: the host part, plus one, is a power of two.
  if ((hostBits & (hostBits + 1)) != 0) return false;
  return hostBits >= 3;
}

/// The address of the network [ip] is on under [mask].
int networkAddress(int ip, int mask) => ip & mask;

/// The broadcast address of the network [ip] is on under [mask].
int broadcastAddress(int ip, int mask) => (ip & mask) | (~mask & _all);

/// An address that no projector can have: the `0.x.x.x` block, loopback and
/// multicast / reserved (224 and up).
bool _isUnusableHost(int ip) {
  final first = ip >> 24;
  return first == 0 || first == 127 || first >= 224;
}

/// What the fields hold, as typed.
class EasyntNetworkInput {
  const EasyntNetworkInput({
    required this.dhcp,
    required this.ip,
    required this.mask,
    required this.gateway,
    required this.dns1,
    required this.dns2,
  });

  /// `Use DHCP` is on: the static fields are not sent and not checked.
  final bool dhcp;
  final String ip;
  final String mask;
  final String gateway;
  final String dns1;
  final String dns2;
}

/// What the check needs to know besides the fields.
class EasyntNetworkContext {
  const EasyntNetworkContext({
    required this.device,
    required this.interfaceAddress,
    this.foundUnits = const [],
    this.projectIps = const [],
  });

  /// The unit being configured.
  final EasyntDevice device;

  /// The address of this PC's interface the unit was found on.
  final String interfaceAddress;

  /// Every unit the scan found (the unit itself may be among them).
  final List<EasyntDevice> foundUnits;

  /// The IP of every project card.
  final List<String> projectIps;
}

/// The problems of a set of fields, in two outputs that never mix: [errors]
/// block Configure, [warnings] do not. A field has at most one error and any
/// number of warnings, most important first.
class EasyntNetworkCheck {
  const EasyntNetworkCheck({this.errors = const {}, this.warnings = const {}});

  final Map<EasyntNetworkField, String> errors;
  final Map<EasyntNetworkField, List<String>> warnings;

  bool get valid => errors.isEmpty;
}

/// The message under a field that does not hold an address.
const String kEasyntAddressError = 'Enter a valid IPv4 address';

const String kEasyntMaskError = 'Enter a valid subnet mask';

/// Said under the IP address when its subnet is not the PC's.
const String kEasyntOtherSubnetWarning =
    'This projector will be on another subnet than this PC';

/// Said under the gateway when the IP address cannot reach it directly.
const String kEasyntGatewayOutsideWarning =
    'Outside the subnet of the IP address';

/// Checks [input] for the unit and project in [context]. With DHCP on there
/// is nothing to check: the static fields keep their values but are not sent.
EasyntNetworkCheck checkEasyntNetwork(
  EasyntNetworkInput input,
  EasyntNetworkContext context,
) {
  if (input.dhcp) return const EasyntNetworkCheck();
  final errors = <EasyntNetworkField, String>{};
  final warnings = <EasyntNetworkField, List<String>>{};

  final ip = parseIpv4(input.ip);
  final mask = parseIpv4(input.mask);

  if (input.ip.isEmpty) {
    errors[EasyntNetworkField.ip] = 'Enter an IP address';
  } else if (ip == null) {
    errors[EasyntNetworkField.ip] = kEasyntAddressError;
  } else if (_isUnusableHost(ip)) {
    errors[EasyntNetworkField.ip] = 'A projector cannot use this address';
  }

  if (input.mask.isEmpty) {
    errors[EasyntNetworkField.mask] = 'Enter a subnet mask';
  } else if (mask == null || !isHostSubnetMask(mask)) {
    errors[EasyntNetworkField.mask] = kEasyntMaskError;
  }

  // An address that is its subnet's own network or broadcast address cannot
  // be given to a host.
  if (!errors.containsKey(EasyntNetworkField.ip) &&
      !errors.containsKey(EasyntNetworkField.mask)) {
    if (ip == networkAddress(ip!, mask!)) {
      errors[EasyntNetworkField.ip] =
          'This is the network address of the subnet';
    } else if (ip == broadcastAddress(ip, mask)) {
      errors[EasyntNetworkField.ip] =
          'This is the broadcast address of the subnet';
    }
  }

  final gateway = parseIpv4(input.gateway);
  if (input.gateway.isNotEmpty && gateway == null) {
    errors[EasyntNetworkField.gateway] = kEasyntAddressError;
  }
  for (final (field, text) in [
    (EasyntNetworkField.dns1, input.dns1),
    (EasyntNetworkField.dns2, input.dns2),
  ]) {
    if (text.isNotEmpty && parseIpv4(text) == null) {
      errors[field] = kEasyntAddressError;
    }
  }

  // Warnings need a usable IP and mask to compare with.
  if (!errors.containsKey(EasyntNetworkField.ip) &&
      !errors.containsKey(EasyntNetworkField.mask)) {
    final ipWarnings = [
      ?easyntAddressInUse(input.ip, context),
      if (_isOtherSubnet(input.ip, input.mask, context))
        kEasyntOtherSubnetWarning,
    ];
    if (ipWarnings.isNotEmpty) warnings[EasyntNetworkField.ip] = ipWarnings;

    // 0.0.0.0 is the unset gateway, not an address to reach.
    if (gateway != null && gateway != 0 && (gateway & mask!) != (ip! & mask)) {
      warnings[EasyntNetworkField.gateway] = [kEasyntGatewayOutsideWarning];
    }
  }
  return EasyntNetworkCheck(errors: errors, warnings: warnings);
}

bool _isOtherSubnet(String ip, String mask, EasyntNetworkContext context) =>
    isOtherSubnet(
      context.device.copyWith(ipAddress: ip, subnetMask: mask),
      context.interfaceAddress,
    );

/// The warning for [ip] when something else already has it, or null: another
/// found unit (by MAC; the unit's own address is not "in use"), else a
/// project card whose address is not this unit's current one (that card is
/// the unit itself, and moves with it).
String? easyntAddressInUse(String ip, EasyntNetworkContext context) {
  final own = context.device;
  final others = [
    for (final u in context.foundUnits)
      if (u.ipAddress == ip && u.mac.toUpperCase() != own.mac.toUpperCase()) u,
  ];
  if (others.isNotEmpty) {
    final first = others.first;
    final more = others.length > 1 ? ' and ${others.length - 1} more' : '';
    return 'Also used by ${first.model} (${first.ipAddress})$more';
  }
  if (ip != own.ipAddress && context.projectIps.contains(ip)) {
    return 'Used by a projector in this project';
  }
  return null;
}

/// What the SET carries for the network: DHCP, or a static set.
class EasyntNetworkChange {
  const EasyntNetworkChange.dhcp()
    : dhcp = true,
      ip = null,
      mask = null,
      gateway = null,
      dns1 = null,
      dns2 = null;

  const EasyntNetworkChange.static({
    required String this.ip,
    required String this.mask,
    required String this.gateway,
    required String this.dns1,
    required String this.dns2,
  }) : dhcp = false;

  final bool dhcp;

  /// Dotted addresses, null with DHCP: the unit's own static values stay as
  /// they are. An unset gateway or DNS is `0.0.0.0`, which the packet sends
  /// as the all-zero field the unit itself uses for "not set".
  final String? ip;
  final String? mask;
  final String? gateway;
  final String? dns1;
  final String? dns2;
}

/// The change [input] asks for. Call only for an input [checkEasyntNetwork]
/// found no errors in.
EasyntNetworkChange easyntNetworkChange(EasyntNetworkInput input) {
  if (input.dhcp) return const EasyntNetworkChange.dhcp();
  String addr(String text) => text.isEmpty ? '0.0.0.0' : text;
  return EasyntNetworkChange.static(
    ip: input.ip,
    mask: input.mask,
    gateway: addr(input.gateway),
    dns1: addr(input.dns1),
    dns2: addr(input.dns2),
  );
}

/// Whether sending [change] would alter anything the unit's own reply
/// ([device]) already shows. An unset gateway or DNS (NUL in the reply,
/// `0.0.0.0` typed, or empty) is one value. A change that alters nothing is
/// not sent, so it is neither written nor waited for.
bool easyntNetworkDiffers(EasyntNetworkChange change, EasyntDevice device) {
  if (change.dhcp) return !device.dhcp;
  String unset(String? a) => a == null || a == '0.0.0.0' ? '' : a;
  return device.dhcp ||
      unset(device.ipAddress) != unset(change.ip) ||
      unset(device.subnetMask) != unset(change.mask) ||
      unset(device.gateway) != unset(change.gateway) ||
      unset(device.dns1) != unset(change.dns1) ||
      unset(device.dns2) != unset(change.dns2);
}

/// Whether [fresh], a reply after the SET, shows [change]: static, the new IP
/// and mask with DHCP off; DHCP, DHCP on with an address the PC could use.
bool easyntNetworkShown(EasyntDevice fresh, EasyntNetworkChange change) =>
    change.dhcp
    ? fresh.dhcp && hasUsableIp(fresh)
    : !fresh.dhcp &&
          fresh.ipAddress == change.ip &&
          fresh.subnetMask == change.mask;

/// Said when a unit that answered OK is not seen as the change asked, after
/// the last round. [last] is the latest reply the unit gave, null when it
/// gave none. Never claims the change: it says what was or was not seen.
String easyntNetworkNotShownMessage(
  EasyntNetworkChange change,
  EasyntDevice? last,
) {
  if (!change.dhcp) return 'Not found at ${change.ip} after the change.';
  if (last == null) return kEasyntNotSeenMessage;
  return last.dhcp
      ? 'DHCP is on, but the projector has no address yet.'
      : 'The projector still reports a static address.';
}

/// What the log says was asked for the network: the IP move, or DHCP, or
/// only the other settings. [currentIp] is the unit's address before.
String easyntNetworkChangeText(EasyntNetworkChange change, String? currentIp) {
  if (change.dhcp) return 'DHCP on';
  if (change.ip != currentIp) {
    return 'IP ${currentIp ?? 'none'} -> ${change.ip}';
  }
  return 'network settings';
}

/// The event log line of a confirmed network write. [oldIp] and [newIp] are
/// the unit's address before and in the reply; [cardsUpdated] how many
/// project cards followed it. Names the model only: never a login, serial or
/// MAC.
String easyntIpChangedLogText({
  required String model,
  required String oldIp,
  required String newIp,
  required int cardsUpdated,
}) {
  final card = switch (cardsUpdated) {
    0 => '',
    1 => ', project card updated',
    final n => ', $n project cards updated',
  };
  return 'Projector Network Setup: $model IP changed from $oldIp to '
      '$newIp$card';
}

/// The line of the result that stays in the dialog once the unit was seen as
/// asked. [newIp] is where it is now; [moved] whether that differs from
/// before.
String easyntNetworkAppliedMessage({
  required bool dhcp,
  required String newIp,
  required bool moved,
  required int cardsUpdated,
}) {
  final where = dhcp
      ? 'DHCP is on, the projector is at $newIp'
      : moved
      ? 'The projector is now at $newIp'
      : 'Network settings applied';
  final card = switch (cardsUpdated) {
    0 => '',
    1 => '. Project card updated',
    final n => '. $n project cards updated',
  };
  return '$where$card';
}
