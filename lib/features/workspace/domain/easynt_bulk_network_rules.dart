/// Pure rules behind `Assign new IP addresses` in the bulk Configure dialog:
/// the sequential addresses a starting IP and a subnet mask make for the
/// selected units, what blocks and what only warns (on the form and per unit
/// in Review), the network change each unit's SET carries, and the wording of
/// the log and of the result's project card line. The dialogs only call these.
///
/// The address rules are the single dialog's ([checkEasyntNetwork]); only what
/// is about a whole range of units is here.
library;

import 'easynt_card_moves.dart';
import 'easynt_device.dart';
import 'easynt_network_rules.dart';
import 'easynt_table.dart';

/// What the three fields of the section hold, as typed. There is no DNS and no
/// DHCP in bulk: each unit keeps what it has (owner decisions B and D).
class EasyntBulkNetworkInput {
  const EasyntBulkNetworkInput({
    required this.startIp,
    required this.mask,
    required this.gateway,
  });

  final String startIp;
  final String mask;

  /// Empty keeps each unit's current gateway.
  final String gateway;
}

/// What the check needs to know besides the fields.
class EasyntBulkNetworkContext {
  const EasyntBulkNetworkContext({
    required this.interfaceAddress,
    this.foundUnits = const [],
    this.projectIps = const [],
  });

  /// The address of this PC's interface the units were found on.
  final String interfaceAddress;

  /// Every unit the scan found (the selected ones are among them).
  final List<EasyntDevice> foundUnits;

  /// The IP of every project card.
  final List<String> projectIps;
}

/// Whether a problem blocks Configure or only deserves a word.
enum EasyntIssueTone { warning, error }

/// One problem of a unit's row in Review: a new name that is refused, or a new
/// address that something else has.
class EasyntRowIssue {
  const EasyntRowIssue(this.tone, this.text);

  final EasyntIssueTone tone;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is EasyntRowIssue && other.tone == tone && other.text == text;

  @override
  int get hashCode => Object.hash(tone, text);

  @override
  String toString() => '${tone.name}: $text';
}

/// Said under Starting IP when its subnet is not the PC's, for several units.
const String kEasyntBulkOtherSubnetWarning =
    'These projectors will be on another subnet than this PC';

/// Said under Gateway when it is not on the subnet of the new addresses.
const String kEasyntBulkGatewayOutsideWarning =
    'Outside the subnet of the new addresses';

/// What the summary cell says while no field has a problem.
const String kEasyntBulkMovedHelp =
    'Each projector reconnects on its new address. Discovery re-checks it by '
    'MAC.';

/// The standing line under the fields while no range can be made yet.
const String kEasyntBulkRangeNeedsFields =
    'Enter a starting IP and a subnet mask';

/// Said in Review on a new address that a project card has.
const String kEasyntBulkCardHasAddress = 'Used by a projector in this project';

/// `Only 5 of 8 addresses fit in the subnet`.
String easyntBulkFitError(int fit, int wanted) =>
    'Only $fit of $wanted addresses fit in the subnet';

/// The warning on Starting IP when [count] of the new addresses are held by
/// units that were found and are not selected: Review lists them.
String easyntBulkInUseWarning(int count) => count == 1
    ? '1 new IP is in use: see Review'
    : '$count new IPs are in use: see Review';

/// The warning on Gateway when it is empty and [count] units would keep a
/// gateway that is not on the subnet of their new address.
String easyntBulkKeptGatewayWarning(int count) => count == 1
    ? 'The kept gateway is outside the new subnet'
    : 'Kept gateways are outside the new subnet';

/// What Subnet mask starts as: the mask of this PC's network. dart:io has no
/// call for an interface's mask, so it is the mask the found units that are on
/// this PC's subnet use (the commonest one, the first on a tie), and
/// `255.255.255.0` (the app's assumption elsewhere) when none is.
String easyntBulkDefaultMask({
  required List<EasyntDevice> foundUnits,
  required String interfaceAddress,
}) {
  final counts = <String, int>{};
  for (final unit in foundUnits) {
    final mask = unit.subnetMask;
    final value = mask == null ? null : parseIpv4(mask);
    if (value == null ||
        !isHostSubnetMask(value) ||
        isOtherSubnet(unit, interfaceAddress)) {
      continue;
    }
    counts[mask!] = (counts[mask] ?? 0) + 1;
  }
  String? best;
  for (final entry in counts.entries) {
    if (best == null || entry.value > counts[best]!) best = entry.key;
  }
  return best ?? '255.255.255.0';
}

