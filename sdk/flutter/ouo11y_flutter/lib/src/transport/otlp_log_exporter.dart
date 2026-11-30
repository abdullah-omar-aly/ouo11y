import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate, gzip;
import 'dart:isolate';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../otlp_json.dart';
import '../version.dart';

/// A request is aborted after this long (`SEND_TIMEOUT_MS` of `@ouo11y/react-native`).
const sendTimeout = Duration(seconds: 15);

/// The largest request body before gzip (`DEFAULT_MAX_REQUEST_BYTES` of `@ouo11y/react-native`).
const defaultMaxRequestBytes = 1024 * 1024;

/// [records] as OTLP/JSON request bodies (UTF-8) of at most [maxBytes] each, as
/// `@ouo11y/react-native` cuts them (`OutboxExporter.requests`): a batch over the limit is split
/// in halves until each part fits; a record that alone is over it is left out and counted in
/// `tooLarge`.
({List<Uint8List> bodies, int tooLarge}) encodeLogRequests(
  List<LogRecord> records, {
  required Map<String, Object?> resource,
  int maxBytes = defaultMaxRequestBytes,
}) {
  final bodies = <Uint8List>[];
  var tooLarge = 0;
  void cut(List<LogRecord> items) {
    if (items.isEmpty) return;
    final body = utf8.encode(
      jsonEncode(
        otlpLogsRequest(
          items,
          resource: resource,
          scopeName: sdkName,
          scopeVersion: sdkVersion,
        ),
      ),
    );
    if (body.length <= maxBytes) {
      bodies.add(body);
    } else if (items.length == 1) {
      tooLarge++;
    } else {
      final half = (items.length + 1) ~/ 2;
      cut(items.sublist(0, half));
      cut(items.sublist(half));
    }
  }

  cut(records);
  return (bodies: bodies, tooLarge: tooLarge);
}

// Top-level, so each closure sent to the isolate captures only its arguments (an instance
// method's closure could drag `this`, and its HTTP client, along).
Future<({List<Uint8List> bodies, int tooLarge})> _encodeInBackground(
  List<LogRecord> records,
  Map<String, Object?> resource,
  int maxBytes,
) => Isolate.run(
  () => encodeLogRequests(records, resource: resource, maxBytes: maxBytes),
);

Future<List<int>> _gzipInBackground(List<int> body) =>
    Isolate.run(() => gzip.encode(body));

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

/// Encodes log records as OTLP/HTTP JSON request bodies and sends them to the collector's
/// `/v1/logs` with `content-encoding: gzip` (mobile SDK spec C11). The outbox sits between the
/// two: it keeps each body until the collector answers it finally, and retries.
///
/// No method throws (spec ERR-1): a failure is a [SendResult] with status 0. JSON encoding and
/// gzip run in background isolates, so a full batch does not cost the UI thread a frame.
class OtlpLogExporter {
  OtlpLogExporter({
    required this.url,
    required Map<String, String> headers,
    required this.resource,
    this.timeout = sendTimeout,
    this.maxRequestBytes = defaultMaxRequestBytes,
    this.onTooLarge,
    http.Client? client,
  }) : _headers = {
         ...headers,
         'content-type': 'application/json',
         'content-encoding': 'gzip',
       },
       _client = client ?? http.Client();

  /// `<endpoint>/v1/logs`.
  final Uri url;
  final Duration timeout;

  /// The largest request body, measured before gzip (spec TRN-4).
  final int maxRequestBytes;

  /// Told how many records were dropped because each alone is over [maxRequestBytes].
  final void Function(int count)? onTooLarge;

  final Map<String, String> _headers;

  /// The resource, possibly still on its way: the device attributes come from the native side
  /// after `init` returned (spec LIF-2), and a batch waits for them when it is encoded.
  final FutureOr<Map<String, Object?>> resource;
  final http.Client _client;

  /// [records] as request bodies of at most [maxRequestBytes]; none when there is nothing to
  /// send (spec TRN-4: an empty request is never sent) or when encoding failed.
  Future<List<Uint8List>> encode(List<LogRecord> records) async {
    try {
      if (records.isEmpty) return const [];
      final encoded = await _encodeInBackground(
        records,
        await resource,
        maxRequestBytes,
      );
      if (encoded.tooLarge > 0) onTooLarge?.call(encoded.tooLarge);
      return encoded.bodies;
    } catch (_) {
      return const [];
    }
  }

  /// Posts one OTLP/JSON [body] (UTF-8), gzip-compressed. The request is aborted after
  /// [timeout], so a connection that never answers does not hold a socket.
  Future<SendResult> send(List<int> body) async {
    Timer? timer;
    try {
      final gzipped = await _gzipInBackground(body);
      final abort = Completer<void>();
      timer = Timer(timeout, abort.complete);
      final request =
          http.AbortableRequest('POST', url, abortTrigger: abort.future)
            ..headers.addAll(_headers)
            ..bodyBytes = gzipped;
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
      timer?.cancel();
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
