import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/transport/otlp_log_exporter.dart';
import 'package:ouo11y_flutter/src/transport/outbox.dart';
import 'package:ouo11y_flutter/src/transport/outbox_files.dart';

/// A [Random] whose doubles are always [value]: backoffs become exact.
class _Fixed implements Random {
  _Fixed(this.value);
  final double value;
  @override
  double nextDouble() => value;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

/// A sender that records every attempt and answers from [answer].
class _Collector {
  final sent = <String>[];

  /// The answer to [body]'s attempt number [attempt] (1 for the first).
  SendResult Function(String body, int attempt) answer = (_, _) =>
      const SendResult(200);

  /// Attempts of [body] still held open, by body; released by [release].
  final holds = <String, Completer<void>>{};

  Future<SendResult> send(List<int> bytes) async {
    final body = utf8.decode(bytes);
    sent.add(body);
    final hold = holds[body];
    if (hold != null) await hold.future;
    return answer(body, sent.where((b) => b == body).length);
  }
}

List<int> _b(String s) => utf8.encode(s);

Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late _Collector collector;
  setUp(() => collector = _Collector());

  Outbox outbox({
    Duration retryInitial = const Duration(milliseconds: 20),
    int maxEntries = 500,
    int maxBytes = 5 * 1024 * 1024,
    List<String>? log,
  }) => Outbox(
    collector.send,
    retryInitial: retryInitial,
    maxEntries: maxEntries,
    maxBytes: maxBytes,
    random: _Fixed(1),
    log: log?.add,
  );

  test('sends the oldest first and forgets what is accepted', () async {
    final o = outbox();
    o
      ..put(_b('a'))
      ..put(_b('b'))
      ..put(_b('c'));
    await o.drain();

    expect(collector.sent, ['a', 'b', 'c']);
    expect(o.length, 0);
  });

  test(
    'a final answer costs one attempt and does not block the queue (C11.3)',
    () async {
      for (final status in [400, 401, 408, 413, 500, 501, 505, 302]) {
        collector = _Collector()
          ..answer = (body, _) => SendResult(body == 'a' ? status : 200);
        final o = outbox();
        o
          ..put(_b('a'))
          ..put(_b('b'));
        await o.drain();

        expect(collector.sent, ['a', 'b'], reason: 'HTTP $status');
        expect(o.length, 0, reason: 'HTTP $status');
      }
    },
  );

  test('a retryable answer keeps the request first, then retries it', () async {
    for (final status in [0, 429, 502, 503, 504]) {
      collector = _Collector()
        ..answer = (body, attempt) =>
            SendResult(body == 'a' && attempt == 1 ? status : 200);
      final o = outbox();
      o
        ..put(_b('a'))
        ..put(_b('b'));
      await o.drain();

      // Stopped at the failure: b waits behind a, so the order holds.
      expect(collector.sent, ['a'], reason: 'status $status');
      expect(o.waiting, isTrue);
      expect(o.length, 2);

      await _wait(100); // the backoff is at most 20 ms here
      expect(collector.sent, ['a', 'a', 'b'], reason: 'status $status');
      expect(o.length, 0);
    }
  });

  test('Retry-After is honoured as a minimum wait', () async {
    collector.answer = (_, attempt) => attempt == 1
        ? const SendResult(503, retryAfter: Duration(milliseconds: 250))
        : const SendResult(200);
    final o = outbox(retryInitial: const Duration(milliseconds: 1));
    o.put(_b('a'));
    await o.drain();

    await _wait(80);
    expect(collector.sent, ['a'], reason: 'not before Retry-After');
    await _wait(400);
    expect(collector.sent, ['a', 'a']);
  });

