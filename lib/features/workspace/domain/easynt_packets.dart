// Pure build/parse of the UDP packets the projector network-setup protocol
// uses (port 10000): the discovery probe, the discovery reply, the SET packet
// and the SET acknowledgement. No sockets here; the UDP client builds on this.
//
// All fields are fixed-width ASCII. Network addresses travel as 8 upper-case
// hex characters. Bytes are decoded as Latin-1 so a stray non-ASCII byte in a
// reply survives the round trip into the SET packet unchanged.

import 'dart:convert';
import 'dart:typed_data';

import 'package:projector_grid/core/services/easynt_crypto.dart';

/// UDP port the projectors listen on and answer from.
const int kEasyntPort = 10000;

const int _cr = 0x0D;
const int _replyLength = 126;

/// A login and password pair.
class EasyntAccount {
  const EasyntAccount({required this.id, required this.password});

  final String id;
  final String password;
}

/// The probe broadcast to find projectors: "Z02IPSEARCH" plus CR.
Uint8List buildSearchPacket() =>
    Uint8List.fromList([...latin1.encode('Z02IPSEARCH'), _cr]);

/// A discovery reply: `Z03IPACK` from a projector, `Z13IPACK` from an FMP box.
///
/// Layout (offsets in bytes): header 0..8, protocol 8..12, MAC 12..24,
/// category 24, model 25..41, name 41..57, serial 57..73, id 73..75, DHCP 75,
/// IP 76..84, subnet 84..92, gateway 92..100, DNS1 100..108, DNS2 108..116,
/// RandomNum 116..124, account flag 124, CR 125.
class EasyntReply {
  const EasyntReply({
    required this.isFmp,
    required this.protocol,
    required this.mac,
    required this.category,
    required this.model,
    required this.name,
    required this.serial,
    required this.id,
    required this.dhcp,
    required this.ipHex,
    required this.subnetHex,
    required this.gatewayHex,
    required this.dns1Hex,
    required this.dns2Hex,
    required this.randomNum,
    required this.accountFlag,
  });

  final bool isFmp;

  /// "0001", "0002" or "0003": selects the hash and the credential block.
  final String protocol;

  /// 12 hex characters.
  final String mac;

  /// One character the SET packet echoes back (at a different offset).
  final String category;
  final String model;
  final String name;
  final String serial;

  /// Two characters ahead of the DHCP flag, echoed back in the SET packet.
  final String id;

  /// "1" = DHCP, "0" = static.
  final String dhcp;

  /// Raw 8-character network fields. A field the projector has not set holds
  /// NUL bytes instead of hex digits; use the dotted getters for display.
  final String ipHex;
  final String subnetHex;
  final String gatewayHex;
  final String dns1Hex;
  final String dns2Hex;

  /// The per-session nonce, always 8 characters. The auth hash and the
  /// credential key both depend on it, so every discovery gives a fresh one.
  final String randomNum;

  /// One character after the nonce: "0" = set up, "2" or "3" = not set up.
  final String accountFlag;

  bool get isNotSetUp => accountFlag == '2' || accountFlag == '3';

  /// Dotted IPv4, or null when the field is not 8 hex characters (unset).
  String? get ipAddress => _hexToIp(ipHex);
  String? get subnetMask => _hexToIp(subnetHex);
  String? get gateway => _hexToIp(gatewayHex);
  String? get dns1 => _hexToIp(dns1Hex);
  String? get dns2 => _hexToIp(dns2Hex);

  /// Returns null when [d] is not a discovery reply.
  static EasyntReply? parse(Uint8List d) {
    if (d.length < _replyLength || d.last != _cr) return null;
    final header = latin1.decode(d.sublist(0, 8));
    final isFmp = header == 'Z13IPACK';
    if (header != 'Z03IPACK' && !isFmp) return null;

    String text(int start, int len) => _nulTrimmed(d, start, len);
    String raw(int start, int len) =>
        latin1.decode(d.sublist(start, start + len));

    // The tail is read from the end, so a reply a few bytes longer than the
    // known layout still yields the right nonce and flag.
    final flagAt = d.length - 2;
    return EasyntReply(
      isFmp: isFmp,
      protocol: text(8, 4),
      mac: text(12, 12),
      category: raw(24, 1),
      model: text(25, 16),
      name: text(41, 16),
      serial: text(57, 16),
      id: raw(73, 2),
      dhcp: raw(75, 1),
      ipHex: raw(76, 8),
      subnetHex: raw(84, 8),
      gatewayHex: raw(92, 8),
      dns1Hex: raw(100, 8),
      dns2Hex: raw(108, 8),
      randomNum: raw(flagAt - 8, 8),
      accountFlag: raw(flagAt, 1),
    );
  }
}

