// Credential encryption for the projector network-setup protocol: a Panama
// based key derivation plus AES-128-ECB.
//
// Pure Dart (no I/O, no platform calls, no mutable top-level state), so it can
// run on the protocol worker isolate and be unit-tested directly.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../../features/workspace/domain/easynt_network_rules.dart'
    show parseIpv4;

/// The 32-byte (protocol 0001/0002) or 64-byte (0003) encrypted credential
/// block that goes at the tail of a set-credentials packet.
///
/// [newId] / [newPassword] (and [newPjlink] for 0003) are the credentials to
/// WRITE. [authId] / [authPassword] are the credentials the projector accepts
/// right now: the service account on a unit that is not set up yet (see
/// [kDefaultServiceId] / [kDefaultServicePassword]), the real account after
/// that. [randomNum] is the per-session nonce from the discovery reply and
/// [ipAddress] the projector's own dotted IPv4 address.
Uint8List buildEncryptedCredentialBlock({
  required String newId,
  required String newPassword,
  required String authId,
  required String authPassword,
  required String randomNum,
  required String ipAddress,
  String newPjlink = '',
  bool protocol0003 = false,
}) {
  final plaintext = _plaintextBlock(
    newId,
    newPassword,
    newPjlink,
    protocol0003,
  );
  final key = deriveAesKey(authId, authPassword, randomNum, ipAddress);
  // The device loads key, plaintext and ciphertext as little-endian 32-bit
  // words rather than as a raw byte stream. That is the same as byte-swapping
  // every 4-byte word on the way in and out of a standard AES-128-ECB.
  final ct = aesEcbEncrypt(_swapWords32(key), _swapWords32(plaintext));
  return _swapWords32(ct);
}

/// Reverses the byte order inside each 4-byte group.
Uint8List _swapWords32(Uint8List b) {
  final o = Uint8List(b.length);
  for (var i = 0; i + 3 < b.length; i += 4) {
    o[i] = b[i + 3];
    o[i + 1] = b[i + 2];
    o[i + 2] = b[i + 1];
    o[i + 3] = b[i];
  }
  return o;
}

/// Derives the 16-byte AES key from the credentials the projector currently
/// accepts:
///
///   authbuf = authId ":" authPassword ":" random[0..8] ":" ipHex8
///   md5     = MD5(ASCII(authbuf))
///   seed[5] = [BE32(md5[0..4]), BE32(md5[4..8]), BE32(md5[8..12]),
///              BE32(md5[12..16]), 0]
///   key     = first 4 Panama output words, big-endian
///
/// [randomNum] is the fixed 8-character field of the discovery reply.
Uint8List deriveAesKey(
  String authId,
  String authPassword,
  String randomNum,
  String ipAddress,
) {
  // The packet auth hash covers the whole field, so a nonce longer than 8
  // characters would make hash and key disagree: it means the parser let the
  // next field leak into the nonce.
  final random8 = randomNum.length > 8 ? randomNum.substring(0, 8) : randomNum;
  final authbuf = '$authId:$authPassword:$random8:${ipToHex8(ipAddress)}';
  final md5 = crypto.md5.convert(ascii.encode(authbuf)).bytes;

  final seed = Uint32List(5);
  for (var j = 0; j < 4; j++) {
    seed[j] =
        (md5[4 * j] << 24) |
        (md5[4 * j + 1] << 16) |
        (md5[4 * j + 2] << 8) |
        md5[4 * j + 3];
  }

  final pnReg = Uint32List(_pnRegLen);
  _spRandom(pnReg, seed, _seedLen);
  final kw = _pRandom(pnReg, 4);

  final key = Uint8List(16);
  for (var j = 0; j < 4; j++) {
    key[4 * j] = (kw[j] >>> 24) & 0xff;
    key[4 * j + 1] = (kw[j] >>> 16) & 0xff;
    key[4 * j + 2] = (kw[j] >>> 8) & 0xff;
    key[4 * j + 3] = kw[j] & 0xff;
  }
  return key;
}

/// Lower-case hex MD5 of [bytes] (used for the packet auth hash).
String md5Hex(List<int> bytes) => crypto.md5.convert(bytes).toString();

/// Lower-case hex SHA-256 of [bytes] (used for the packet auth hash).
String sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