  test('while a retry waits, new requests are queued, not sent', () async {
    collector.answer = (body, attempt) =>
        SendResult(body == 'a' && attempt == 1 ? 503 : 200);
    final o = outbox(retryInitial: const Duration(hours: 1));
    o.put(_b('a'));
    await o.drain();
    o.put(_b('b'));
    await _wait(30);

    expect(collector.sent, ['a']);
    expect(o.length, 2);

    // drain (what flush calls) retries at once instead of waiting for the backoff.
    await o.drain();
    expect(collector.sent, ['a', 'a', 'b']);
    expect(o.length, 0);
  });

  test(
    'beyond maxEntries the oldest wait is dropped, never the one being sent',
    () async {
      final log = <String>[];
      collector.holds['a'] = Completer<void>();
      final o = outbox(maxEntries: 2, log: log);
      o.put(_b('a')); // in flight, held open
      await _wait(10);
      o
        ..put(_b('b'))
        ..put(_b('c'))
        ..put(_b('d'));
      collector.holds['a']!.complete();
      await o.drain();

      expect(collector.sent, ['a', 'd']);
      expect(log, contains('outbox full: 1 oldest requests dropped'));
    },
  );

  test('beyond maxBytes the oldest are dropped', () async {
    collector.answer = (body, attempt) =>
        SendResult(body == 'aaaa' && attempt == 1 ? 503 : 200);
    final o = outbox(maxBytes: 10, retryInitial: const Duration(hours: 1));
    o.put(_b('aaaa'));
    await o.drain(); // aaaa waits for a retry
    o
      ..put(_b('bbbb'))
      ..put(_b('cccc')); // 12 bytes: aaaa goes
    await o.drain();

    expect(collector.sent, ['aaaa', 'bbbb', 'cccc']);
    expect(o.length, 0);
  });

  test('a sender that throws counts as no answer, and is retried', () async {
    var calls = 0;
    final o = Outbox(
      (body) async {
        if (++calls == 1) throw StateError('boom');
        return const SendResult(200);
      },
      retryInitial: const Duration(milliseconds: 5),
      random: _Fixed(1),
    );
    o.put(_b('a'));
    await o.drain();
    expect(o.waiting, isTrue);

    await _wait(60);
    expect(calls, 2);
    expect(o.length, 0);
  });

  test('stop cancels the retry and sends nothing more', () async {
    collector.answer = (_, _) => const SendResult(503);
    final o = outbox();
    o.put(_b('a'));
    await o.drain();
    o.stop();
    o.put(_b('b'));
    await _wait(80);
    await o.drain();

    expect(collector.sent, ['a']);
  });

  group('retryDelay', () {
    test('doubles from the initial wait up to five minutes', () {
      Duration d(int failures) => retryDelay(failures, random: 1);
      expect(d(1), const Duration(seconds: 1));
      expect(d(2), const Duration(seconds: 2));
      expect(d(3), const Duration(seconds: 4));
      expect(d(9), const Duration(seconds: 256));
      expect(d(10), const Duration(minutes: 5));
      expect(d(1000), const Duration(minutes: 5));
    });

    test('full jitter: a random share of the ceiling', () {
      expect(retryDelay(3, random: 0.5), const Duration(seconds: 2));
      expect(retryDelay(3, random: 0), Duration.zero);
    });

    test('Retry-After is a minimum, capped at five minutes', () {
      const after = Duration(seconds: 7);
      expect(retryDelay(1, random: 0.1, retryAfter: after), after);
      expect(
        retryDelay(3, random: 1, retryAfter: const Duration(seconds: 1)),
        const Duration(seconds: 4),
      );
      expect(
        retryDelay(1, random: 1, retryAfter: const Duration(hours: 1)),
        const Duration(minutes: 5),
      );
    });

    test('retryable', () {
      expect([0, 429, 502, 503, 504].every(retryable), isTrue);
      expect([200, 400, 408, 500, 501, 505].any(retryable), isFalse);
    });
  });

  group('on disk', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('outbox'));
    tearDown(() => dir.delete(recursive: true));

