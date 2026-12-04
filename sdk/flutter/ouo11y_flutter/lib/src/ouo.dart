import 'dart:async';

import 'package:flutter/foundation.dart';

import 'attributes.dart';
import 'otlp_json.dart';
import 'session/ids.dart';
import 'telemetry/resource.dart';
import 'transport/otlp_log_exporter.dart';

/// Writes a debug diagnostic (spec ERR-8: only when `debug` is on, never a record payload or the
/// project token).
typedef _Diagnose = void Function(String message);

/// ouo Real User Monitoring: OpenTelemetry sessions and events for a Flutter app.
///
/// Every method is safe to call before [init] and never throws into the app (spec API-1,
/// ERR-1): an SDK failure is at most a debug diagnostic.
abstract final class Ouo {
  static _Rum? _rum;

  /// Starts the SDK and its first session (`session.start`). Returns at once; nothing waits for
  /// the network (spec LIF-2).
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
        resource: buildResource(
          serviceName: serviceName.trim(),
          serviceVersion: serviceVersion,
          environment: environment,
        ),
      );
      _rum = _Rum(exporter, serviceVersion, diagnose)..start();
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

  /// Back to the state before [init], for tests.
  @visibleForTesting
  static void resetForTesting() {
    final rum = _rum;
    _rum = null;
    rum?.exporter.close();
  }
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

/// The running SDK: one session, sending each event as it is emitted.
class _Rum {
  _Rum(this.exporter, this.serviceVersion, this.diagnose)
    : sessionId = newSessionId();

  final OtlpLogExporter exporter;
  final String serviceVersion;
  final _Diagnose diagnose;
  final String sessionId;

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
    unawaited(_send(record));
  }

  /// One request per event for now; batching, retries and the disk outbox come next.
  Future<void> _send(LogRecord record) async {
    try {
      final result = await exporter.export([record]);
      if (result != null && (!result.accepted || result.rejected > 0)) {
        diagnose('export of ${record.eventName}: $result');
      }
    } catch (_) {
      // export never throws; a failing diagnostic must not reach the app's zone
    }
  }
}