/// Dotted IPv4 as upper-case hex, e.g. "192.168.0.8" gives "C0A80008".
///
/// Throws [ArgumentError] for anything [parseIpv4] refuses: a field that is
/// not exactly 8 characters would shift every field after it in a packet.
String ipToHex8(String ipAddress) {
  final value = parseIpv4(ipAddress);
  if (value == null) {
    throw ArgumentError.value(
      ipAddress,
      'ipAddress',
      'not a dotted IPv4 address',
    );
  }
  return value.toRadixString(16).padLeft(8, '0').toUpperCase();
}

/// The built-in service account a projector that is not set up yet accepts.
/// It is the auth id/password for both the packet hash and the key seed until
/// a real account exists.
const String kDefaultServiceId = 'DisP_IdServicE';
const String kDefaultServicePassword = 'DisP_Pw1565';

/// ID(16) + Password(16) [+ PJLink password(32) for 0003], each ASCII and
/// NUL-padded to its field width.
Uint8List _plaintextBlock(
  String id,
  String password,
  String pjlink,
  bool protocol0003,
) {
  final out = BytesBuilder();
  out.add(_asciiField(id, 16));
  out.add(_asciiField(password, 16));
  if (protocol0003) out.add(_asciiField(pjlink, 32));
  return out.toBytes();
}

Uint8List _asciiField(String s, int width) {
  final field = Uint8List(width);
  final bytes = ascii.encode(s);
  field.setRange(0, bytes.length.clamp(0, width), bytes);
  return field;
}

// Panama (Daemen and Clapp, 1998). State is a 17-word "reg" and a 256-word
// "buffer" (32 stages of 8 words), carried flat in pnReg[273] = reg + buffer.

const int _pnRegLen = 273;
const int _seedLen = 5;
// Fills the unused words of the 16-word seed block.
const int _seedPad = 0x9CD0D89D;
const int _m32 = 0xFFFFFFFF;

int _rotl(int x, int n) {
  n &= 31;
  if (n == 0) return x & _m32;
  return ((x << n) | (x >>> (32 - n))) & _m32;
}

void _panamaReset(Uint32List reg, Uint32List buffer) {
  for (var i = 0; i < 17; i++) {
    reg[i] = 0;
  }
  for (var i = 0; i < 256; i++) {
    buffer[i] = 0;
  }
}

/// rho = gamma, pi, theta, sigma in that order. [in1] and [in2] are the two
/// 8-word inputs folded in by sigma.
void _rho(Uint32List a, Uint32List in1, Uint32List in2) {
  final b = Uint32List(17);

  for (var i = 0; i < 17; i++) {
    b[i] = a[i];
  }
  // gamma: a[i] = b[i] ^ (b[i+1] | ~b[i+2])
  for (var i = 0; i < 17; i++) {
    a[i] = (b[i] ^ (b[(i + 1) % 17] | (~b[(i + 2) % 17] & _m32))) & _m32;
  }
  for (var i = 0; i < 17; i++) {
    b[i] = a[i];
  }
  // pi: a[i] = rotl(b[(7*i) mod 17], (i*(i+1)/2) mod 32)
  for (var i = 0; i < 17; i++) {
    final r = ((i * (i + 1)) ~/ 2) % 32;
    a[i] = _rotl(b[(7 * i) % 17], r);
  }
  for (var i = 0; i < 17; i++) {
    b[i] = a[i];
  }
  // theta: a[i] = b[i] ^ b[i+1] ^ b[i+4]
  for (var i = 0; i < 17; i++) {
    a[i] = (b[i] ^ b[(i + 1) % 17] ^ b[(i + 4) % 17]) & _m32;
  }
  // sigma: a[0] ^= 1, a[1+i] ^= in1[i], a[9+i] ^= in2[i]
  a[0] = (a[0] ^ 1) & _m32;
  for (var i = 0; i < 8; i++) {
    a[i + 1] = (a[i + 1] ^ in1[i]) & _m32;
    a[i + 9] = (a[i + 9] ^ in2[i]) & _m32;
  }
}

