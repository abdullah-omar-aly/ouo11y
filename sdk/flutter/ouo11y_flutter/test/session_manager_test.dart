import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/session/clock.dart';
import 'package:ouo11y_flutter/src/session/manager.dart';

/// A clock tests move by hand. [advance] fires the timers that fall due, in order, at their own
/// time; [freeze] moves the time without firing any, as iOS does to a suspended app.
class FakeClock implements SessionClock {
  FakeClock([this._now = 1700000000000]);

  int _now;
  final _timers = <_FakeTimer>[];

  @override
  int now() => _now;

  @override
  Timer timer(Duration delay, void Function() callback) {
    final t = _FakeTimer(_now + delay.inMilliseconds, callback);
    _timers.add(t);
    return t;
  }

  void advance(Duration d) {
    final target = _now + d.inMilliseconds;
    while (true) {
      final due = _timers.where((t) => t.isActive && t.at <= target).toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.at;
      t.fire();
    }
    _now = target;
  }

  void freeze(Duration d) => _now += d.inMilliseconds;
}

class _FakeTimer implements Timer {
  _FakeTimer(this.at, this._callback);

  final int at;
  final void Function() _callback;
  bool _active = true;

  void fire() {
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

const _min = Duration(minutes: 1);

void main() {
  late FakeClock clock;
  late List<SessionEvent> events;
  late SessionManager sessions;

  SessionManager manager({double sampleRate = 1}) => SessionManager(
    onEvent: events.add,
    clock: clock,
    sampleRate: sampleRate,
    serviceVersion: '1.2.3',
  );

  setUp(() {
    clock = FakeClock();
    events = [];
    sessions = manager();
  });
  tearDown(() => sessions.dispose());

  List<String> names() => [for (final e in events) e.name];
  Map<String, Object> last(String name) =>
      events.lastWhere((e) => e.name == name).attributes;

  test('start emits session.start with the id, start time and rate', () {
    sessions.start();
    final rec = sessions.active()!;

    expect(names(), ['session.start']);
    expect(events.single.time, clock.now());
    expect(events.single.attributes, {
      'session.id': rec.id,
      'ouo.session.started_at': clock.now(),
      'ouo.session.sample_rate': 1.0,
    });
    expect(rec.id, matches(RegExp(r'^[0-9a-f]{32}$')));
  });

  test('activity inside the timeouts keeps the session, with no event', () {
    sessions.start();
    final id = sessions.active()!.id;
    for (var i = 0; i < 6; i++) {
      clock.advance(_min * 20);
      sessions.touch();
    }

    expect(sessions.active()!.id, id);
    expect(names(), ['session.start']);
  });

  test('30 min without activity ends it (inactivity), stamped at the deadline; the next activity starts a linked session', () {
    sessions.start();
    final first = sessions.active()!;
    clock.advance(_min * 5);
    sessions.touch(); // last activity: start + 5 min
    clock.advance(_min * 40); // the timer fires at start + 35 min

    expect(names(), ['session.start', 'session.end']);
    expect(last('session.end'), {
      'session.id': first.id,
      'ouo.session.end_reason': 'inactivity',
      'ouo.session.duration_ms': 35 * 60 * 1000,
      'ouo.session.started_at': first.startedAt,
      'ouo.session.ended_at': first.startedAt + 35 * 60 * 1000,
      'service.version': '1.2.3',
    });
    expect(events.last.time, first.startedAt + 35 * 60 * 1000);
    // Telemetry alone starts nothing (SES-10).
    expect(sessions.active(), isNull);

    sessions.touch();
    expect(names(), ['session.start', 'session.end', 'session.start']);
    expect(last('session.start')['session.previous_id'], first.id);
    expect(sessions.active()!.previousId, first.id);
  });

  test(
    'at 4 h with the user present the next session starts at once (SES-9)',
    () {
      sessions.start();
      final first = sessions.active()!;
      for (var i = 0; i < 25; i++) {
        clock.advance(_min * 10);
        sessions.touch();
      }

      expect(names().take(3), [
        'session.start',
        'session.end',
        'session.start',
      ]);
      expect(events[1].attributes['ouo.session.end_reason'], 'max_duration');
      expect(events[1].time, first.startedAt + 4 * 60 * 60 * 1000);
      expect(events[2].attributes['session.previous_id'], first.id);
      expect(events[2].time, events[1].time, reason: 'no gap between them');
    },
  );

  test('a short background stay keeps the session', () {
    sessions.start();
    final id = sessions.active()!.id;
    sessions.onBackground();
    clock.advance(_min * 5);
    sessions.onForeground();

    expect(sessions.active()!.id, id);
    expect(names(), ['session.start']);
  });

  test('a background stay past the timeout ends it (background); back in front starts a linked one', () {
    sessions.start();
    final first = sessions.active()!;
    clock.advance(_min);
    sessions.onBackground(); // at start + 1 min
    clock.advance(_min * 20); // the timer fires at start + 16 min

    expect(names(), ['session.start', 'session.end']);
    expect(last('session.end')['ouo.session.end_reason'], 'background');
    expect(events.last.time, first.startedAt + 16 * 60 * 1000);

    sessions.onForeground();
    expect(names(), ['session.start', 'session.end', 'session.start']);
    expect(last('session.start')['session.previous_id'], first.id);
  });

  test('a frozen app (no timer ran) ends the session on return, stamped at the deadline', () {
    sessions.start();
    final first = sessions.active()!;
    sessions.onBackground();
    clock.freeze(
      const Duration(hours: 2),
    ); // iOS suspended the app: no timer fired
    expect(events, hasLength(1));

    sessions.onForeground();

    expect(names(), ['session.start', 'session.end', 'session.start']);
    expect(events[1].attributes['ouo.session.end_reason'], 'background');
    expect(events[1].time, first.startedAt + 15 * 60 * 1000);
    expect(events[2].attributes['session.previous_id'], first.id);
  });

  test(
    'the earliest deadline wins: inactivity before the background timeout',
    () {
      sessions.start();
      final first = sessions.active()!;
      clock.advance(_min * 20);
      sessions
          .onBackground(); // background deadline: +35 min; inactivity: +30 min
      clock.freeze(_min * 20);
      sessions.onForeground();

      expect(events[1].attributes['ouo.session.end_reason'], 'inactivity');
      expect(events[1].time, first.startedAt + 30 * 60 * 1000);
    },
  );

  test('restart ends the session (manual) and starts a linked one at once', () {
    sessions.start();
    final first = sessions.active()!;
    clock.advance(_min * 3);
    sessions.restart();

    expect(names(), ['session.start', 'session.end', 'session.start']);
    expect(events[1].attributes['ouo.session.end_reason'], 'manual');
    expect(events[1].attributes['ouo.session.duration_ms'], 3 * 60 * 1000);
    expect(events[2].attributes['session.previous_id'], first.id);
  });

  test('a session.end names the previous session of the one it ends', () {
    sessions.start();
    sessions.restart();
    final second = sessions.active()!;
    sessions.restart();

    expect(events[3].attributes['session.id'], second.id);
    expect(events[3].attributes['session.previous_id'], second.previousId);
  });

  test('shutdown ends the session (shutdown); nothing more happens', () {
    sessions.start();
    sessions.shutdown();
    clock.advance(const Duration(hours: 10));

    expect(names(), ['session.start', 'session.end']);
    expect(events[1].attributes['ouo.session.end_reason'], 'shutdown');
    expect(sessions.active(), isNull);
  });

  test('the sampling decision is made once per session and kept', () {
    final none = manager(sampleRate: 0)..start();
    final all = manager()..start();

    expect(none.active()!.sampled, isFalse);
    expect(all.active()!.sampled, isTrue);
    expect(none.sampledFor(none.active()!.id), isFalse);
    expect(none.sampledFor('unknown'), isNull);
    none.dispose();
    all.dispose();
  });

  test('dispose stops the timer: no event afterwards', () {
    sessions.start();
    sessions.dispose();
    clock.advance(const Duration(hours: 5));

    expect(names(), ['session.start']);
  });
}
