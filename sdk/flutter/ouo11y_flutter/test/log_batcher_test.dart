import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/otlp_json.dart';
import 'package:ouo11y_flutter/src/transport/log_batcher.dart';

LogRecord _record(int i) => LogRecord(time: DateTime(2026), body: 'r$i');

List<String> _bodies(List<LogRecord> batch) => [for (final r in batch) r.body];

void main() {
  /// Every batch exported, in order.
  late List<List<LogRecord>> batches;
  Future<void> collect(List<LogRecord> batch) async => batches.add(batch);

  setUp(() => batches = []);

  test('records leave together, one delay after the first', () async {
    final batcher = LogBatcher(
      collect,
      delay: const Duration(milliseconds: 50),
    );
    for (var i = 0; i < 10; i++) {
      batcher.add(_record(i));
    }
    expect(batches, isEmpty);

    await Future<void>.delayed(const Duration(milliseconds: 150));

    expect(batches, hasLength(1));
    expect(_bodies(batches.single), [for (var i = 0; i < 10; i++) 'r$i']);
  });

  test('a full batch leaves at once, without waiting for the delay', () async {
    final batcher = LogBatcher(
      collect,
      delay: const Duration(hours: 1),
      maxBatch: 4,
    );
    for (var i = 0; i < 4; i++) {
      batcher.add(_record(i));
    }
    await Future<void>.delayed(Duration.zero);

    expect(batches.map(_bodies), [
      ['r0', 'r1', 'r2', 'r3'],
    ]);
  });

  test('flush sends everything in batches of maxBatch, oldest first', () async {
    final batcher = LogBatcher(
      collect,
      delay: const Duration(hours: 1),
      maxBatch: 4,
    );
    for (var i = 0; i < 10; i++) {
      batcher.add(_record(i));
    }
    await batcher.flush();

    expect(batches.map((b) => b.length), [4, 4, 2]);
    expect(batches.expand(_bodies), [for (var i = 0; i < 10; i++) 'r$i']);
    expect(batcher.pending, 0);
  });

  test('beyond maxQueue the oldest records are dropped and counted', () async {
    var dropped = 0;
    final batcher = LogBatcher(
      collect,
      delay: const Duration(hours: 1),
      maxBatch: 100,
      maxQueue: 5,
      onDropped: (n) => dropped += n,
    );
    for (var i = 0; i < 8; i++) {
      batcher.add(_record(i));
    }
    await batcher.flush();

    expect(dropped, 3);
    expect(batches.expand(_bodies), ['r3', 'r4', 'r5', 'r6', 'r7']);
  });

  test(
    'one batch in flight at a time; flush waits for records added meanwhile',
    () async {
      var inFlight = 0;
      var most = 0;
      final release = <Completer<void>>[];
      final batcher = LogBatcher(
        (batch) async {
          inFlight++;
          most = inFlight > most ? inFlight : most;
          final done = Completer<void>();
          release.add(done);
          await done.future;
          batches.add(batch);
          inFlight--;
        },
        delay: const Duration(hours: 1),
        maxBatch: 2,
      );

      batcher.add(_record(0));
      batcher.add(_record(1)); // full: the first batch leaves
      var flushed = false;
      unawaited(batcher.flush().then((_) => flushed = true));
      batcher.add(_record(2));
      batcher.add(_record(3)); // full again while the first is in flight

      while (batches.length < 2) {
        await Future<void>.delayed(Duration.zero);
        if (release.isNotEmpty && !release.last.isCompleted) {
          release.last.complete();
        }
      }
      await Future<void>.delayed(Duration.zero);

      expect(most, 1);
      expect(batches.map(_bodies), [
        ['r0', 'r1'],
        ['r2', 'r3'],
      ]);
      expect(flushed, isTrue);
    },
  );

  test('an export that throws does not stop the queue', () async {
    var calls = 0;
    final batcher = LogBatcher(
      (batch) async {
        calls++;
        if (calls == 1) throw StateError('boom');
        batches.add(batch);
      },
      delay: const Duration(hours: 1),
      maxBatch: 1,
    );
    batcher.add(_record(0));
    batcher.add(_record(1));
    await batcher.flush();

    expect(calls, 2);
    expect(batches.expand(_bodies), ['r1']);
  });

  test('flush with nothing queued completes', () async {
    await LogBatcher(collect).flush();
    expect(batches, isEmpty);
  });

  test('after close nothing is sent', () async {
    final batcher = LogBatcher(
      collect,
      delay: const Duration(milliseconds: 20),
    );
    batcher.add(_record(0));
    batcher.close();
    batcher.add(_record(1));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await batcher.flush();

    expect(batches, isEmpty);
  });
}