/// Builds the `Z04IPSET` packet for [reply].
///
/// With [newAccount] it is the 183-byte form that also carries the encrypted
/// login and password; without it, the 150-byte form that only writes the
/// name and network fields. Everything not overridden echoes the reply.
///
/// The auth hash and the credential key use the account the projector accepts
/// now: [currentAccount], or the built-in service account for a not-set-up
/// unit. The key always uses the projector's current IP, never [newIp].
///
/// [dhcp] true/false switches the unit to DHCP/static; null keeps its mode.
/// Only protocol 0001 on a projector is validated, so everything else throws
/// [UnsupportedError].
Uint8List buildSetPacket({
  required EasyntReply reply,
  EasyntAccount? currentAccount,
  EasyntAccount? newAccount,
  String? newName,
  String? newIp,
  String? newSubnet,
  String? newGateway,
  String? newDns1,
  String? newDns2,
  bool? dhcp,
}) {
  if (reply.protocol != '0001' || reply.isFmp) {
    throw UnsupportedError(
      'Setting a ${reply.isFmp ? 'FMP box' : 'projector'} with protocol '
      '${reply.protocol} is not supported',
    );
  }
  final auth =
      currentAccount ??
      (reply.isNotSetUp
          ? const EasyntAccount(
              id: kDefaultServiceId,
              password: kDefaultServicePassword,
            )
          : null);
  if (auth == null) {
    throw ArgumentError.value(
      currentAccount,
      'currentAccount',
      'required for a projector that is already set up',
    );
  }

  // The credential key is built from the unit's own IP.
  final unitIp = reply.ipAddress;
  if (newAccount != null && unitIp == null) {
    throw ArgumentError('the projector reports no IP address');
  }

  String addr(String? dotted, String fromReply) =>
      dotted != null ? ipToHex8(dotted) : _hex8OrZero(fromReply);

  final b = BytesBuilder();
  b.add(latin1.encode('Z04IPSET'));
  b.add(latin1.encode(reply.protocol));
  b.add(latin1.encode(reply.mac));
  b.add(
    latin1.encode(
      md5Hex(ascii.encode('${auth.id}:${auth.password}:${reply.randomNum}')),
    ),
  );
  b.add(latin1.encode(reply.category));
  b.add(_field16(reply.model));
  b.add(_field16(newName ?? reply.name));
  b.add(_field16(reply.serial));
  b.add(latin1.encode(reply.id));
  b.add(latin1.encode(dhcp == null ? reply.dhcp : (dhcp ? '1' : '0')));
  b.add(ascii.encode(addr(newIp, reply.ipHex)));
  b.add(ascii.encode(addr(newSubnet, reply.subnetHex)));
  b.add(ascii.encode(addr(newGateway, reply.gatewayHex)));
  b.add(ascii.encode(addr(newDns1, reply.dns1Hex)));
  b.add(ascii.encode(addr(newDns2, reply.dns2Hex)));
  if (newAccount == null) {
    b.add(ascii.encode('1'));
  } else {
    b.add(ascii.encode('31'));
    b.add(
      buildEncryptedCredentialBlock(
        newId: newAccount.id,
        newPassword: newAccount.password,
        authId: auth.id,
        authPassword: auth.password,
        randomNum: reply.randomNum,
        ipAddress: unitIp!,
      ),
    );
  }
  b.addByte(_cr);
  return b.toBytes();
}

/// What a `Z05IPACK` result code means.
enum EasyntSetOutcome {
  /// Code "0": the projector applied the change.
  success,

  /// Code "3": the projector refused, for example an account change on a model
  /// that does not support it, or a rejected current account.
  rejected,

  /// Any other code; kept raw in [EasyntSetResult.code].
  unknown,
}

/// The projector's acknowledgement of a SET: `Z05IPACK` plus a result code.
class EasyntSetResult {
  const EasyntSetResult(this.code);

  /// The raw result character.
  final String code;

  EasyntSetOutcome get outcome => switch (code) {
    '0' => EasyntSetOutcome.success,
    '3' => EasyntSetOutcome.rejected,
    _ => EasyntSetOutcome.unknown,
  };

  /// Returns null when [d] is not a `Z05IPACK` packet.
  static EasyntSetResult? parse(Uint8List d) {
    if (d.length < 9 || latin1.decode(d.sublist(0, 8)) != 'Z05IPACK') {
      return null;
    }
    return EasyntSetResult(latin1.decode(d.sublist(8, 9)));
  }
}

final RegExp _hex8 = RegExp(r'^[0-9A-Fa-f]{8}$');

/// A field that is not 8 hex characters (an unset NUL field) goes out as
/// ASCII zeros, the way the device's own tool rebuilds it.
String _hex8OrZero(String field) =>
    _hex8.hasMatch(field) ? field.toUpperCase() : '00000000';

String? _hexToIp(String hex) {
  if (!_hex8.hasMatch(hex)) return null;
  return [
    for (var i = 0; i < 8; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ].join('.');
}

Uint8List _field16(String s) {
  final field = Uint8List(16);
  final bytes = latin1.encode(s);
  field.setRange(0, bytes.length.clamp(0, 16), bytes);
  return field;
}

String _nulTrimmed(Uint8List d, int start, int len) {
  var stop = start;
  while (stop < start + len && d[stop] != 0) {
    stop++;
  }
  return latin1.decode(d.sublist(start, stop));
}