/// The addresses [count] units get from [start] under [mask]: one after the
/// other, staying on the subnet's hosts. Only the subnet's own network and
/// broadcast addresses are not hosts, and [start] is not either of them (the
/// caller checked), so the list ends before the broadcast address: shorter
/// than [count] when the range runs past the subnet. An address no projector
/// can have (see [checkEasyntNetwork]) ends it too.
List<int> easyntSequentialIps(int start, int mask, int count) {
  final broadcast = broadcastAddress(start, mask);
  final out = <int>[];
  for (var ip = start; out.length < count && ip < broadcast; ip++) {
    final octet = ip >> 24;
    if (octet == 0 || octet == 127 || octet >= 224) break;
    out.add(ip);
  }
  return out;
}

/// The result of the section's check for a selection.
class EasyntBulkNetworkCheck {
  const EasyntBulkNetworkCheck({
    required this.errors,
    required this.warnings,
    required this.assigned,
    required this.issues,
    required this.changes,
    required this.wanted,
    this.inUse = 0,
  });

  /// Per field (IP address stands for Starting IP): what blocks, one at most.
  final Map<EasyntNetworkField, String> errors;

  /// Per field: what only warns, most important first.
  final Map<EasyntNetworkField, List<String>> warnings;

  /// The new address of each unit, in the units' (Review) order; null where
  /// none was made (a range that ran out, or fields that cannot make one).
  final List<String?> assigned;

  /// The problems of each unit's new address, errors first.
  final List<List<EasyntRowIssue>> issues;

  /// What each unit's SET carries for the network; null when its address,
  /// mask and gateway stay as they are.
  final List<EasyntNetworkChange?> changes;

  /// How many units asked for an address.
  final int wanted;

  /// How many new addresses are held by found units that are not selected.
  final int inUse;

  bool get valid => errors.isEmpty;

  /// The addresses that were made, in order.
  List<String> get madeIps => [for (final ip in assigned) ?ip];

  /// The line under the fields: the range, `(N of M)` when it ran past the
  /// subnet, or what is missing for it.
  String get rangeHelp {
    final made = madeIps;
    if (made.isEmpty) return kEasyntBulkRangeNeedsFields;
    if (wanted == 1) return 'New IP: ${made.first}';
    final range = 'New IPs: ${made.first} to ${made.last}';
    return made.length < wanted ? '$range (${made.length} of $wanted)' : range;
  }
}

