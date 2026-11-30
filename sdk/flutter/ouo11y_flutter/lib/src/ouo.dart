import 'dart:io' show Directory;

import 'package:flutter/widgets.dart';

import 'attributes.dart';
import 'lifecycle.dart';
import 'native.dart' as native;
import 'otlp_json.dart';
import 'session/ids.dart';
import 'telemetry/resource.dart';
import 'transport/log_batcher.dart';
import 'transport/otlp_log_exporter.dart';
import 'transport/outbox.dart';
import 'transport/outbox_files.dart';

/// Writes a debug diagnostic (spec ERR-8: only when `debug` is on, never a record payload or the
/// project token).
typedef _Diagnose = void Function(String message);

/// ouo Real User Monitoring: OpenTelemetry sessions and events for a Flutter app.
///
/// Every method is safe to call before [init] and never throws into the app (spec API-1,
/// ERR-1): an SDK failure is at most a debug diagnostic.
abstract final class Ouo {
  static _Rum? _rum;

  /// The directory the next [init] keeps its files in, instead of the one the native side
  /// gives; for tests, which have no native side.
  @visibleForTesting
  static String? storageDirectoryForTesting;

  /// Starts the SDK and its first session (`session.start`). Returns at once; nothing waits for
  /// the network or the disk (spec LIF-2). Starts Flutter's binding if the app has not yet
  /// (`WidgetsFlutterBinding.ensureInitialized`), so it can be called first thing in `main()`.
  ///
  /// [endpoint] is the collector's OTLP/HTTP base URL, for example `http://localhost:4318` (the
  /// Android emulator reaches the host at `http://10.0.2.2:4318`). [projectId] and
  /// [projectToken] are the project's credential (ADR-0007). [serviceVersion] is the app version.
  /// An invalid value leaves the SDK a no-op, and with [debug] a diagnostic says why (spec
  /// CFG-1). A second call is ignored (spec LIF-1).
  static void init({
    required String endpoint,
    required String projectId,
    required String projectToken,
    required String serviceName,
    required String serviceVersion,
    String environment = 'production',
    bool debug = false,
  }) {
    final _Diagnose diagnose = debug
        ? (message) => debugPrint('[ouo] $message')
        : (_) {};
    try {
      if (_rum != null) {
        diagnose('init: already started, this call is ignored');
        return;
      }
      final url = _logsUrl(endpoint);
      final problem = url == null
          ? '`endpoint` must be the collector OTLP/HTTP base URL, for example http://localhost:4318'
          : projectId.trim().isEmpty
          ? '`projectId` is required'
          : projectId.contains(':')
          ? '`projectId` must not contain ":" (it is the user name of the Basic credential)'
          : projectToken.trim().isEmpty
          ? '`projectToken` is required'
          : serviceName.trim().isEmpty
          ? '`serviceName` is required'
          : null;
      if (problem != null) {
        diagnose('init: $problem; the SDK stays off');
        return;
      }
      final exporter = OtlpLogExporter(
        url: url!,
        headers: {
          'Authorization': basicAuthorization(
            projectId.trim(),
            projectToken.trim(),
          ),
        },
        resource: _withDevice(
          buildResource(
            serviceName: serviceName.trim(),
            serviceVersion: serviceVersion,
            environment: environment,
          ),
        ),
        onTooLarge: (count) =>
            diagnose('$count records over the request size dropped'),
      );
      final rum = _rum = _Rum(
        exporter,
        _outboxFiles(storageDirectoryForTesting),
        serviceVersion,
        diagnose,
      )..start();
      // Send on the way to the background, retry on the way back (C11, LIF-11, LIF-12).
      WidgetsFlutterBinding.ensureInitialized().addObserver(rum.lifecycle);
    } catch (e) {
      diagnose('init failed: ${e.runtimeType}');
    }
  }

  /// Records a custom event named [name] on the current session, with `ouo.event.custom = true`
  /// (funnels count these as event steps). [body] defaults to [name].
  ///
  /// Names in the reserved prefixes `session.` and `ouo.` are dropped, for the event and for
  /// its [attributes] (spec API-3). Attribute values are strings, bools, ints and finite doubles;
  /// anything else is left out.
  static void recordEvent(
    String name, {
    Map<String, Object?>? attributes,
    String? body,
  }) {
    final rum = _rum;
    try {
      rum?.recordEvent(name, attributes, body);
    } catch (e) {
      rum?.diagnose('recordEvent failed: ${e.runtimeType}');
    }
  }

  /// The current session's id (32 lowercase hex characters), or null before [init].
  static String? getSessionId() {
    try {
      return _rum?.sessionId;
    } catch (_) {
      return null;
    }
  }

  /// Sends what is queued now rather than within the next second, and retries at once what
  /// waits for a retry. Completes when everything was sent or a request has to wait (offline, the
  /// collector busy), at the latest after 10 s; never throws (spec API-2: waiting is
  /// asynchronous).
  static Future<void> flush() async {
    try {
      final rum = _rum;
      if (rum == null) return;
      await rum.flush().timeout(_flushDeadline, onTimeout: () {});
    } catch (_) {
      // nothing to report to the app
    }
  }

