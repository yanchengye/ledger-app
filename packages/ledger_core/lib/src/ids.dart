import 'dart:math';

/// Generates URL-safe random ids (32 hex chars, uuid-v4 shaped).
String newId() {
  const hex = '0123456789abcdef';
  final rnd = Random.secure();
  final b = List<int>.generate(16, (_) => rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final sb = StringBuffer();
  for (var i = 0; i < 16; i++) {
    sb.write(hex[b[i] >> 4]);
    sb.write(hex[b[i] & 15]);
    if (i == 3 || i == 5 || i == 7 || i == 9) sb.write('-');
  }
  return sb.toString();
}

/// Generates an invite code like `K7M2QX` (no ambiguous 0/O/1/I/L).
String newInviteCode({int length = 6}) {
  const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final rnd = Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < length; i++) {
    sb.write(alphabet[rnd.nextInt(alphabet.length)]);
  }
  return sb.toString();
}

/// Normalises a user-typed invite code (`k7m2 qx` -> `K7M2QX`).
String normalizeInviteCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');