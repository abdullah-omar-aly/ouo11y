import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/otlp_json.dart';

/// An app object whose `toString` throws: the encoder must never call it.
class _Hostile {
  @override
  String toString() => throw StateError('toString called');
}

void main() {
  group('otlpValue', () {
    test('primitives use the AnyValue fields', () {
      expect(otlpValue('a'), {'stringValue': 'a'});
      expect(otlpValue(true), {'boolValue': true});
      expect(otlpValue(1.5), {'doubleValue': 1.5});
    });

    test('ints are decimal strings, exact past 2^53', () {
      expect(otlpValue(9007199254740993), {'intValue': '9007199254740993'});
      expect(otlpValue(-1), {'intValue': '-1'});
    });

    test('non-finite doubles, null, lists, maps and objects are left out', () {
      final values = <Object?>[
        double.nan,
        double.infinity,
        double.negativeInfinity,
        null,
        [1],
        {'a': 1},
        _Hostile(),
      ];
      for (final (i, v) in values.indexed) {
        expect(otlpValue(v), isNull, reason: 'value #$i');
      }
    });
  });

  test('otlpAttributes sorts keys and leaves out what it cannot encode', () {
    expect(otlpAttributes({'b': 1, 'a': 'x', 'c': null, 'd': double.nan}), [
      {
        'key': 'a',
        'value': {'stringValue': 'x'},
      },
      {
        'key': 'b',
        'value': {'intValue': '1'},
      },
    ]);
  });

  test('otlpNanos', () {
    expect(
      otlpNanos(DateTime.fromMicrosecondsSinceEpoch(1700000000123456)),
      '1700000000123456000',
    );
    expect(otlpNanos(DateTime.fromMicrosecondsSinceEpoch(-5)), '0');
  });

  test('a logs request has the OTLP/JSON shape and survives jsonEncode', () {
    final t = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final body = otlpLogsRequest(
      [
        LogRecord(
          time: t,
          eventName: 'session.start',
          body: 'session.start',
          attributes: {'event.name': 'session.start', 'session.id': 'abc'},
        ),
        LogRecord(
          time: t,
          observedTime: t.add(const Duration(seconds: 1)),
          severity: Severity.warn,
          body: 'a log line',
        ),
      ],
      resource: {'service.name': 'flutter-example'},
      scopeName: 'ouo11y_flutter',
      scopeVersion: '0.0.1',
    );

    expect(jsonDecode(jsonEncode(body)), {
      'resourceLogs': [
        {
          'resource': {
            'attributes': [
              {
                'key': 'service.name',
                'value': {'stringValue': 'flutter-example'},
              },
            ],
          },
          'scopeLogs': [
            {
              'scope': {'name': 'ouo11y_flutter', 'version': '0.0.1'},
              'logRecords': [
                {
                  'timeUnixNano': '1700000000000000000',
                  'observedTimeUnixNano': '1700000000000000000',
                  'severityNumber': 9,
                  'severityText': 'INFO',
                  'body': {'stringValue': 'session.start'},
                  'attributes': [
                    {
                      'key': 'event.name',
                      'value': {'stringValue': 'session.start'},
                    },
                    {
                      'key': 'session.id',
                      'value': {'stringValue': 'abc'},
                    },
                  ],
                  'eventName': 'session.start',
                },
                // Not an event: no eventName field at all.
                {
                  'timeUnixNano': '1700000000000000000',
                  'observedTimeUnixNano': '1700000001000000000',
                  'severityNumber': 13,
                  'severityText': 'WARN',
                  'body': {'stringValue': 'a log line'},
                  'attributes': <Object>[],
                },
              ],
            },
          ],
        },
      ],
    });
  });
}
