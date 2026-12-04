import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/session/clock.dart';
import 'package:ouo11y_flutter/src/session/manager.dart';
import 'package:ouo11y_flutter/src/session/store.dart';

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

/// The session file in memory, through JSON as on disk. [unreadable] plays iOS before the first
/// unlock; [hold] keeps a load waiting until it completes.
class MemoryStore implements SessionStore {
  String? text;
  bool unreadable = false;
  Completer<void>? hold;
  int saves = 0;

  /// The saved session, as JSON.
  Map<String, Object?>? get session =>
      (jsonDecode(text!) as Map<String, Object?>)['session']
          as Map<String, Object?>?;

  @override
  Future<StoredSession> load() async {
    await hold?.future;
    if (unreadable) return const StoredUnreadable();
    final t = text;
    return t == null
        ? const StoredMissing()
        : StoredState(jsonDecode(t) as Map<String, Object?>);
  }

  @override
  Future<void> save(Map<String, Object?> state) async {
    saves++;
    text = jsonEncode(state);
  }
}

/// Lets the saves and loads in flight finish.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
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

  group('across launches', () {
    late MemoryStore store;
    setUp(() => store = MemoryStore());

    SessionManager launch({
      double sampleRate = 1,
      Duration readTimeout = const Duration(milliseconds: 1500),
    }) => SessionManager(
      onEvent: events.add,
      clock: clock,
      store: store,
      sampleRate: sampleRate,
      serviceVersion: '1.2.3',
      storeReadTimeout: readTimeout,
    );

    /// A run that starts, is used for [active], maybe goes to the background, and is killed:
    /// no session.end, nothing more saved.
    Future<SessionRecord> previousRun({
      Duration active = Duration.zero,
      bool background = false,
      double sampleRate = 1,
    }) async {
      final run = launch(sampleRate: sampleRate);
      await run.start();
      clock.advance(active);
      run.touch();
      if (background) run.onBackground();
      await settle();
      final rec = run.peek()!;
      run.dispose();
      events.clear();
      return rec;
    }

    test(
      'a first launch starts a session and saves it with its sampling decision',
      () async {
        final run = launch();
        await run.start();
        await settle();
        final rec = run.active()!;

        expect(names(), ['session.start']);
        expect(
          events.single.attributes,
          isNot(contains('session.previous_id')),
        );
        expect(store.session, {
          'id': rec.id,
          'startedAt': rec.startedAt,
          'lastActivity': rec.startedAt,
          'sampled': true,
          'serviceVersion': '1.2.3',
        });
        run.dispose();
      },
    );

    test('a launch never continues the previous session: it ends (terminated) at its last activity, before the new start', () async {
      final old = await previousRun(active: const Duration(seconds: 10));
      clock.advance(_min * 2);
      final run = launch();
      await run.start();
      final rec = run.active()!;

      expect(names(), ['session.end', 'session.start']);
      expect(events[0].attributes['session.id'], old.id);
      expect(events[0].attributes['ouo.session.end_reason'], 'terminated');
      expect(events[0].time, old.startedAt + 10 * 1000);
      expect(rec.id, isNot(old.id));
      expect(events[1].attributes['session.id'], rec.id);
      expect(events[1].attributes['session.previous_id'], old.id);
      expect(events[1].time, clock.now());
      run.dispose();
    });

    test('until the saved session is read, the new id exists and nothing is saved over the file', () async {
      final old = await previousRun();
      final savesBefore = store.saves;
      store.hold = Completer();
      final run = launch();
      final starting = run.start();
      final rec = run.peek();
      run.touch();
      await settle();

      expect(rec, isNotNull);
      expect(events, isEmpty, reason: 'session.start waits for the read');
      expect(store.saves, savesBefore);
      expect(store.session!['id'], old.id);

      store.hold!.complete();
      await starting;
      await settle();
      expect(names(), ['session.end', 'session.start']);
      expect(events.last.attributes['session.id'], rec!.id);
      expect(store.session!['id'], rec.id);
      run.dispose();
    });

    test('a previous session past the inactivity deadline ends with inactivity, at the deadline', () async {
      final old = await previousRun(active: _min * 5);
      clock.freeze(const Duration(hours: 2));
      final run = launch();
      await run.start();

      expect(events[0].attributes['ouo.session.end_reason'], 'inactivity');
      expect(events[0].time, old.startedAt + 35 * 60 * 1000);
      run.dispose();
    });

    test('a previous session left in the background past the timeout ends with background', () async {
      final old = await previousRun(active: _min, background: true);
      clock.freeze(const Duration(hours: 1));
      final run = launch();
      await run.start();

      expect(events[0].attributes['ouo.session.end_reason'], 'background');
      expect(events[0].time, old.startedAt + 16 * 60 * 1000);
      run.dispose();
    });

    test('a session the previous run ended is not ended again; the new one names it', () async {
      final run1 = launch();
      await run1.start();
      final old = run1.peek()!;
      clock.advance(_min * 40); // the timer ends it (inactivity), saved ended
      await settle();
      run1.dispose();
      expect(store.session!['endReason'], 'inactivity');
      events.clear();

      final run = launch();
      await run.start();
      expect(names(), ['session.start']);
      expect(events.single.attributes['session.previous_id'], old.id);
      run.dispose();
    });

    test(
      'the previous session keeps the sampling decision it was saved with',
      () async {
        final old = await previousRun(sampleRate: 0);
        final run = launch();
        await run.start();

        expect(run.sampledFor(old.id), isFalse);
        expect(run.active()!.sampled, isTrue);
        run.dispose();
      },
    );

    test('a background launch closes the previous session and starts none (LIF-13)', () async {
      final old = await previousRun();
      final run = launch();
      await run.start(foreground: false);
      await settle();

      expect(names(), ['session.end']);
      expect(run.active(), isNull);
      expect(store.session!['id'], old.id);
      expect(store.session!['endReason'], 'terminated');

      run.onForeground();
      expect(names(), ['session.end', 'session.start']);
      expect(events.last.attributes['session.previous_id'], old.id);
      run.dispose();
    });

    test('activity is saved at most once a second; a move to the background at once', () async {
      final run = launch();
      await run.start();
      await settle();
      expect(store.saves, 1);

      for (var i = 0; i < 5; i++) {
        clock.advance(const Duration(milliseconds: 150));
        run.touch();
      }
      await settle();
      expect(store.saves, 1, reason: 'all within a second of the last save');

      clock.advance(const Duration(milliseconds: 300));
      run.touch();
      await settle();
      expect(store.saves, 2);
      expect(store.session!['lastActivity'], clock.now());

      run.onBackground();
      await settle();
      expect(store.saves, 3);
      expect(store.session!['backgroundAt'], clock.now());
      run.dispose();
    });

    test('a saved value that is not a session is ignored', () async {
      store.text = jsonEncode({
        'session': {'id': 5, 'startedAt': 'yesterday'},
      });
      final run = launch();
      await run.start();

      expect(names(), ['session.start']);
      expect(events.single.attributes, isNot(contains('session.previous_id')));
      run.dispose();
    });

    test('an unreadable file is not written over; once it can be read, its session is ended', () async {
      final old = await previousRun(active: const Duration(seconds: 10));
      final savesBefore = store.saves;
      store.unreadable = true; // iOS before the first unlock
      final run = launch();
      await run.start();
      final rec = run.active()!;
      clock.advance(const Duration(seconds: 2));
      run.touch();
      await settle();

      expect(names(), ['session.start']);
      expect(store.saves, savesBefore);

      store.unreadable = false; // the first unlock
      clock.advance(const Duration(seconds: 2));
      run.touch();
      await settle();
      expect(names(), ['session.start', 'session.end']);
      expect(events.last.attributes['session.id'], old.id);
      expect(events.last.attributes['ouo.session.end_reason'], 'terminated');
      expect(store.session!['id'], rec.id);
      run.dispose();
    });

    test(
      'a read that never answers does not hold back session.start',
      () async {
        await previousRun();
        final savesBefore = store.saves;
        store.hold = Completer(); // never completed
        final run = launch(readTimeout: const Duration(milliseconds: 20));
        await run.start();
        await settle();

        expect(names(), ['session.start']);
        expect(store.saves, savesBefore, reason: 'treated as unreadable');
        run.dispose();
      },
    );

    test('a restart while the launch reads sends that session\'s start before its end', () async {
      store.hold = Completer();
      final run = launch();
      final starting = run.start();
      final first = run.peek()!;
      run.restart();
      store.hold!.complete();
      await starting;

      expect(names(), ['session.start', 'session.end', 'session.start']);
      expect(events[0].attributes['session.id'], first.id);
      expect(events[1].attributes['session.id'], first.id);
      expect(events[2].attributes['session.previous_id'], first.id);
      run.dispose();
    });

    test('start twice starts one session', () async {
      final run = launch();
      await Future.wait([run.start(), run.start()]);

      expect(names(), ['session.start']);
      run.dispose();
    });
  });
}
