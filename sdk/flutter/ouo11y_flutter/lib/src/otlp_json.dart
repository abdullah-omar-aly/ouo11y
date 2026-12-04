/// OTLP/HTTP JSON, encoded by hand (no OpenTelemetry Dart SDK), as the native iOS SDK does
/// (`sdk/ios/Sources/OuoSDK/OTLP.swift`, ADR-0016).
///
/// opentelemetry-proto's JSON mapping: lowerCamelCase field names, 64-bit integers and
/// nanosecond times as decimal strings, enums as numbers, trace and span ids as lowercase hex.
library;

/// OTel log severities (log data model). Events are [info] unless their spec says otherwise
/// (docs/specs/mobile-sdk.md, rule 4).
enum Severity {
  trace(1, 'TRACE'),
  debug(5, 'DEBUG'),
  info(9, 'INFO'),
  warn(13, 'WARN'),
  error(17, 'ERROR'),
  fatal(21, 'FATAL');

  const Severity(this.number, this.text);

  final int number;
  final String text;
}

/// One log record. It is an event when [eventName] is set (mobile SDK spec rule 1, spec REL-7).
class LogRecord {
  const LogRecord({
    required this.time,
    required this.body,
    this.eventName,
    this.severity = Severity.info,
    this.attributes = const {},
    this.observedTime,
    this.traceId,
    this.spanId,
  });

  /// When it happened (spec REC-4).
  final DateTime time;

  /// When the SDK recorded it; [time] when not set.
  final DateTime? observedTime;

  final String? eventName;
  final Severity severity;
  final String body;
  final Map<String, Object?> attributes;

  /// 32 lowercase hex characters.
  final String? traceId;

  /// 16 lowercase hex characters.
  final String? spanId;
}

/// [value] as an OTLP `AnyValue`, or null when it is not a string, bool, int or finite double.
///
/// Null, lists, maps, NaN and infinities are left out, as `@ouo11y/react-native` leaves them out
/// of attributes (`primitiveAttributes`): JSON has no NaN, and `toString()` on an app object could
/// throw or leak what the object holds.
Map<String, Object>? otlpValue(Object? value) => switch (value) {
  String s => {'stringValue': s},
  bool b => {'boolValue': b},
  // int64 is a decimal string in the JSON mapping, so values past 2^53 stay exact.
  int i => {'intValue': i.toString()},
  double d when d.isFinite => {'doubleValue': d},
  _ => null,
};

/// [attributes] as an OTLP `KeyValue` list, sorted by key so the same record gives the same
/// body; values [otlpValue] cannot encode are left out.
List<Map<String, Object>> otlpAttributes(Map<String, Object?> attributes) {
  final keys = attributes.keys.toList()..sort();
  return [
    for (final key in keys)
      if (otlpValue(attributes[key]) case final value?)
        {'key': key, 'value': value},
  ];
}

/// [time] as OTLP's `fixed64` nanoseconds since the epoch, a decimal string ("0" before 1970).
String otlpNanos(DateTime time) {
  final micros = time.microsecondsSinceEpoch;
  return micros > 0 ? '${micros * 1000}' : '0';
}

/// One `LogRecord` message.
Map<String, Object> otlpLogRecord(LogRecord record) => {
  'timeUnixNano': otlpNanos(record.time),
  'observedTimeUnixNano': otlpNanos(record.observedTime ?? record.time),
  'severityNumber': record.severity.number,
  'severityText': record.severity.text,
  'body': {'stringValue': record.body},
  'attributes': otlpAttributes(record.attributes),
  if (record.eventName case final name? when name.isNotEmpty) 'eventName': name,
  'traceId': ?record.traceId,
  'spanId': ?record.spanId,
};

/// The body of `POST /v1/logs` (`ExportLogsServiceRequest`): one resource, one scope.
Map<String, Object> otlpLogsRequest(
  List<LogRecord> records, {
  required Map<String, Object?> resource,
  required String scopeName,
  required String scopeVersion,
}) => {
  'resourceLogs': [
    {
      'resource': {'attributes': otlpAttributes(resource)},
      'scopeLogs': [
        {
          'scope': {'name': scopeName, 'version': scopeVersion},
          'logRecords': [for (final r in records) otlpLogRecord(r)],
        },
      ],
    },
  ],
};
