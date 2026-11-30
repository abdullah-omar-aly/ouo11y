import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate, gzip;
import 'dart:math' show max;

import 'package:http/http.dart' as http;

import '../otlp_json.dart';
import '../version.dart';

/// A request is aborted after this long (`SEND_TIMEOUT_MS` of `@ouo11y/react-native`).
const sendTimeout = Duration(seconds: 15);

/// The `Authorization` value of the project credential (ADR-0007):
/// `Basic base64("<projectId>:<projectToken>")`.
String basicAuthorization(String projectId, String projectToken) =>
    'Basic ${base64.encode(utf8.encode('$projectId:$projectToken'))}';

/// The collector's answer to one request.
class SendResult {
  const SendResult(this.status, {this.retryAfter, this.rejected = 0});

  /// The HTTP status; 0 when there was no answer (network error, timeout, internal error).
  final int status;

  /// The answer's `Retry-After`, when it had one.
  final Duration? retryAfter;

  /// Records a 2xx answer's `partialSuccess` says were rejected.
  final int rejected;

  bool get accepted => status >= 200 && status < 300;

  @override
  String toString() =>
      'SendResult($status, retryAfter: $retryAfter, rejected: $rejected)';
}

/// Sends log records to the collector's `/v1/logs` as OTLP/HTTP JSON with
/// `content-encoding: gzip` (mobile SDK spec C11).
///
/// No method throws (spec ERR-1): a failure is a [SendResult] with status 0. This is one
/// request, no retry and no queue: batching, retries and the disk outbox (batch 3) call [send]
/// with the bodies they stored.
class OtlpLogExporter {
  OtlpLogExporter({
    required this.url,
    required Map<String, String> headers,
    required Map<String, Object?> resource,
    this.timeout = sendTimeout,
    http.Client? client,
  }) : _headers = {
         ...headers,
         'content-type': 'application/json',
         'content-encoding': 'gzip',
       },
       _resource = Map.unmodifiable(resource),
       _client = client ?? http.Client();

  /// `<endpoint>/v1/logs`.
  final Uri url;
  final Duration timeout;
  final Map<String, String> _headers;
  final Map<String, Object?> _resource;
  final http.Client _client;

  /// Sends [records] as one request; null when there is nothing to send (spec TRN-4: an empty
  /// request is never sent).
  Future<SendResult?> export(List<LogRecord> records) async {
    try {
      if (records.isEmpty) return null;
      final request = otlpLogsRequest(
        records,
        resource: _resource,
        scopeName: sdkName,
        scopeVersion: sdkVersion,
      );
      return await send(jsonEncode(request));
    } catch (_) {
      return const SendResult(0);
    }
  }

  /// Posts one OTLP/JSON [body], gzip-compressed. The request is aborted after [timeout], so a
  /// connection that never answers does not hold a socket.
  Future<SendResult> send(String body) async {
    final abort = Completer<void>();
    final timer = Timer(timeout, abort.complete);
    try {
      final request =
          http.AbortableRequest('POST', url, abortTrigger: abort.future)
            ..headers.addAll(_headers)
            ..bodyBytes = gzip.encode(utf8.encode(body));
      final response = await http.Response.fromStream(
        await _client.send(request),
      );
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      return SendResult(
        response.statusCode,
        retryAfter: parseRetryAfter(response.headers['retry-after']),
        // Only an accepted answer can carry `partialSuccess`.
        rejected: ok
            ? partialRejected(
                utf8.decode(response.bodyBytes, allowMalformed: true),
              )
            : 0,
      );
    } catch (_) {
      // No answer: refused, offline, aborted by the timeout, client closed.
      return const SendResult(0);
    } finally {
      timer.cancel();
    }
  }

  /// Releases the connection pool; [send] answers status 0 afterwards.
  void close() {
    try {
      _client.close();
    } catch (_) {
      // nothing to release
    }
  }
}

/// `Retry-After` in seconds or as an HTTP date, as a duration from [now]; null when absent or
/// unreadable. Never negative.
Duration? parseRetryAfter(String? value, {DateTime? now}) {
  if (value == null || value.trim().isEmpty) return null;
  final seconds = double.tryParse(value.trim());
  if (seconds != null) {
    return seconds.isFinite
        ? Duration(milliseconds: (max(0.0, seconds) * 1000).round())
        : null;
  }
  try {
    final wait = HttpDate.parse(value.trim()).difference(now ?? DateTime.now());
    return wait.isNegative ? Duration.zero : wait;
  } catch (_) {
    return null;
  }
}

/// Rejected records of an OTLP/HTTP JSON answer, `{"partialSuccess":{"rejectedLogRecords":"3"}}`
/// (or `rejectedSpans`; int64 as a string or a number); 0 for an empty body or anything else.
int partialRejected(String body) {
  if (body.isEmpty || body.length > 65536 || !body.contains('artial')) return 0;
  try {
    final parsed = jsonDecode(body);
    if (parsed is! Map) return 0;
    final p = parsed['partialSuccess'] ?? parsed['partial_success'];
    if (p is! Map) return 0;
    final raw =
        p['rejectedLogRecords'] ??
        p['rejectedSpans'] ??
        p['rejected_log_records'] ??
        p['rejected_spans'];
    final n = switch (raw) {
      int i => i,
      double d when d.isFinite => d.floor(),
      String s => int.tryParse(s),
      _ => null,
    };
    return n != null && n > 0 ? n : 0;
  } catch (_) {
    return 0;
  }
}
