import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One request as the fake collector received it.
class ReceivedRequest {
  ReceivedRequest(this.method, this.path, this.headers, this.body);

  final String method;
  final String path;

  /// `content-type`, `content-encoding` and `authorization`.
  final Map<String, String?> headers;

  /// The raw (gzip) body.
  final List<int> body;

  /// The body as OTLP/JSON.
  Map<String, Object?> get json =>
      jsonDecode(utf8.decode(gzip.decode(body))) as Map<String, Object?>;

  /// The `eventName` of each log record in the request, in order.
  List<Object?> get eventNames => [
    for (final rl in json['resourceLogs'] as List)
      for (final sl in (rl as Map)['scopeLogs'] as List)
        for (final record in (sl as Map)['logRecords'] as List)
          (record as Map)['eventName'],
  ];
}

/// One log record of an OTLP/JSON request, with its resource; attribute values decoded
/// (`intValue` to int, and so on).
class ReceivedLog {
  ReceivedLog(this.resource, this.record);

  final Map<String, Object?> resource;
  final Map<String, Object?> record;

  String? get eventName => record['eventName'] as String?;
  Map<String, Object?> get attributes =>
      decodeAttributes(record['attributes'] as List<Object?>);
}

Map<String, Object?> decodeAttributes(List<Object?> list) => {
  for (final kv in list.cast<Map<String, Object?>>())
    kv['key'] as String: switch (kv['value']) {
      {'stringValue': final String s} => s,
      {'intValue': final String i} => int.parse(i),
      {'doubleValue': final num d} => d.toDouble(),
      {'boolValue': final bool b} => b,
      final other => other,
    },
};

/// An in-process OTLP collector on a free loopback port. [answer] writes each response
/// (200 by default).
class FakeCollector {
  late final HttpServer _server;
  final requests = <ReceivedRequest>[];
  Future<void> Function(HttpRequest request) answer = (request) async {
    request.response.statusCode = 200;
    await request.response.close();
  };

  /// The OTLP/HTTP base URL, as an app passes it to `Ouo.init`.
  String get endpoint => 'http://127.0.0.1:${_server.port}';
  Uri get logsUrl => Uri.parse('$endpoint/v1/logs');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final body = await request.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      );
      requests.add(
        ReceivedRequest(request.method, request.uri.path, {
          for (final name in [
            'content-type',
            'content-encoding',
            'authorization',
          ])
            name: request.headers.value(name),
        }, body),
      );
      await answer(request);
    });
  }

  Future<void> stop() => _server.close(force: true);

  /// Every log record received so far.
  List<ReceivedLog> get logs => [
    for (final request in requests)
      for (final rl
          in (request.json['resourceLogs'] as List)
              .cast<Map<String, Object?>>())
        for (final sl in (rl['scopeLogs'] as List).cast<Map<String, Object?>>())
          for (final record
              in (sl['logRecords'] as List).cast<Map<String, Object?>>())
            ReceivedLog(
              decodeAttributes(
                (rl['resource'] as Map<String, Object?>)['attributes']
                    as List<Object?>,
              ),
              record,
            ),
  ];

  /// Waits until at least [count] log records arrived.
  Future<List<ReceivedLog>> waitForLogs(
    int count, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (logs.length < count) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('${logs.length} of $count log records arrived');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return logs;
  }
}