/// Checks [input] for [devices], the selected units in Review order: the
/// fields (the single dialog's address rules), the range they make, and what
/// each unit's address runs into.
///
/// Blocking: an address, mask or gateway that is not valid, a start on the
/// subnet's network or broadcast address, a range that runs past the subnet,
/// a gateway that one of the new addresses would be, and a new address that a
/// found unit which is not selected has. Warning only: a gateway outside the
/// new subnet, a move to another subnet than this PC, a new address that a
/// project card or this PC has.
///
/// A selected unit's current address is never a conflict: that unit moves
/// away (or keeps it, which is no change).
EasyntBulkNetworkCheck checkEasyntBulkNetwork({
  required EasyntBulkNetworkInput input,
  required List<EasyntDevice> devices,
  required EasyntBulkNetworkContext context,
}) {
  final base = checkEasyntNetwork(
    EasyntNetworkInput(
      dhcp: false,
      ip: input.startIp,
      mask: input.mask,
      gateway: input.gateway,
      dns1: '',
      dns2: '',
    ),
    EasyntNetworkContext(
      device: devices.first,
      interfaceAddress: context.interfaceAddress,
    ),
  );
  final errors = {...base.errors};
  final warnings = <EasyntNetworkField, List<String>>{};
  final subnetKnown =
      !errors.containsKey(EasyntNetworkField.ip) &&
      !errors.containsKey(EasyntNetworkField.mask);

  final count = devices.length;
  final assigned = List<String?>.filled(count, null);
  if (subnetKnown) {
    final made = easyntSequentialIps(
      parseIpv4(input.startIp)!,
      parseIpv4(input.mask)!,
      count,
    );
    for (var i = 0; i < made.length; i++) {
      assigned[i] = formatIpv4(made[i]);
    }
    if (made.length < count) {
      errors[EasyntNetworkField.ip] = easyntBulkFitError(made.length, count);
    }
    // A gateway that is one of the new addresses would be some unit's own.
    if (!errors.containsKey(EasyntNetworkField.gateway) &&
        input.gateway.isNotEmpty &&
        assigned.contains(input.gateway)) {
      errors[EasyntNetworkField.gateway] = kEasyntGatewayIsUnitError;
    }
  }

  // What each new address runs into. The selected units' own addresses are
  // not other units' (they move), so only the others are looked for.
  final selectedMacs = {for (final d in devices) d.mac.toUpperCase()};
  final selectedIps = {
    for (final d in devices)
      if (d.ipAddress != null) d.ipAddress!,
  };
  final others = [
    for (final u in context.foundUnits)
      if (!selectedMacs.contains(u.mac.toUpperCase())) u,
  ];
  final cardIps = [
    for (final ip in context.projectIps)
      if (!selectedIps.contains(ip)) ip,
  ];
  final issues = <List<EasyntRowIssue>>[];
  final changes = <EasyntNetworkChange?>[];
  var inUse = 0;
  for (var i = 0; i < count; i++) {
    final unit = devices[i];
    final ip = assigned[i];
    final rowIssues = <EasyntRowIssue>[];
    EasyntNetworkChange? change;
    if (ip != null) {
      if (ip == unit.ipAddress) {
        // The unit keeps its address, which is no conflict with the units
        // that move (they leave theirs), but found units that are not
        // selected may still have it: amber, never a block, since nothing
        // this run does makes it worse; the duplicate stays until they are
        // configured too.
        final held = easyntAddressInUse(
          ip,
          EasyntNetworkContext(
            device: unit,
            interfaceAddress: context.interfaceAddress,
            foundUnits: others,
          ),
        );
        if (held != null) {
          rowIssues.add(EasyntRowIssue(EasyntIssueTone.warning, held));
        }
      } else {
        final held = easyntAddressInUse(
          ip,
          EasyntNetworkContext(
            device: unit,
            interfaceAddress: context.interfaceAddress,
            foundUnits: others,
          ),
        );
        if (held != null) {
          inUse++;
          rowIssues.add(EasyntRowIssue(EasyntIssueTone.error, held));
        }
        if (cardIps.contains(ip)) {
          rowIssues.add(
            const EasyntRowIssue(
              EasyntIssueTone.warning,
              kEasyntBulkCardHasAddress,
            ),
          );
        }
        if (ip == context.interfaceAddress) {
          rowIssues.add(
            const EasyntRowIssue(
              EasyntIssueTone.warning,
              kEasyntPcAddressWarning,
            ),
          );
        }
      }
      final candidate = EasyntNetworkChange.static(
        ip: ip,
        mask: input.mask,
        gateway: input.gateway.isEmpty
            ? (unit.gateway ?? '0.0.0.0')
            : input.gateway,
        dns1: unit.dns1 ?? '0.0.0.0',
        dns2: unit.dns2 ?? '0.0.0.0',
      );
      change = easyntNetworkDiffers(candidate, unit) ? candidate : null;
    }
    issues.add(rowIssues);
    changes.add(change);
  }

  if (subnetKnown) {
    final ipWarnings = <String>[
      if (inUse > 0) easyntBulkInUseWarning(inUse),
      if (isLinkLocalAddress(input.startIp))
        kEasyntLinkLocalWarning
      else if (isOtherSubnet(
        devices.first.copyWith(
          ipAddress: input.startIp,
          subnetMask: input.mask,
        ),
        context.interfaceAddress,
      ))
        count == 1 ? kEasyntOtherSubnetWarning : kEasyntBulkOtherSubnetWarning,
    ];
    if (ipWarnings.isNotEmpty) warnings[EasyntNetworkField.ip] = ipWarnings;

    final mask = parseIpv4(input.mask)!;
    final start = parseIpv4(input.startIp)!;
    if (!errors.containsKey(EasyntNetworkField.gateway)) {
      final gateway = parseIpv4(input.gateway);
      if (input.gateway.isNotEmpty) {
        if (gateway != null &&
            gateway != 0 &&
            (gateway & mask) != (start & mask)) {
          warnings[EasyntNetworkField.gateway] = [
            kEasyntBulkGatewayOutsideWarning,
          ];
        }
      } else {
        // Nothing typed: each unit keeps the gateway it has, which is wrong
        // after a move to another subnet.
        var stranded = 0;
        for (var i = 0; i < count; i++) {
          final kept = parseIpv4(devices[i].gateway ?? '');
          final ip = parseIpv4(assigned[i] ?? input.startIp);
          if (kept != null && kept != 0 && (kept & mask) != (ip! & mask)) {
            stranded++;
          }
        }
        if (stranded > 0) {
          warnings[EasyntNetworkField.gateway] = [
            easyntBulkKeptGatewayWarning(stranded),
          ];
        }
      }
    }
  }

  return EasyntBulkNetworkCheck(
    errors: errors,
    warnings: warnings,
    assigned: assigned,
    issues: issues,
    changes: changes,
    wanted: count,
    inUse: inUse,
  );
}