/// Buffer LFSR update; [q] is the 8-word block fed into stage 0.
void _lambda(Uint32List buffer, Uint32List q) {
  final l = Uint32List(8);
  for (var j = 0; j < 8; j++) {
    l[j] = buffer[248 + j];
  }
  final nb = Uint32List(256);
  // Stages 1..31 take the old stages 0..30.
  for (var s = 1; s <= 31; s++) {
    for (var j = 0; j < 8; j++) {
      nb[s * 8 + j] = buffer[(s - 1) * 8 + j];
    }
  }
  // Stage 25 also takes the feedback tap: old stage 31 rotated by 2 words.
  for (var j = 0; j < 8; j++) {
    nb[25 * 8 + j] = (nb[25 * 8 + j] ^ l[(j + 2) % 8]) & _m32;
  }
  for (var j = 0; j < 8; j++) {
    nb[j] = (q[j] ^ l[j]) & _m32;
  }
  for (var i = 0; i < 256; i++) {
    buffer[i] = nb[i];
  }
}

void _panamaPush(Uint32List p, Uint32List reg, Uint32List buffer) {
  final q = Uint32List(8);
  for (var i = 0; i < 8; i++) {
    q[i] = buffer[128 + i];
  }
  _lambda(buffer, p);
  _rho(reg, p, q);
}

void _panamaPull(Uint32List out, Uint32List reg, Uint32List buffer) {
  final in1 = Uint32List(8);
  final in2 = Uint32List(8);
  for (var i = 0; i < 8; i++) {
    out[i] = reg[9 + i];
    in2[i] = buffer[128 + i];
    in1[i] = buffer[32 + i];
  }
  _lambda(buffer, in1);
  _rho(reg, in1, in2);
}

/// Seeds the generator from the first [seedLen] words of [seed] and leaves the
/// primed state in [pnReg].
void _spRandom(Uint32List pnReg, Uint32List seed, int seedLen) {
  final reg = Uint32List(17);
  final buffer = Uint32List(256);
  for (var i = 0; i < 17; i++) {
    reg[i] = pnReg[i];
  }
  for (var i = 0; i < 256; i++) {
    buffer[i] = pnReg[17 + i];
  }

  final w = Uint32List(16);
  for (var i = 0; i < 16; i++) {
    w[i] = i < seedLen ? seed[i] : _seedPad;
  }

  _panamaReset(reg, buffer);
  _panamaPush(Uint32List.sublistView(w, 0, 8), reg, buffer);
  _panamaPush(Uint32List.sublistView(w, 8, 16), reg, buffer);

  // 32 discarded pulls prime the LFSR pipeline.
  final scratch = Uint32List(8);
  for (var i = 0; i < 32; i++) {
    _panamaPull(scratch, reg, buffer);
  }

  for (var i = 0; i < 17; i++) {
    pnReg[i] = reg[i];
  }
  for (var i = 0; i < 256; i++) {
    pnReg[17 + i] = buffer[i];
  }
}

/// Pulls [nWords] words of output from the primed [pnReg].
Uint32List _pRandom(Uint32List pnReg, int nWords) {
  final reg = Uint32List(17);
  final buffer = Uint32List(256);
  for (var i = 0; i < 17; i++) {
    reg[i] = pnReg[i];
  }
  for (var i = 0; i < 256; i++) {
    buffer[i] = pnReg[17 + i];
  }

  final out = Uint32List(nWords);
  var i = 0;
  final block = Uint32List(8);
  while (i + 8 <= nWords) {
    _panamaPull(block, reg, buffer);
    for (var k = 0; k < 8; k++) {
      out[i + k] = block[k];
    }
    i += 8;
  }
  // Remainder: one more pull, keep its first few words.
  final rem = nWords & 7;
  if (rem > 0) {
    _panamaPull(block, reg, buffer);
    for (var k = 0; k < rem; k++) {
      out[k] = block[k];
    }
  }
  return out;
}

// Standard AES-128 (FIPS-197), encrypt only: setting credentials never
// decrypts. The device's little-endian word order is handled by the callers
// (_swapWords32), so this stays a plain cipher with a known-answer test.

/// Encrypts [data] (a multiple of 16 bytes) under [key16] in ECB mode.
Uint8List aesEcbEncrypt(Uint8List key16, Uint8List data) {
  assert(key16.length == 16);
  assert(data.length % 16 == 0);
  final roundKeys = _aesKeyExpansion(key16);
  final out = Uint8List(data.length);
  for (var off = 0; off < data.length; off += 16) {
    final block = Uint8List(16)..setRange(0, 16, data, off);
    _aesEncryptBlock(block, roundKeys);
    out.setRange(off, off + 16, block);
  }
  return out;
}

