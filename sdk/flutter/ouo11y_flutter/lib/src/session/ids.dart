import 'dart:math';

final Random _random = _secureRandom();

/// A random 128-bit id written as 32 lowercase hex characters, a UUID v4 without its dashes
/// (`session.id` syntax, spec SES-1; Muninn rejects any other form, docs/specs/muninn.md).
///
/// From the platform's secure generator; `Random()` only where there is none, as
/// `@ouo11y/react-native` falls back to `Math.random`.
String newSessionId([Random? random]) {
  final r = random ?? _random;
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // RFC 4122 variant
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Random _secureRandom() {
  try {
    return Random.secure();
  } on UnsupportedError {
    return Random();
  }
}