/// What the event log says a unit's SET asked for in the network: the move,
/// the mask, and whether the gateway was kept or set. Never a login.
String easyntBulkNetworkLogText(
  EasyntNetworkChange change, {
  required String? currentIp,
  required String? currentGateway,
  required bool gatewayKept,
}) {
  final gateway = gatewayKept
      ? 'gateway kept (${_unsetAsNone(currentGateway)})'
      : 'gateway ${change.gateway}';
  return 'IP ${currentIp ?? 'none'} -> ${change.ip}, mask ${change.mask}, '
      '$gateway';
}

String _unsetAsNone(String? address) =>
    address == null || address == '0.0.0.0' ? 'none' : address;

/// The project card line of the result: how many cards followed their unit,
/// and why the others did not, the reasons grouped by kind with a count each
/// and no address (the addresses are in [easyntBulkCardDetail] and the event
/// log, a line per unit). Null when there is nothing to say (no card was at
/// any address that changed). A card that several units shared is one card.
///
/// One kind reads `2 cards not updated: reason`, several `3 cards not
/// updated: reason (2); other reason (1)`.
String? easyntBulkCardLine(List<EasyntCardOutcome> outcomes) {
  final movedCards = {
    for (final o in outcomes)
      if (o.moved) ...o.cardIds,
  };
  final stayed = <EasyntCardStay, Set<String>>{};
  for (final o in outcomes) {
    final stay = o.stay;
    if (stay != null) stayed.putIfAbsent(stay, () => {}).addAll(o.cardIds);
  }
  final updated = switch (movedCards.length) {
    0 => null,
    1 => '1 project card updated',
    final n => '$n project cards updated',
  };
  if (stayed.isEmpty) return updated;
  final total = stayed.values.fold(0, (sum, ids) => sum + ids.length);
  final count = total == 1 ? '1 card' : '$total cards';
  final reasons = stayed.length == 1
      ? easyntCardStayKindText(stayed.keys.single)
      : [
          for (final e in stayed.entries)
            '${easyntCardStayKindText(e.key)} (${e.value.length})',
        ].join('; ');
  final line = '$count not updated: $reasons';
  return updated == null ? line : '$updated. $line';
}

/// The per-unit lines behind [easyntBulkCardLine], for its tooltip: where each
/// unit's cards went, or why they stayed, with the addresses. At most [limit]
/// lines, then how many more the event log holds; null when there is nothing
/// to say.
String? easyntBulkCardDetail(
  List<EasyntCardOutcome> outcomes, {
  int limit = 8,
}) {
  String cards(int n) => n == 1 ? '1 card' : '$n cards';
  final lines = <String>[];
  final shared = <String>{};
  for (final o in outcomes) {
    switch (o.stay) {
      case null:
        lines.add(
          '${o.oldIp} to ${o.newIp}: ${cards(o.cardIds.length)} updated',
        );
      // The addresses lead the line, so the reason is the line's own wording
      // without them: each address shows once.
      case EasyntCardStay.shared:
        // Several units left one address: it is one line, one card count.
        if (shared.add(o.oldIp)) {
          lines.add(
            '${o.oldIp}: ${cards(o.cardIds.length)} not updated, '
            '${easyntCardStayKindText(o.stay!)}',
          );
        }
      case EasyntCardStay.taken:
        lines.add(
          '${o.oldIp} to ${o.newIp}: ${cards(o.cardIds.length)} not updated, '
          '${easyntCardStayKindText(o.stay!)}',
        );
    }
  }
  if (lines.isEmpty) return null;
  if (lines.length <= limit) return lines.join('\n');
  final more = lines.length - limit;
  return [...lines.take(limit), 'and $more more, see the event log'].join('\n');
}

/// What the card line says while the run is going: the cards move together
/// when the run ends, for the projectors confirmed by then.
const String kEasyntBulkCardsFollowing =
    'Project cards follow the confirmed projectors when the run ends';
