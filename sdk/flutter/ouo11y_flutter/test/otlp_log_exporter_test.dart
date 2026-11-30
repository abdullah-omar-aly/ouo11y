import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/otlp_json.dart';
import 'package:ouo11y_flutter/src/transport/otlp_log_exporter.dart';
import 'package:ouo11y_flutter/src/version.dart';

import 'support/fake_collector.dart';

void main() {
  const devAuthorization = 'Basic ZGVtbzpwdF9kZXZfZGVtb18wMDAwMDAwMDAwMDAwMDAw';
  final record = LogRecord(
    time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    eventName: 'button.tapped',
    body: 'button.tapped',
    attributes: {'event.name': 'button.tapped'},
  );
  const resource = {'service.name': 'flutter-test'};

  late FakeCollector collector;

  setUp(() async {
    collector = FakeCollector();
    await collector.start();
  });
  tearDown(() => collector.stop());

  OtlpLogExporter exporter({
    Duration timeout = sendTimeout,
    int maxRequestBytes = defaultMaxRequestBytes,
    void Function(int)? onTooLarge,
  }) => OtlpLogExporter(
    url: collector.logsUrl,
    headers: {
      'Authorization': basicAuthorization(
        'demo',
        'pt_dev_demo_0000000000000000',
      ),
    },
    resource: resource,
    timeout: timeout,
    maxRequestBytes: maxRequestBytes,
    onTooLarge: onTooLarge,
  );

  /// The record bodies inside one encoded request.
  List<String> recordBodies(List<int> body) => [
    for (final rl in jsonDecode(utf8.decode(body))['resourceLogs'] as List)
      for (final sl in rl['scopeLogs'] as List)
        for (final r in sl['logRecords'] as List)
          r['body']['stringValue'] as String,
  ];

  /// A record whose encoding is a little over [bytes] long.
  LogRecord sized(int i, int bytes) => LogRecord(
    time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
    body: 'r$i ${'x' * bytes}',
  );

  test('basicAuthorization gives the dev project header', () {
    expect(
      basicAuthorization('demo', 'pt_dev_demo_0000000000000000'),
      devAuthorization,
    );
  });

  test(
    'posts the gzip OTLP/JSON body to /v1/logs with the credential',
    () async {
      final e = exporter();
      final [body] = await e.encode([record]);
      final result = await e.send(body);

      expect(result.status, 200);
      expect(result.accepted, isTrue);
      expect(result.rejected, 0);
      final request = collector.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/v1/logs');
      expect(request.headers, {
        'content-type': 'application/json',
        'content-encoding': 'gzip',
        'authorization': devAuthorization,
      });
      // The body is exactly step 10's encoding, gzipped.
      expect(
        request.json,
        jsonDecode(
          jsonEncode(
            otlpLogsRequest(
              [record],
              resource: resource,
              scopeName: sdkName,
              scopeVersion: sdkVersion,
            ),
          ),
        ),
      );
    },
  );

  test(
    'encode waits for a resource that arrives later, then uses it',
    () async {
      final late = OtlpLogExporter(
        url: collector.logsUrl,
        headers: const {},
        resource: Future.delayed(
          const Duration(milliseconds: 50),
          () => {'service.name': 'flutter-test', 'os.version': '26.1'},
        ),
      );

      final [body] = await late.encode([record]);
      final json = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
      final resource =
          ((json['resourceLogs'] as List).single as Map)['resource'];

      expect((resource as Map)['attributes'], [
        {
          'key': 'os.version',
          'value': {'stringValue': '26.1'},
        },
        {
          'key': 'service.name',
          'value': {'stringValue': 'flutter-test'},
        },
      ]);
    },
  );

  test('nothing to encode gives no request', () async {
    expect(await exporter().encode([]), isEmpty);
  });

  test(
    'a batch over maxRequestBytes is split in halves until each fits',
    () async {
      const max = 2000;
      final records = [for (var i = 0; i < 8; i++) sized(i, 300)];

      final bodies = await exporter(maxRequestBytes: max).encode(records);

      expect(bodies.length, greaterThan(1));
      for (final body in bodies) {
        expect(body.length, lessThanOrEqualTo(max));
      }
      // Every record is in exactly one body, in order.
      expect(bodies.expand(recordBodies), [for (final r in records) r.body]);
    },
  );

  test(
    'a record that alone is over maxRequestBytes is dropped and counted',
    () async {
      var tooLarge = 0;
      final bodies = await exporter(
        maxRequestBytes: 2000,
        onTooLarge: (n) => tooLarge += n,
      ).encode([sized(0, 100), sized(1, 5000), sized(2, 100)]);

      expect(tooLarge, 1);
      expect(bodies.expand(recordBodies), [
        sized(0, 100).body,
        sized(2, 100).body,
      ]);
    },
  );

  test('reads Retry-After from a retryable answer', () async {
    collector.answer = (request) async {
      request.response
        ..statusCode = 503
        ..headers.set('retry-after', '7');
      await request.response.close();
    };

    final result = await exporter().send(utf8.encode('{}'));

    expect(result.status, 503);
    expect(result.accepted, isFalse);
    expect(result.retryAfter, const Duration(seconds: 7));
  });

  test('counts records a 2xx partialSuccess rejected', () async {
    collector.answer = (request) async {
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.json
        ..write(
          '{"partialSuccess":{"rejectedLogRecords":"2","errorMessage":"x"}}',
        );
      await request.response.close();
    };

    final result = await exporter().send(utf8.encode('{}'));

    expect(result.accepted, isTrue);
    expect(result.rejected, 2);
  });

  test('a collector that never answers is aborted at the timeout', () async {
    collector.answer = (request) => Completer<void>().future;
    final watch = Stopwatch()..start();

    final result = await exporter(timeout: const Duration(milliseconds: 200))
        .send(utf8.encode('{}'));

    expect(result.status, 0);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a refused connection is status 0, not a throw', () async {
    final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    final refused = OtlpLogExporter(
      url: Uri.parse('http://127.0.0.1:$port/v1/logs'),
      headers: const {},
      resource: const {},
    );

    expect((await refused.send(utf8.encode('{}'))).status, 0);
  });

  test('after close, send is status 0, not a throw', () async {
    final e = exporter()..close();

    expect((await e.send(utf8.encode('{}'))).status, 0);
  });

  test('parseRetryAfter', () {
    final now = DateTime.utc(2026, 10, 21, 7, 27, 30);
    expect(parseRetryAfter('120'), const Duration(seconds: 120));
    expect(parseRetryAfter(' 1.5 '), const Duration(milliseconds: 1500));
    expect(parseRetryAfter('-3'), Duration.zero);
    expect(
      parseRetryAfter('Wed, 21 Oct 2026 07:28:00 GMT', now: now),
      const Duration(seconds: 30),
    );
    expect(
      parseRetryAfter('Wed, 21 Oct 2026 07:00:00 GMT', now: now),
      Duration.zero,
    );
    for (final v in [null, '', 'soon', 'Infinity', 'NaN']) {
      expect(parseRetryAfter(v), isNull, reason: '$v');
    }
  });

  test('partialRejected', () {
    expect(partialRejected(''), 0);
    expect(partialRejected('{"partialSuccess":{}}'), 0);
    expect(partialRejected('{"partialSuccess":{"rejectedSpans":3}}'), 3);
    expect(
      partialRejected('{"partial_success":{"rejected_log_records":"4"}}'),
      4,
    );
    expect(
      partialRejected('{"partialSuccess":{"rejectedLogRecords":"-1"}}'),
      0,
    );
    expect(partialRejected('{partial'), 0);
  });
}
