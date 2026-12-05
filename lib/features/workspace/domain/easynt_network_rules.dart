/// Pure rules behind the Network settings of Configure projector: what an
/// address, a subnet mask and a gateway have to look like before a SET may
/// carry them (blocking errors), what only deserves a word (warnings), what
/// a unit's next reply must show for the change to count as done, and the
/// event log text. The dialog only calls these.
library;

import '../../../core/net/ipv4.dart';
import 'easynt_configure_rules.dart' show kEasyntNotSeenMessage;
import 'easynt_device.dart';
import 'easynt_table.dart';

// The parser lives in core so the packet code and the Add / Edit Projector
// checks need not depend on these rules; call sites here keep one import.
export '../../../core/net/ipv4.dart' show formatIpv4, parseIpv4;

/// The fields of the section, in the order they are on screen.
enum EasyntNetworkField { ip, mask, gateway, dns1, dns2 }

const int _all = 0xFFFFFFFF;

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

const String _ipMissingError = 'Enter an IP address';
const String _maskMissingError = 'Enter a subnet mask';

/// Whether [text] is the beginning of some valid IPv4 address (an empty text
/// is): digits and dots, at most four groups, every finished group 0 to 255
/// without a leading zero. `192.168.` is, `192.168.0.1/24`, `192.168.0.300`,
/// `010.0.0.1`, a trailing space or a fifth group are not: they can never
/// become an address, whatever is typed next.
bool isIpv4Prefix(String text) {
  final groups = text.split('.');
  if (groups.length > 4) return false;
  for (var i = 0; i < groups.length; i++) {
    final g = groups[i];
    final last = i == groups.length - 1;
    // A group before a dot is finished; an empty one is `1..2`.
    if (g.isEmpty) {
      if (last) continue;
      return false;
    }
    if (!RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(g) || int.parse(g) > 255) {
      return false;
    }
  }
  return true;
}

/// The dotted form of every subnet mask a projector can have (/1 to /30).
final List<String> _hostMasks = [
  for (var bits = 1; bits <= 30; bits++)
    formatIpv4((_all << (32 - bits)) & _all),
];

/// Whether [text] is the beginning of some valid subnet mask (an empty text
/// is), the way [isIpv4Prefix] is for an address: `255.255.` is,
/// `255.0.255.0` is not, and neither is `255.255.255.255`, which is complete
/// and no mask a host can have.
bool isHostMaskPrefix(String text) =>
    text.isEmpty || _hostMasks.any((m) => m.startsWith(text));

/// Whether the text of [field] can still become a valid entry for it, so a
/// message about it only says "not finished". With false the text can never
/// be valid and its message shows at once.
bool easyntTextCanBecomeValid(EasyntNetworkField field, String text) =>
    field == EasyntNetworkField.mask
    ? isHostMaskPrefix(text)
    : isIpv4Prefix(text);

/// Whether [message] is one of the four a field gets when it is not an
/// address (or a mask) yet or ever: empty, or text that does not parse. Whether
/// it waits for the field to be left depends on [easyntTextCanBecomeValid]:
/// a text that can still become valid is "not finished", one that cannot
/// shows at once. Every other message names a complete address that cannot
/// be used and shows as soon as the address is complete.
bool isEasyntFormatError(String message) =>
    message == kEasyntAddressError ||
    message == kEasyntMaskError ||
    message == _ipMissingError ||
    message == _maskMissingError;

const String _networkAddressError = 'This is the network address of the subnet';
const String _broadcastAddressError =
    'This is the broadcast address of the subnet';
const String _unusableAddressError = 'A projector cannot use this address';

/// Said under the gateway when it is the projector's own address.
const String kEasyntGatewayIsUnitError =
    'The gateway cannot be the projector\'s own address';

/// Said under the IP address when it is the address of this PC.
const String kEasyntPcAddressWarning = 'This PC uses this address';