const List<int> _sbox = [
  0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, //
  0xfe, 0xd7, 0xab, 0x76, 0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0,
  0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0, 0xb7, 0xfd, 0x93, 0x26,
  0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
  0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2,
  0xeb, 0x27, 0xb2, 0x75, 0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0,
  0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84, 0x53, 0xd1, 0x00, 0xed,
  0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
  0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f,
  0x50, 0x3c, 0x9f, 0xa8, 0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5,
  0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2, 0xcd, 0x0c, 0x13, 0xec,
  0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
  0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14,
  0xde, 0x5e, 0x0b, 0xdb, 0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c,
  0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79, 0xe7, 0xc8, 0x37, 0x6d,
  0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
  0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f,
  0x4b, 0xbd, 0x8b, 0x8a, 0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e,
  0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e, 0xe1, 0xf8, 0x98, 0x11,
  0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
  0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f,
  0xb0, 0x54, 0xbb, 0x16,
];

const List<int> _rcon = [
  0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36, //
];

/// AES-128 key expansion: 11 round keys, 176 bytes.
Uint8List _aesKeyExpansion(Uint8List key16) {
  final w = Uint8List(176)..setRange(0, 16, key16);
  var bytesGenerated = 16;
  var rconIdx = 0;
  final temp = Uint8List(4);
  while (bytesGenerated < 176) {
    for (var i = 0; i < 4; i++) {
      temp[i] = w[bytesGenerated - 4 + i];
    }
    if (bytesGenerated % 16 == 0) {
      final t = temp[0];
      temp[0] = temp[1];
      temp[1] = temp[2];
      temp[2] = temp[3];
      temp[3] = t;
      for (var i = 0; i < 4; i++) {
        temp[i] = _sbox[temp[i]];
      }
      temp[0] ^= _rcon[rconIdx++];
    }
    for (var i = 0; i < 4; i++) {
      w[bytesGenerated] = w[bytesGenerated - 16] ^ temp[i];
      bytesGenerated++;
    }
  }
  return w;
}

int _xtime(int x) => ((x << 1) ^ ((x & 0x80) != 0 ? 0x1b : 0)) & 0xff;

void _aesEncryptBlock(Uint8List s, Uint8List roundKeys) {
  _addRoundKey(s, roundKeys, 0);
  for (var round = 1; round <= 9; round++) {
    _subBytes(s);
    _shiftRows(s);
    _mixColumns(s);
    _addRoundKey(s, roundKeys, round);
  }
  _subBytes(s);
  _shiftRows(s);
  _addRoundKey(s, roundKeys, 10);
}

void _addRoundKey(Uint8List s, Uint8List rk, int round) {
  final o = round * 16;
  for (var i = 0; i < 16; i++) {
    s[i] ^= rk[o + i];
  }
}

void _subBytes(Uint8List s) {
  for (var i = 0; i < 16; i++) {
    s[i] = _sbox[s[i]];
  }
}

void _shiftRows(Uint8List s) {
  // The state is column-major: byte index = col * 4 + row.
  final t = Uint8List.fromList(s);
  for (var row = 1; row < 4; row++) {
    for (var col = 0; col < 4; col++) {
      s[col * 4 + row] = t[((col + row) % 4) * 4 + row];
    }
  }
}

void _mixColumns(Uint8List s) {
  for (var c = 0; c < 4; c++) {
    final o = c * 4;
    final a0 = s[o], a1 = s[o + 1], a2 = s[o + 2], a3 = s[o + 3];
    s[o] = _xtime(a0) ^ (_xtime(a1) ^ a1) ^ a2 ^ a3;
    s[o + 1] = a0 ^ _xtime(a1) ^ (_xtime(a2) ^ a2) ^ a3;
    s[o + 2] = a0 ^ a1 ^ _xtime(a2) ^ (_xtime(a3) ^ a3);
    s[o + 3] = (_xtime(a0) ^ a0) ^ a1 ^ a2 ^ _xtime(a3);
  }
}
