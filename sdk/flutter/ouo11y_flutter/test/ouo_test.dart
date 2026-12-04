import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/ouo11y_flutter.dart';
import 'package:ouo11y_flutter/src/attributes.dart';
import 'package:ouo11y_flutter/src/session/ids.dart';
import 'package:ouo11y_flutter/src/telemetry/resource.dart';
import 'package:ouo11y_flutter/src/version.dart';

import 'support/fake_collector.dart';

/// UUID v4 without dashes: 32 lowercase hex, version 4, RFC 4122 variant.
final _sessionId = RegExp(r'^[0-9a-f]{12}4[0-9a-f]{3}[89ab][0-9a-f]{15}$');

Future<void> _quiet() =>
    Future<void>.delayed(const Duration(milliseconds: 200));

/// A finger on the screen and off again, through Flutter's pointer handling.
void _tap() {
  GestureBinding.instance
    ..handlePointerEvent(const PointerDownEvent(position: Offset(5, 5)))
    ..handlePointerEvent(const PointerUpEvent(position: Offset(5, 5)));
}

/// The record's time, in nanoseconds.
int _time(ReceivedLog log) => int.parse(log.record['timeUnixNano']! as String);

void main() {
  late FakeCollector collector;
  late Directory storage;

  setUpAll(() {
    // Ouo.init observes the app's lifecycle through Flutter's binding. The test binding fakes
    // every HTTP answer with a 400; these tests talk to a real (fake) collector, so that is undone.
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
  });

  setUp(() async {
    collector = FakeCollector();
    await collector.start();
    // Tests have no native half: each gets its own storage directory.
    storage = await Directory.systemTemp.createTemp('ouo_test');
    Ouo.storageDirectoryForTesting = storage.path;
  });
  tearDown(() async {
    Ouo.resetForTesting();
    Ouo.storageDirectoryForTesting = null;
    await collector.stop();
    await storage.delete(recursive: true);
  });

  void init({
    String? endpoint,
    String projectId = 'demo',
    String projectToken = 'pt_dev_demo_0000000000000000',
    String serviceName = 'flutter-test',
    OuoSamplingOptions sampling = const OuoSamplingOptions(),
  }) => Ouo.init(
    endpoint: endpoint ?? '${collector.endpoint}/',
    projectId: projectId,
    projectToken: projectToken,
    serviceName: serviceName,
    serviceVersion: '1.2.3',
    environment: 'test',
    sampling: sampling,
  );

  test('before init every call is a no-op that does not throw', () async {
    expect(Ouo.getSessionId(), isNull);
    Ouo.recordEvent('button.tapped', attributes: {'a': 1});
    await Ouo.flush();
    await _quiet();
    expect(collector.requests, isEmpty);
  });

  test('init starts a session: session.start with the resource', () async {
    init();
    final id = Ouo.getSessionId();
    expect(id, matches(_sessionId));

    await Ouo.flush();
    final [start] = collector.logs;
    expect(collector.requests.single.path, '/v1/logs');
    expect(start.eventName, 'session.start');
    expect(start.record['body'], {'stringValue': 'session.start'});
    expect(start.record['severityNumber'], 9);
    expect(start.attributes, {
      'event.name': 'session.start',
      'session.id': id,
      'ouo.platform': 'mobile',
      'service.version': '1.2.3',
      'ouo.session.started_at': isA<int>(),
      'ouo.session.sample_rate': 1.0,
    });
    // No os.name: the tests run on the host, neither iOS nor Android.
    expect(start.resource, {
      'service.name': 'flutter-test',
      'service.version': '1.2.3',
      'deployment.environment.name': 'test',
      'ouo.platform': 'mobile',
      'ouo.sdk.name': 'ouo11y_flutter',
      'ouo.sdk.version': sdkVersion,
    });
  });

  test('recordEvent sends a custom event on the same session', () async {
    init();
    Ouo.recordEvent(
      'button.tapped',
      attributes: {
        'button': 'send',
        'count': 2,
        'ratio': 0.5,
        'ok': true,
        'nested': {'a': 1},
        'list': [1],
        'nan': double.nan,
        'none': null,
      },
      body: 'Tap send',
    );

    await Ouo.flush();
    final logs = collector.logs;
    final tap = logs.singleWhere((l) => l.eventName == 'button.tapped');
    expect(tap.record['body'], {'stringValue': 'Tap send'});
    expect(tap.attributes, {
      'button': 'send',
      'count': 2,
      'ratio': 0.5,
      'ok': true,
      'ouo.event.custom': true,
      'event.name': 'button.tapped',
      'session.id': Ouo.getSessionId(),
      'ouo.platform': 'mobile',
      'service.version': '1.2.3',
    });
  });

  test('reserved names are dropped; the SDK values win', () async {
    init();
    Ouo.recordEvent('session.fake');
    Ouo.recordEvent('ouo.fake');
    Ouo.recordEvent('');
    Ouo.recordEvent(
      'checkout',
      attributes: {
        'session.id': 'spoofed',
        'ouo.event.custom': false,
        'ouo.exception.fingerprint': 'fp',
        'event.name': 'spoofed',
        'service.version': '9',
      },
    );

    await Ouo.flush();
    final logs = collector.logs;
    expect(
      logs.map((l) => l.eventName),
      unorderedEquals(['session.start', 'checkout']),
    );
    final checkout = logs.singleWhere((l) => l.eventName == 'checkout');
    expect(checkout.attributes, {
      'ouo.exception.fingerprint': 'fp',
      'ouo.event.custom': true,
      'event.name': 'checkout',
      'session.id': Ouo.getSessionId(),
      'ouo.platform': 'mobile',
      'service.version': '1.2.3',
    });
  });

  test(
    'an invalid configuration leaves the SDK off, without throwing',
    () async {
      final invalid = <void Function()>[
        () => init(endpoint: ''),
        () => init(endpoint: 'localhost:4318'),
        () => init(endpoint: 'ftp://collector'),
        () => init(projectId: ''),
        () => init(projectId: 'a:b'),
        () => init(projectToken: ' '),
        () => init(serviceName: ''),
      ];
      for (final (i, call) in invalid.indexed) {
        call();
        expect(Ouo.getSessionId(), isNull, reason: 'config #$i');
      }
      await _quiet();
      expect(collector.requests, isEmpty);
    },
  );

  test('a second init is ignored', () async {
    init();
    final first = Ouo.getSessionId();
    init(serviceName: 'other');

    expect(Ouo.getSessionId(), first);
    await Ouo.flush();
    expect(collector.logs, hasLength(1));
  });

  test('a collector that is down costs the app nothing', () async {
    final port = collector.logsUrl.port;
    await collector.stop();
    init(endpoint: 'http://127.0.0.1:$port');
    Ouo.recordEvent('offline.tap');
    await Ouo.flush();
    expect(Ouo.getSessionId(), matches(_sessionId));
  });

  test('C11.3: a 500 is sent once, a 503 again until accepted, a later event arrives', () async {
    var requests = 0;
    collector.answer = (request) async {
      request.response.statusCode = switch (++requests) {
        1 => 500,
        2 => 503,
        _ => 200,
      };
      await request.response.close();
    };

    init();
    await Ouo.flush(); // session.start: 500, final, dropped
    Ouo.recordEvent('second');
    await Ouo.flush(); // second: 503, kept and retried
    Ouo.recordEvent('third');
    await Ouo.flush(); // the retry of second is accepted, then third

    expect(collector.requests.map((r) => r.eventNames), [
      ['session.start'],
      ['second'],
      ['second'],
      ['third'],
    ]);
  });

  test(
    'C11.1: what a run could not send, the next run sends after a relaunch',
    () async {
      // Run 1: the collector is down. The events wait on disk; then the app is killed.
      final port = collector.logsUrl.port;
      await collector.stop();
      init(endpoint: 'http://127.0.0.1:$port');
      final firstSession = Ouo.getSessionId();
      Ouo.recordEvent('offline.tap');
      await Ouo.flush();
      Ouo.resetForTesting();
      expect(
        storage.listSync(recursive: true).whereType<File>(),
        isNotEmpty,
        reason: 'the request is on disk',
      );

      // Run 2: the collector is back; the same storage directory.
      collector = FakeCollector();
      await collector.start();
      init();
      await Ouo.flush();

      final logs = collector.logs;
      // Run 1's request (its session.start and the tap, in either order), then run 2 ends it.
      final firstRun = logs
          .where((l) => l.attributes['session.id'] == firstSession)
          .map((l) => l.eventName)
          .toList();
      expect(firstRun, hasLength(3));
      expect(
        firstRun.take(2),
        unorderedEquals(['session.start', 'offline.tap']),
      );
      expect(firstRun.last, 'session.end');
      final [newStart] = logs
          .where((l) => l.attributes['session.id'] == Ouo.getSessionId())
          .toList();
      expect(newStart.eventName, 'session.start');
      expect(newStart.attributes['session.previous_id'], firstSession);
    },
  );

  test('leaving the foreground sends what waits at once, not after the batch delay', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    init();
    Ouo.recordEvent('before.background');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    // The batch would leave after 1 s; going to the background sends it now.
    final logs = await collector.waitForLogs(
      2,
      timeout: const Duration(milliseconds: 800),
    );
    expect(
      logs.map((l) => l.eventName),
      unorderedEquals(['session.start', 'before.background']),
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test('events leave together, within a second, without flush', () async {
    init();
    Ouo.recordEvent('first');
    Ouo.recordEvent('second');

    final logs = await collector.waitForLogs(3);
    expect(collector.requests, hasLength(1));
    // session.start is queued once the launch has read the saved session, after events recorded
    // right after init; it keeps the time the session started, so it sorts first.
    expect(
      logs.map((l) => l.eventName),
      unorderedEquals(['session.start', 'first', 'second']),
    );
    final start = logs.singleWhere((l) => l.eventName == 'session.start');
    expect(logs.map(_time), everyElement(greaterThanOrEqualTo(_time(start))));
  });

  test('the session is kept in <storage>/session.json', () async {
    init();
    await Ouo.flush();

    final saved = jsonDecode(
      File('${storage.path}/session.json').readAsStringSync(),
    ) as Map<String, Object?>;
    expect((saved['session']! as Map)['id'], Ouo.getSessionId());
  });

  test(
    'a relaunch ends the previous session (terminated); the new one names it',
    () async {
      init();
      await Ouo.flush();
      final first = Ouo.getSessionId();
      Ouo.resetForTesting(); // the app is killed: no session.end
      init();
      final second = Ouo.getSessionId();
      await Ouo.flush();

      final logs = collector.logs;
      expect(logs.map((l) => l.eventName), [
        'session.start',
        'session.end',
        'session.start',
      ]);
      expect(logs[1].attributes, containsPair('session.id', first));
      expect(
        logs[1].attributes,
        containsPair('ouo.session.end_reason', 'terminated'),
      );
      expect(logs[2].attributes, containsPair('session.id', second));
      expect(logs[2].attributes, containsPair('session.previous_id', first));
    },
  );

  test('restartSession ends the session (manual); every record of the next names it', () async {
    init();
    await Ouo.flush();
    final first = Ouo.getSessionId();
    Ouo.restartSession();
    final second = Ouo.getSessionId();
    Ouo.recordEvent('after');
    await Ouo.flush();

    expect(second, allOf(matches(_sessionId), isNot(first)));
    final logs = collector.logs;
    expect(logs.map((l) => l.eventName), [
      'session.start',
      'session.end',
      'session.start',
      'after',
    ]);
    expect(logs[1].attributes, containsPair('session.id', first));
    expect(
      logs[1].attributes,
      containsPair('ouo.session.end_reason', 'manual'),
    );
    for (final log in logs.skip(2)) {
      expect(log.attributes, containsPair('session.id', second));
      expect(log.attributes, containsPair('session.previous_id', first));
    }
  });

  test(
    'with debug, init says whether the launch is in the foreground and why',
    () async {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => lines.add(message ?? '');
      addTearDown(() => debugPrint = original);
      final binding = TestWidgetsFlutterBinding.instance;
      void start() => Ouo.init(
        endpoint: collector.endpoint,
        projectId: 'demo',
        projectToken: 'pt_dev_demo_0000000000000000',
        serviceName: 'flutter-test',
        serviceVersion: '1.2.3',
        debug: true,
      );

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      start();
      Ouo.resetForTesting();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      start();

      expect(lines.where((l) => l.startsWith('[ouo] init:')), [
        '[ouo] init: foreground (lifecycle resumed)',
        '[ouo] init: background launch, no session until the app opens (lifecycle paused)',
      ]);
    },
  );

  test('a session outside the sample sends nothing', () async {
    init(sampling: const OuoSamplingOptions(sessionRate: 0));
    expect(Ouo.getSessionId(), matches(_sessionId), reason: 'it exists');
    Ouo.recordEvent('not.sent');
    await Ouo.flush();
    await _quiet();

    expect(collector.requests, isEmpty);
  });

  test('a launch in the background starts no session; events are dropped until a touch starts one (LIF-13, SES-10)', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    init();
    await Ouo.flush();
    expect(Ouo.getSessionId(), isNull);
    Ouo.recordEvent('in.background');

    _tap();
    final id = Ouo.getSessionId();
    Ouo.recordEvent('after.touch');
    await Ouo.flush();

    expect(id, matches(_sessionId));
    final logs = collector.logs;
    expect(logs.map((l) => l.eventName), ['session.start', 'after.touch']);
    expect(logs.map((l) => l.attributes['session.id']), everyElement(id));
  });

  test('newSessionId is a UUID v4 in hex, unique', () {
    final ids = {for (var i = 0; i < 1000; i++) newSessionId(Random(i))};
    expect(ids, hasLength(1000));
    expect(ids, everyElement(matches(_sessionId)));
    expect(newSessionId(), matches(_sessionId));
  });

  test('isReservedName', () {
    expect(isReservedName('session.id'), isTrue);
    expect(isReservedName('ouo.anything'), isTrue);
    expect(isReservedName('ouo.exception.fingerprint'), isFalse);
    expect(isReservedName('sessions'), isFalse);
    expect(isReservedName('button.tapped'), isFalse);
  });

  test(
    'deviceAttributes maps the native device info, leaving out the unknown',
    () {
      expect(
        deviceAttributes({
          'osName': 'iPadOS',
          'osVersion': '26.1',
          'model': 'iPad14,1',
          'manufacturer': 'Apple',
          'simulator': true,
        }),
        {
          'os.name': 'iPadOS',
          'os.version': '26.1',
          'device.model.identifier': 'iPad14,1',
          'device.manufacturer': 'Apple',
          'ouo.device.simulator': true,
        },
      );
      // A real device: no simulator flag; empty and wrong-typed values are left out.
      expect(
        deviceAttributes({
          'osName': 'Android',
          'osVersion': '',
          'model': 42,
          'simulator': false,
        }),
        {'os.name': 'Android'},
      );
      expect(deviceAttributes(null), isEmpty);
    },
  );

  test('osName', () {
    expect(osName('ios'), 'iOS');
    expect(osName('android'), 'Android');
    expect(osName('macos'), isNull);
  });
}