/// Said under the IP address when it is a self-assigned 169.254.x.x one.
const String kEasyntLinkLocalWarning =
    'Link-local address: other devices may not reach it';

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
    errors[EasyntNetworkField.ip] = _ipMissingError;
  } else if (ip == null) {
    errors[EasyntNetworkField.ip] = kEasyntAddressError;
  } else if (_isUnusableHost(ip)) {
    errors[EasyntNetworkField.ip] = _unusableAddressError;
  }

  if (input.mask.isEmpty) {
    errors[EasyntNetworkField.mask] = _maskMissingError;
  } else if (mask == null || !isHostSubnetMask(mask)) {
    errors[EasyntNetworkField.mask] = kEasyntMaskError;
  }

  // An address that is its subnet's own network or broadcast address cannot
  // be given to a host.
  final subnetKnown =
      !errors.containsKey(EasyntNetworkField.ip) &&
      !errors.containsKey(EasyntNetworkField.mask);
  if (subnetKnown) {
    if (ip == networkAddress(ip!, mask!)) {
      errors[EasyntNetworkField.ip] = _networkAddressError;
    } else if (ip == broadcastAddress(ip, mask)) {
      errors[EasyntNetworkField.ip] = _broadcastAddressError;
    }
  }

  final gateway = parseIpv4(input.gateway);
  if (input.gateway.isNotEmpty) {
    if (gateway == null) {
      errors[EasyntNetworkField.gateway] = kEasyntAddressError;
    } else if (gateway != 0 && _isUnusableHost(gateway)) {
      // 0.0.0.0 is the unset gateway, not an address.
      errors[EasyntNetworkField.gateway] = _unusableAddressError;
    } else if (subnetKnown &&
        !errors.containsKey(EasyntNetworkField.ip) &&
        gateway != 0) {
      // The gateway is another host of the subnet: neither the projector
      // itself nor the subnet's network or broadcast address.
      if (gateway == ip) {
        errors[EasyntNetworkField.gateway] = kEasyntGatewayIsUnitError;
      } else if (gateway == networkAddress(ip!, mask!)) {
        errors[EasyntNetworkField.gateway] = _networkAddressError;
      } else if (gateway == broadcastAddress(ip, mask)) {
        errors[EasyntNetworkField.gateway] = _broadcastAddressError;
      }
    }
  }
  for (final (field, text) in [
    (EasyntNetworkField.dns1, input.dns1),
    (EasyntNetworkField.dns2, input.dns2),
  ]) {
    if (text.isEmpty) continue;
    final dns = parseIpv4(text);
    if (dns == null) {
      errors[field] = kEasyntAddressError;
    } else if (dns != 0 && _isUnusableHost(dns)) {
      errors[field] = _unusableAddressError;
    }
  }

  // Warnings need a usable IP and mask to compare with.
  if (subnetKnown && !errors.containsKey(EasyntNetworkField.ip)) {
    final ipWarnings = [
      if (input.ip == context.interfaceAddress) kEasyntPcAddressWarning,
      ?easyntAddressInUse(input.ip, context),
      if (isLinkLocalAddress(input.ip))
        // Says more than "another subnet" would, and the two together do not
        // fit the three lines of the slot.
        kEasyntLinkLocalWarning
      else if (_isOtherSubnet(input.ip, input.mask, context))
        kEasyntOtherSubnetWarning,
    ];
    if (ipWarnings.isNotEmpty) warnings[EasyntNetworkField.ip] = ipWarnings;

    if (gateway != null &&
        gateway != 0 &&
        !errors.containsKey(EasyntNetworkField.gateway) &&
        (gateway & mask!) != (ip! & mask)) {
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
  return device.dhcp || !_sameStaticSet(device, change);
}

/// An unset address (NUL in a reply, `0.0.0.0`) as the empty string, so
/// every way of saying "not set" compares equal.
String _unset(String? address) =>
    address == null || address == '0.0.0.0' ? '' : address;

bool _sameStaticSet(EasyntDevice device, EasyntNetworkChange change) =>
    _unset(device.ipAddress) == _unset(change.ip) &&
    _unset(device.subnetMask) == _unset(change.mask) &&
    _unset(device.gateway) == _unset(change.gateway) &&
    _unset(device.dns1) == _unset(change.dns1) &&
    _unset(device.dns2) == _unset(change.dns2);

/// A self-assigned `169.254.x.x` address: what a unit falls back to when no
/// DHCP server answered, so it is not an address DHCP gave.
bool isLinkLocalAddress(String? address) {
  final value = address == null ? null : parseIpv4(address);
  return value != null && (value >> 16) == 0xA9FE;
}

/// Whether [fresh], a reply after the SET, shows [change]: static, DHCP off
/// and every address that was sent (IP, mask, gateway, both DNS; an unset one
/// reads as unset); DHCP, DHCP on with an address the PC could use that a
/// DHCP server gave (not a link-local fallback).
bool easyntNetworkShown(EasyntDevice fresh, EasyntNetworkChange change) =>
    change.dhcp
    ? fresh.dhcp && hasUsableIp(fresh) && !isLinkLocalAddress(fresh.ipAddress)
    : !fresh.dhcp && _sameStaticSet(fresh, change);

/// How far a reply after the SET shows a change.
enum EasyntNetworkSeen {
  /// Not as asked yet (a stale reply, or another address): ask again.
  notYet,

  /// Everything that was sent shows.
  confirmed,

  /// The unit is at the new IP and mask with DHCP off, so it did move, but
  /// the gateway or a DNS reads other than what was sent (a model that keeps
  /// or normalises them). The move counts; the line says what did not show.
  confirmedOtherSettings,
}

/// Judges [fresh], a reply after the SET, against [change] for a unit that
/// was [before] it. The move of an address is confirmed by the IP and mask
/// alone, since that is what the unit's own reply says reliably; a gateway or
/// DNS that differs is said, not held against the move. A change that leaves
/// the IP and mask alone (gateway or DNS only) has nothing else to show it
/// by, so there every address must show, as in [easyntNetworkShown].
EasyntNetworkSeen easyntNetworkSeen(
  EasyntDevice fresh,
  EasyntNetworkChange change,
  EasyntDevice before,
) {
  if (easyntNetworkShown(fresh, change)) return EasyntNetworkSeen.confirmed;
  if (change.dhcp || fresh.dhcp) return EasyntNetworkSeen.notYet;
  final movedAddress =
      _unset(before.ipAddress) != _unset(change.ip) ||
      _unset(before.subnetMask) != _unset(change.mask);
  final atNewAddress =
      _unset(fresh.ipAddress) == _unset(change.ip) &&
      _unset(fresh.subnetMask) == _unset(change.mask);
  return movedAddress && atNewAddress
      ? EasyntNetworkSeen.confirmedOtherSettings
      : EasyntNetworkSeen.notYet;
}

/// Said when a unit that answered OK is not seen as the change asked, once
/// the time for it ran out. [last] is the latest reply the unit gave, null
/// when it gave none. Never claims the change: it says what was or was not
/// seen.
String easyntNetworkNotShownMessage(
  EasyntNetworkChange change,
  EasyntDevice? last,
) {
  if (!change.dhcp) {
    // Seen at the address that was asked for, with other settings.
    return last != null && last.ipAddress == change.ip
        ? 'The projector still reports the old network settings.'
        : 'Not found at ${change.ip} after the change.';
  }
  if (last == null) return kEasyntNotSeenMessage;
  if (!last.dhcp) return 'The projector still reports a static address.';
  return isLinkLocalAddress(last.ipAddress)
      ? 'DHCP is on, but no DHCP server gave the projector an address '
            '(${last.ipAddress})'
      : 'DHCP is on, but the projector has no address yet.';
}

/// What happens to the project cards at a unit's old address once it was
/// seen at its new one.
enum EasyntCardMove {
  /// A card is at the old address and may follow the unit.
  move,

  /// No card is at the old address, or the address did not change.
  none,

  /// Another found unit had the old address too: which of them the card
  /// meant is not known, so it stays.
  shared,

  /// Another card already has the new address: two cards would poll one
  /// projector, so the card stays.
  taken,
}

/// Decides [EasyntCardMove] for [device], now at [newIp]. [foundUnits] is
/// what the scan found before the change (units are told apart by MAC) and
/// [projectIps] the address of every project card.
EasyntCardMove easyntCardMove({
  required EasyntDevice device,
  required String newIp,
  required List<EasyntDevice> foundUnits,
  required List<String> projectIps,
}) {
  final oldIp = device.ipAddress;
  if (oldIp == null || oldIp == newIp || !projectIps.contains(oldIp)) {
    return EasyntCardMove.none;
  }
  final mac = device.mac.toUpperCase();
  final shared = foundUnits.any(
    (u) => u.ipAddress == oldIp && u.mac.toUpperCase() != mac,
  );
  if (shared) return EasyntCardMove.shared;
  if (projectIps.contains(newIp)) return EasyntCardMove.taken;
  return EasyntCardMove.move;
}

/// Why the card did not follow the unit, for [EasyntCardMove.shared] or
/// [EasyntCardMove.taken]; null for the others.
String? easyntCardNotMovedReason(
  EasyntCardMove move, {
  required String oldIp,
  required String newIp,
}) => switch (move) {
  EasyntCardMove.shared => 'several projectors used $oldIp',
  EasyntCardMove.taken => '$newIp is already in the project',
  EasyntCardMove.move || EasyntCardMove.none => null,
};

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
/// MAC. [cardNotMovedReason] (see [easyntCardNotMovedReason]) says why a card
/// that was at the old address stayed there. [otherNotShown]: the unit's
/// gateway or DNS did not read as sent.
String easyntIpChangedLogText({
  required String model,
  required String oldIp,
  required String newIp,
  required int cardsUpdated,
  String? cardNotMovedReason,
  bool otherNotShown = false,
}) {
  final card = cardNotMovedReason != null
      ? ', project card not updated: $cardNotMovedReason'
      : switch (cardsUpdated) {
          0 => '',
          1 => ', project card updated',
          final n => ', $n project cards updated',
        };
  final other = otherNotShown ? ', gateway or DNS not shown as set' : '';
  return 'Projector Network Setup: $model IP changed from $oldIp to '
      '$newIp$card$other';
}

/// The event log line of a network change that kept the unit's address
/// (gateway, DNS or mask only, or DHCP that gave the same one) and that the
/// next reply showed as sent: the
/// counterpart of [easyntNetworkUnconfirmedLogText], so the log can tell a
/// confirmed change from one that was never checked. Names the model only.
/// [otherNotShown]: the gateway or a DNS did not read as sent.
String easyntNetworkSettingsConfirmedLogText({
  required String model,
  bool otherNotShown = false,
}) =>
    'Projector Network Setup: $model network settings confirmed'
    '${otherNotShown ? ', gateway or DNS not shown as set' : ''}';

/// The event log line of an IP change that the unit answered with OK but that
/// was not seen at the new address (the check ran out of time, or the dialog
/// was closed during it). Names the model only.
String easyntIpUnconfirmedLogText({
  required String model,
  required String newIp,
}) =>
    'Projector Network Setup: $model IP change to $newIp not confirmed, '
    'project card not updated';

/// The event log line of any network change the unit answered OK to and that
/// the check never saw: an IP move (the card stays), DHCP (nothing is known
/// of the address, so the card stays), or other settings only (mask,
/// gateway, DNS; no card is involved). [currentIp] is the unit's address
/// before. Names the model only.
String easyntNetworkUnconfirmedLogText({
  required String model,
  required EasyntNetworkChange change,
  required String? currentIp,
}) {
  if (change.dhcp) {
    return 'Projector Network Setup: $model DHCP change not confirmed, '
        'project card not updated';
  }
  if (change.ip != currentIp) {
    return easyntIpUnconfirmedLogText(model: model, newIp: change.ip!);
  }
  return 'Projector Network Setup: $model network settings change not '
      'confirmed';
}

/// The line of the result that stays in the dialog once the unit was seen as
/// asked. [newIp] is where it is now; [moved] whether that differs from
/// before; [cardNotMovedReason] why a card at the old address stayed there;
/// [otherNotShown] that the gateway or DNS did not read as sent. Short on
/// purpose: the footer holds two lines, and the longest result (a card left
/// where it was, with the DNS note) has to fit them.
String easyntNetworkAppliedMessage({
  required bool dhcp,
  required String newIp,
  required bool moved,
  required int cardsUpdated,
  String? cardNotMovedReason,
  bool otherNotShown = false,
}) {
  final where = dhcp
      ? 'DHCP is on, now at $newIp'
      : moved
      ? 'Now at $newIp'
      : 'Network settings applied';
  final card = cardNotMovedReason != null
      ? '. Card not updated: $cardNotMovedReason'
      : switch (cardsUpdated) {
          0 => '',
          1 => '. Project card updated',
          final n => '. $n project cards updated',
        };
  final other = otherNotShown ? '. Gateway or DNS not shown as set' : '';
  return '$where$card$other';
}
