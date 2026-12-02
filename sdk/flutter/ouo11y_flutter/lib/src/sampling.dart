/// Deterministic session sampling, the rule of `@ouo11y/react-native` (`sampling.ts`) and of
/// rum-api's server-side cap (`services/rum-api/internal/sampling`): a session is in the sample
/// of `rate` for a decision `salt` when
///
///     fmix32(fnv1a32(salt + ":" + sessionId)) / 2^32 < rate
///
/// FNV-1a runs over UTF-16 code units, fmix32 is MurmurHash3's finalizer. The same id gets the
/// same answer on every SDK and on the server, so a server-side cap below the SDK's rate keeps a
/// subset of the SDK's sample (spec SMP-1).
library;

/// The decision a sampling hash is salted with, as `SAMPLING_SALT` in `@ouo11y/react-native`.
abstract final class SamplingSalt {
  static const session = 'session';
  static const replay = 'replay';
  static const replayOnError = 'replay_on_error';
}

/// `fmix32(fnv1a32(s))` over the UTF-16 code units of [s], an unsigned 32-bit value.
int samplingHash(String s) {
  var h = 0x811c9dc5;
  for (final unit in s.codeUnits) {
    h ^= unit;
    h = _mul32(h, 0x01000193);
  }
  h ^= h >> 16;
  h = _mul32(h, 0x85ebca6b);
  h ^= h >> 13;
  h = _mul32(h, 0xc2b2ae35);
  h ^= h >> 16;
  return h;
}

/// Whether [sessionId] is in the sample of [rate] (1: everything, 0: nothing) for [salt].
bool sampled(String sessionId, double rate, String salt) {
  if (rate >= 1) return true;
  if (!(rate > 0)) return false; // 0, negative, NaN
  return samplingHash('$salt:$sessionId') / 4294967296 < rate;
}

/// [value] clamped to [0, 1]; null or NaN gives [fallback] (spec CFG-2).
double sampleRate(double? value, double fallback) {
  if (value == null || value.isNaN) return fallback;
  return value.clamp(0.0, 1.0);
}

/// `Math.imul(a, b) >>> 0` for unsigned 32-bit [a] and [b]: the low 32 bits of the product,
/// computed in 16-bit halves so no intermediate leaves the exact integer range (also under
/// JavaScript's doubles).
int _mul32(int a, int b) {
  final low = (a & 0xffff) * b;
  final high = (((a >> 16) & 0xffff) * b) & 0xffff;
  return (low + (high << 16)) & 0xffffffff;
}
