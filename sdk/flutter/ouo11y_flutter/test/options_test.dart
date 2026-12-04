import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/options.dart';

void main() {
  late List<String> notes;
  setUp(() => notes = []);

  test('values in range are kept, without a diagnostic', () {
    final o = checkedSessionOptions(
      const OuoSessionOptions(
        inactivityTimeout: Duration(minutes: 5),
        maxDuration: Duration(hours: 1),
        backgroundTimeout: Duration(minutes: 1),
      ),
      notes.add,
    );

    expect(o.inactivityTimeout, const Duration(minutes: 5));
    expect(o.maxDuration, const Duration(hours: 1));
    expect(o.backgroundTimeout, const Duration(minutes: 1));
    expect(notes, isEmpty);
  });

  test(
    'values out of range are brought into range, each with a diagnostic',
    () {
      final o = checkedSessionOptions(
        const OuoSessionOptions(
          inactivityTimeout: Duration(seconds: 10), // under 1 minute
          maxDuration: Duration(hours: 48), // over 24 hours
          backgroundTimeout: Duration.zero, // not positive: the default
        ),
        notes.add,
      );

      expect(o.inactivityTimeout, const Duration(minutes: 1));
      expect(o.maxDuration, const Duration(hours: 24));
      expect(o.backgroundTimeout, const Duration(minutes: 15));
      expect(notes, hasLength(3));
    },
  );

  test('the session rate is kept in 0..1; NaN is the default 1', () {
    double rate(double value) =>
        checkedSessionRate(OuoSamplingOptions(sessionRate: value), notes.add);

    expect(rate(0.25), 0.25);
    expect(rate(0), 0);
    expect(notes, isEmpty);
    expect(rate(1.5), 1);
    expect(rate(-1), 0);
    expect(rate(double.nan), 1);
    expect(notes, hasLength(3));
  });
}
