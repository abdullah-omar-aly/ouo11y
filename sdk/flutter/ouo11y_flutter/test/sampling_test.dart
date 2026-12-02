import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/sampling.dart';

/// Shared with `sdk/react-native/test/sampling.test.ts` and
/// `services/rum-api/internal/sampling/sampling_test.go`: every SDK and the server-side cap must
/// agree on every session id.
const _vectors = <(String, int)>[
  ('', 0xab3e7c0b),
  ('a', 0x1a80b1b3),
  ('replay:3c63803d-6d13-4d79-944a-72c1c26f23cb', 0x1a72a21c),
  ('session:é😀x', 0x30555dd9), // é is one UTF-16 unit, 😀 two
];

void main() {
  test('matches the React Native and Go reference vectors', () {
    for (final (s, h) in _vectors) {
      expect(samplingHash(s), h, reason: s);
    }
  });

  test(
    'keeps everything at 1, nothing at 0, about the rate in between, nested',
    () {
      var half = 0;
      var fifth = 0;
      for (var i = 0; i < 20000; i++) {
        final id = 's-$i';
        expect(sampled(id, 1, SamplingSalt.session), isTrue);
        expect(sampled(id, 0, SamplingSalt.session), isFalse);
        final a = sampled(id, 0.5, SamplingSalt.session);
        final b = sampled(id, 0.2, SamplingSalt.session);
        // A smaller rate keeps a subset of a larger one.
        if (b) expect(a, isTrue, reason: id);
        if (a) half++;
        if (b) fifth++;
      }
      expect(half / 20000, inInclusiveRange(0.47, 0.53));
      expect(fifth / 20000, inInclusiveRange(0.18, 0.22));
    },
  );

  test('the salt makes independent decisions', () {
    var both = 0;
    for (var i = 0; i < 20000; i++) {
      final id = 's-$i';
      if (sampled(id, 0.5, SamplingSalt.session) &&
          sampled(id, 0.5, SamplingSalt.replay)) {
        both++;
      }
    }
    expect(both / 20000, inInclusiveRange(0.22, 0.28));
  });

  test('NaN and negative rates keep nothing', () {
    expect(sampled('x', double.nan, SamplingSalt.session), isFalse);
    expect(sampled('x', -1, SamplingSalt.session), isFalse);
  });

  test('sampleRate clamps', () {
    expect(sampleRate(null, 1), 1);
    expect(sampleRate(double.nan, 0), 0);
    expect(sampleRate(2, 0), 1);
    expect(sampleRate(-1, 1), 0);
    expect(sampleRate(0.25, 1), 0.25);
  });
}