    Outbox onDisk(_Collector c, {int maxEntries = 500, int Function()? now}) =>
        Outbox(
          c.send,
          files: Future.value(OutboxFiles(dir)),
          maxEntries: maxEntries,
          retryInitial: const Duration(hours: 1),
          random: _Fixed(1),
          now: now,
        );

    /// The request files in the folder, oldest first, with their content.
    Future<List<String>> stored() async {
      final files = (await dir.list().toList()).whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      return [for (final f in files) await f.readAsString()];
    }

    /// Writes a request file as an earlier run would have left it.
    Future<void> leftBehind(int stamp, String body) =>
        File('${dir.path}/${OutboxFiles.nameFor(stamp, 1)}')
            .writeAsString(body);

    test(
      'a request is on disk while it is sent and deleted once answered',
      () async {
        collector.holds['a'] = Completer<void>();
        final o = onDisk(collector);
        final put = o.put(_b('a'));
        await put; // put completes once the request is on disk
        expect(await stored(), ['a']);

        collector.holds['a']!.complete();
        await o.drain();
        await _wait(20); // the delete runs after the answer
        expect(await stored(), isEmpty);
        expect(o.persistent, isTrue);
      },
    );

    test('what a killed run could not send, the next run sends, oldest first (C11.1)', () async {
      // Run 1: offline. The requests stay on disk; then the app is killed.
      final offline = _Collector()..answer = (_, _) => const SendResult(0);
      final run1 = onDisk(offline);
      await run1.put(_b('a'));
      await run1.put(_b('b'));
      await run1.drain();
      run1.stop();
      expect(await stored(), ['a', 'b']);

      // Run 2: online. It loads them and sends them before anything new.
      final run2 = onDisk(collector);
      await run2.ready;
      await run2.put(_b('c'));
      await run2.drain();
      await _wait(20);

      expect(collector.sent, ['a', 'b', 'c']);
      expect(await stored(), isEmpty);
    });

    test('a write cut short by a kill is deleted, never sent', () async {
      await leftBehind(1000, 'whole');
      await File('${dir.path}/${OutboxFiles.nameFor(1001, 2)}.tmp')
          .writeAsString('half');

      final o = onDisk(collector);
      await o.ready;
      await o.drain();
      await _wait(20);

      expect(collector.sent, ['whole']);
      expect(await dir.list().toList(), isEmpty);
    });

    test('names keep put order when the clock moves back (N77)', () async {
      // A file stamped far ahead, then a clock that went back: the new request still sorts after.
      await leftBehind(9000000000000, 'old');
      final offline = _Collector()..answer = (_, _) => const SendResult(0);
      final clock = [5000, 1000];
      final run1 = onDisk(offline, now: () => clock.removeAt(0));
      await run1.put(_b('new1'));
      await run1.put(_b('new2'));
      await run1.drain();
      run1.stop();
      expect(await stored(), ['old', 'new1', 'new2']);

      final run2 = onDisk(collector);
      await run2.ready;
      await run2.drain();
      expect(collector.sent, ['old', 'new1', 'new2']);
    });

    test(
      'stored requests beyond the bounds are dropped oldest first, files too',
      () async {
        await leftBehind(1000, 'r1');
        await leftBehind(1001, 'r2');
        await leftBehind(1002, 'r3');

        final o = onDisk(collector, maxEntries: 2);
        await o.ready;
        await o.drain();
        await _wait(20);

        expect(collector.sent, ['r2', 'r3']);
        expect(await stored(), isEmpty);
      },
    );

    test(
      'a directory that cannot be used keeps requests in memory, still sent',
      () async {
        final o = Outbox(
          collector.send,
          files: Future.value(OutboxFiles(Directory('/dev/null/ouo'))),
        );
        await o.put(_b('a'));
        await o.drain();

        expect(o.persistent, isFalse);
        expect(collector.sent, ['a']);
      },
    );
  });
}