  /// Back to the state before [init], for tests.
  @visibleForTesting
  static void resetForTesting() {
    final rum = _rum;
    _rum = null;
    if (rum == null) return;
    WidgetsBinding.instance.removeObserver(rum.lifecycle);
    rum.batcher.close();
    rum.outbox.stop();
    rum.exporter.close();
  }
}

/// How long [Ouo.flush] waits (`exportTimeoutMillis` of `@ouo11y/react-native`).
const _flushDeadline = Duration(seconds: 10);

/// The outbox's folder, `<storage directory>/otlp`; null when there is no storage directory
/// (the outbox then keeps requests in memory).
/// [base], completed with the native side's device attributes (which win: `iPadOS` over Dart's
/// `iOS`). `init` does not wait for them (spec LIF-2); the first batch does, at most
/// [outboxLoadTimeout], then goes without them.
Future<Map<String, Object>> _withDevice(Map<String, Object> base) async {
  final info = await native.deviceInfo().timeout(
    outboxLoadTimeout,
    onTimeout: () => null,
  );
  return {...base, ...deviceAttributes(info)};
}

Future<OutboxFiles?> _outboxFiles(String? override) async {
  final base = override ?? await native.storageDirectory();
  return base == null ? null : OutboxFiles(Directory('$base/otlp'));
}

/// `<endpoint>/v1/logs`, or null when [endpoint] is not an absolute http(s) URL.
Uri? _logsUrl(String endpoint) {
  final base = endpoint.trim().replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(base);
  if (uri == null ||
      !(uri.isScheme('http') || uri.isScheme('https')) ||
      uri.host.isEmpty) {
    return null;
  }
  return Uri.parse('$base/v1/logs');
}

/// The running SDK: one session. Events are batched, each batch is encoded into requests, and
/// the outbox writes them to disk and sends them, retrying what may succeed later.
class _Rum {
  _Rum(
    this.exporter,
    Future<OutboxFiles?> files,
    this.serviceVersion,
    this.diagnose,
  ) : sessionId = newSessionId() {
    batcher = LogBatcher(
      _export,
      onDropped: (count) =>
          diagnose('queue full: the $count oldest records dropped'),
    );
    outbox = Outbox(exporter.send, files: files, log: diagnose);
  }

  final OtlpLogExporter exporter;
  final String serviceVersion;
  final _Diagnose diagnose;
  final String sessionId;
  late final LogBatcher batcher;
  late final Outbox outbox;
  late final LifecycleFlush lifecycle = LifecycleFlush(
    flush: flush,
    retryNow: outbox.drain,
    log: diagnose,
  );

  /// What waits in the batcher becomes requests, then the outbox sends what it holds.
  Future<void> flush() async {
    await batcher.flush();
    await outbox.drain();
  }

  /// `session.start`, as `@ouo11y/react-native` writes it.
  void start() {
    final now = DateTime.now();
    diagnose('session started $sessionId');
    emit('session.start', {
      'ouo.session.started_at': now.millisecondsSinceEpoch,
      // Sampling comes with the session manager; until then every session is kept.
      'ouo.session.sample_rate': 1.0,
    }, time: now);
  }

  void recordEvent(
    String name,
    Map<String, Object?>? attributes,
    String? body,
  ) {
    if (name.isEmpty || isReservedName(name)) {
      diagnose('recordEvent: "$name" is empty or reserved, dropped');
      return;
    }
    emit(name, {
      ...appAttributes(
        attributes,
        onReserved: (key) =>
            diagnose('recordEvent: reserved attribute "$key" dropped'),
      ),
      'ouo.event.custom': true,
    }, body: body);
  }

  /// One event: a log record with `eventName` (Muninn reads it) and the `event.name` attribute
  /// (Loki's `event_name`, which `libs/ouo-go` reads), plus the session identifiers every record
  /// carries (docs/specs/mobile-sdk.md rule 2); the SDK's values win over the app's.
  void emit(
    String name,
    Map<String, Object> attributes, {
    String? body,
    DateTime? time,
    Severity severity = Severity.info,
  }) {
    final record = LogRecord(
      time: time ?? DateTime.now(),
      eventName: name,
      body: body ?? name,
      severity: severity,
      attributes: {
        ...attributes,
        'event.name': name,
        'session.id': sessionId,
        'ouo.platform': platform,
        'service.version': serviceVersion,
      },
    );
    diagnose('event $name');
    batcher.add(record);
  }

  /// One batch, encoded into requests and handed to the outbox. Done once queued: from then on
  /// the outbox owns the requests and their retries.
  Future<void> _export(List<LogRecord> batch) async {
    try {
      for (final body in await exporter.encode(batch)) {
        await outbox.put(body);
      }
    } catch (_) {
      // encode and put never throw; a failing diagnostic must not reach the app's zone
    }
  }
}
