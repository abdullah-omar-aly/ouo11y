import 'dart:async';
import 'dart:math' show max, min;

import '../sampling.dart';
import 'clock.dart';
import 'ids.dart';
import 'store.dart';

/// Why a session ended (`ouo.session.end_reason`, docs/specs/session-lifecycle.md).
enum EndReason {
  inactivity('inactivity'),
  maxDuration('max_duration'),
  background('background'),
  crash('crash'),
  terminated('terminated'),
  manual('manual'),
  shutdown('shutdown');

  const EndReason(this.wire);

  /// The value sent in `ouo.session.end_reason`.
  final String wire;

  /// The reason a saved [wire] value names; null for anything else.
  static EndReason? fromWire(Object? wire) {
    for (final reason in values) {
      if (reason.wire == wire) return reason;
    }
    return null;
  }
}

/// One session. Times are epoch milliseconds.
class SessionRecord {
  SessionRecord({
    required this.id,
    required this.startedAt,
    required this.sampled,
    this.previousId,
    this.serviceVersion,
  }) : lastActivity = startedAt;

  final String id;
  final int startedAt;

  /// The sampling decision, made once when the session started (spec SMP-1).
  final bool sampled;

  /// The session this one replaced (`session.previous_id`). On a cold start it is set once the
  /// previous run's session has been read.
  String? previousId;

  /// The app version the session ran on, copied onto its `session.end`.
  final String? serviceVersion;

  int lastActivity;

  /// Set while the app is in the background; cleared on return.
  int? backgroundAt;

  int? endedAt;
  EndReason? endReason;

  /// The saved form, with the field names of `@ouo11y/react-native` and `sdk/ios`.
  Map<String, Object?> toJson() => {
    'id': id,
    'startedAt': startedAt,
    'lastActivity': lastActivity,
    'sampled': sampled,
    'serviceVersion': ?serviceVersion,
    'previousId': ?previousId,
    'backgroundAt': ?backgroundAt,
    'endedAt': ?endedAt,
    'endReason': ?endReason?.wire,
  };

  /// A saved session; null when [json] is not one. [sampledById] decides for a record saved
  /// without its sampling decision.
  static SessionRecord? fromJson(
    Object? json,
    bool Function(String id) sampledById,
  ) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'];
    final startedAt = _int(json['startedAt']);
    if (id is! String || id.isEmpty || startedAt == null) return null;
    final saved = json['sampled'];
    return SessionRecord(
        id: id,
        startedAt: startedAt,
        sampled: saved is bool ? saved : sampledById(id),
        previousId: _string(json['previousId']),
        serviceVersion: _string(json['serviceVersion']),
      )
      ..lastActivity = _int(json['lastActivity']) ?? startedAt
      ..backgroundAt = _int(json['backgroundAt'])
      ..endedAt = _int(json['endedAt'])
      ..endReason = EndReason.fromWire(json['endReason']);
  }
}

String? _string(Object? value) => value is String ? value : null;
int? _int(Object? value) => value is num ? value.toInt() : null;

/// A `session.start` or `session.end`, for the caller to turn into a log record.
class SessionEvent {
  const SessionEvent(this.name, this.attributes, this.time);

  /// `session.start` or `session.end`.
  final String name;
  final Map<String, Object> attributes;

  /// Epoch milliseconds the record is stamped with: when the session started or really ended.
  final int time;
}

/// The session state machine for mobile (docs/specs/session-lifecycle.md; the rules of
/// `@ouo11y/react-native` `session/manager.ts` and `sdk/ios` `SessionManager.swift`). Time comes
/// from [SessionClock]; the session is saved in [store] so the next launch can close it.
///
/// - A session ends at the earliest of: no activity for [inactivityTimeout], an age of
///   [maxDuration], and, while the app is in the background, a stay of [backgroundTimeout].
///   Its `session.end` is stamped when it really ended (last activity plus the timeout, and so
///   on), not when the SDK noticed.
/// - Telemetry never starts a session (spec SES-10): [active] only reads. Activity ([touch],
///   [onForeground]) starts the next one, which names the ended one in `session.previous_id`.
///   The one exception is the maximum duration with the app in the foreground: the user is there,
///   so the next session starts at once (spec SES-9).
/// - One timer at the earliest deadline ends an expired session even when nothing else happens.
/// - A launch never continues the previous run's session (mobile start rule 1): see [start].
class SessionManager {
  SessionManager({
    required this.onEvent,
    this.clock = const SystemClock(),
    this.store,
    this.inactivityTimeout = const Duration(minutes: 30),
    this.maxDuration = const Duration(hours: 4),
    this.backgroundTimeout = const Duration(minutes: 15),
    this.sampleRate = 1,
    this.serviceVersion,
    this.storeReadTimeout = const Duration(milliseconds: 1500),
    this.log,
  });

  /// Activity is saved at most once a second (docs/specs/session-lifecycle.md, activity rules).
  static const persistThrottle = Duration(seconds: 1);

  /// Receives `session.start` and `session.end`.
  final void Function(SessionEvent event) onEvent;

  final SessionClock clock;

  /// Where the session is kept across launches; null keeps it in memory only.
  final SessionStore? store;

  final Duration inactivityTimeout;
  final Duration maxDuration;
  final Duration backgroundTimeout;

  /// `sampling.sessionRate`, 0 to 1, decided per session at its start.
  final double sampleRate;

  final String? serviceVersion;

  /// How long a launch waits for the saved session before it goes on without it.
  final Duration storeReadTimeout;

  /// Debug diagnostics.
  final void Function(String message)? log;

  SessionRecord? _current;
  SessionRecord? _lastEnded;
  Timer? _timer;
  Future<void>? _started;

  /// From the launch until the saved session has been read. Nothing is saved meanwhile: a save
  /// would replace the previous run's session before the launch has read it.
  bool _loading = false;

  /// The launch's session while its `session.start` waits for the read.
  SessionRecord? _pendingStart;

  /// The file could not be read at launch: nothing is saved over it until it can be.
  bool _storeUnreadable = false;
  Future<bool>? _adopting;
  int? _lastPersist;

  /// The last session that ended, if any.
  SessionRecord? get lastEnded => _lastEnded;

  /// The current session without side effects (null when it ended and was not replaced).
  SessionRecord? peek() => _current;

  /// The launch (mobile start rule 1). The previous run's session, read from [store], ends if
  /// that run did not end it: with the deadline it passed, otherwise `terminated` at its last
  /// activity. A new session starts and names it in `session.previous_id`. The new id is there at
  /// once; its `session.start` waits for the read, so the previous `session.end` goes first.
  ///
  /// [foreground] false is a background launch (a push, a background fetch): the previous session
  /// is closed, and none starts until activity (spec LIF-13). Calling it again does nothing.
  Future<void> start({bool foreground = true}) =>
      _started ??= _start(foreground);

  Future<void> _start(bool foreground) async {
    final now = clock.now();
    final store = this.store;
    if (store == null) {
      if (foreground) _create(now);
      return;
    }
    _loading = true;
    final rec = _pendingStart = foreground ? _create(now, emit: false) : null;
    final stored = await _load(store);
    _loading = false;
    _storeUnreadable = stored is StoredUnreadable;
    final previous = _savedSession(stored);
    if (previous != null) {
      _closePrevious(previous, now);
      if (identical(_pendingStart, rec)) rec?.previousId = previous.id;
    }
    _sendPendingStart();
    _persist(force: true);
  }

  /// The valid session, without starting one (spec SES-10). A session that expired is ended here;
  /// only an expiry at the maximum duration with the app in the foreground starts the next.
  SessionRecord? active() {
    final rec = _current;
    if (rec == null) return null;
    final now = clock.now();
    final reason = _expiredReason(rec, now);
    if (reason == null) return rec;
    _expire(rec, reason, now);
    return _current;
  }

  /// The sampling decision of the current or the last ended session [id], if this manager knows it.
  bool? sampledFor(String id) {
    if (_current?.id == id) return _current!.sampled;
    if (_lastEnded?.id == id) return _lastEnded!.sampled;
    return null;
  }

  /// Activity (a touch, a screen change): refreshes the last activity, starting a new session when
  /// the previous one has ended. Saved at most once per [persistThrottle].
  void touch() {
    final now = clock.now();
    final rec = _ensure(now);
    rec.lastActivity = now;
    _persist();
  }

  /// The app left the foreground: its background stay starts counting. Saved at once, so a kill
  /// in the background is ended with the right reason at the next launch.
  void onBackground() {
    final rec = _current;
    if (rec == null || rec.backgroundAt != null) return;
    rec.backgroundAt = clock.now();
    _persist(force: true);
    _schedule();
  }

  /// The app is back in the foreground: a stay longer than [backgroundTimeout] ended the session
  /// (reason `background`). Coming back is activity, so it starts the next session.
  void onForeground() {
    final rec = _current;
    final now = clock.now();
    if (rec != null) {
      final reason = _expiredReason(rec, now);
      if (reason != null) {
        _end(rec, reason, now);
      } else {
        rec.backgroundAt = null;
      }
    }
    touch();
  }

  /// `restartSession()`: ends the session (`manual`) and starts the next, linked to it.
  void restart() {
    final now = clock.now();
    final rec = _current;
    if (rec != null) _end(rec, EndReason.manual, now);
    _create(now);
  }

  /// Saves the session now, whatever the throttle (before the app may be killed). Completes once
  /// it is saved, or the save failed; never throws.
  Future<void> persistNow() => _persist(force: true);

  /// `shutdown()`: ends the session (`shutdown`); no next session starts.
  void shutdown() {
    final rec = _current;
    if (rec != null) _end(rec, EndReason.shutdown, clock.now());
    dispose();
  }

  /// Stops the timer.
  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  // ---- internals ----

  SessionRecord _ensure(int now) {
    final rec = _current;
    if (rec != null) {
      final reason = _expiredReason(rec, now);
      if (reason == null) return rec;
      _end(rec, reason, now);
    }
    return _create(now);
  }

  void _expire(SessionRecord rec, EndReason reason, int now) {
    final present = reason == EndReason.maxDuration && rec.backgroundAt == null;
    _end(rec, reason, now);
    if (present) _create(now);
  }

  /// The reason of the earliest deadline passed, or null while the session is valid.
  EndReason? _expiredReason(SessionRecord rec, int now) {
    final deadlines = <(EndReason, int)>[
      (
        EndReason.inactivity,
        rec.lastActivity + inactivityTimeout.inMilliseconds,
      ),
      (EndReason.maxDuration, rec.startedAt + maxDuration.inMilliseconds),
      if (rec.backgroundAt case final at?)
        (EndReason.background, at + backgroundTimeout.inMilliseconds),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final (reason, at) = deadlines.first;
    return now >= at ? reason : null;
  }

  SessionRecord _create(int now, {bool emit = true}) {
    final id = newSessionId();
    final rec = SessionRecord(
      id: id,
      startedAt: now,
      sampled: sampled(id, sampleRate, SamplingSalt.session),
      previousId: _lastEnded?.id,
      serviceVersion: serviceVersion,
    );
    _current = rec;
    log?.call(
      'session started $id'
      '${rec.previousId != null ? ' (previous ${rec.previousId})' : ''}',
    );
    _persist(force: true);
    _schedule();
    if (emit) _emitStart(rec);
    return rec;
  }

  void _emitStart(SessionRecord rec) {
    _emit(
      SessionEvent('session.start', {
        'session.id': rec.id,
        'ouo.session.started_at': rec.startedAt,
        // Lets consumers scale counts of sampled sessions (spec SMP-3).
        'ouo.session.sample_rate': sampleRate,
        'session.previous_id': ?rec.previousId,
      }, rec.startedAt),
    );
  }

  /// The launch's `session.start`, once: after the read, or before its `session.end` when the
  /// session ends during the read (a restart right after `init`).
  void _sendPendingStart() {
    final rec = _pendingStart;
    _pendingStart = null;
    if (rec != null) _emitStart(rec);
  }

  /// Ends [rec], stamped at the moment it really ended.
  void _end(SessionRecord rec, EndReason reason, int now) {
    if (identical(rec, _pendingStart)) _sendPendingStart();
    final endedAt = switch (reason) {
      EndReason.inactivity => min(
        rec.lastActivity + inactivityTimeout.inMilliseconds,
        now,
      ),
      EndReason.maxDuration => min(
        rec.startedAt + maxDuration.inMilliseconds,
        now,
      ),
      EndReason.background => min(
        (rec.backgroundAt ?? now) + backgroundTimeout.inMilliseconds,
        now,
      ),
      // The previous run died after its last activity we know of.
      EndReason.terminated => min(rec.lastActivity, now),
      _ => now,
    };
    rec
      ..endedAt = endedAt
      ..endReason = reason
      ..backgroundAt = null;
    _lastEnded = rec;
    if (identical(_current, rec)) {
      _current = null;
      dispose();
      // Saved ended, so the next launch does not end it again.
      _persist(force: true);
    }
    log?.call('session ended ${rec.id} (${reason.wire})');
    _emit(
      SessionEvent('session.end', {
        'session.id': rec.id,
        'ouo.session.end_reason': reason.wire,
        'ouo.session.duration_ms': max(0, endedAt - rec.startedAt),
        'ouo.session.started_at': rec.startedAt,
        'ouo.session.ended_at': endedAt,
        'service.version': ?rec.serviceVersion,
        'session.previous_id': ?rec.previousId,
      }, endedAt),
    );
  }

  /// The previous run's session, unless that run ended it, ends as a launch ends it.
  void _closePrevious(SessionRecord previous, int now) {
    if (previous.endedAt != null) {
      _lastEnded ??= previous;
      return;
    }
    _end(previous, _expiredReason(previous, now) ?? EndReason.terminated, now);
  }

  Future<StoredSession> _load(SessionStore store) async {
    try {
      return await store.load().timeout(storeReadTimeout);
    } catch (e) {
      log?.call('saved session not read: $e');
      return const StoredUnreadable();
    }
  }

  SessionRecord? _savedSession(StoredSession stored) => switch (stored) {
    StoredState(:final json) => SessionRecord.fromJson(
      json['session'],
      (id) => sampled(id, sampleRate, SamplingSalt.session),
    ),
    _ => null,
  };

  /// Saves the current session (or the last ended one), at most once per [persistThrottle]
  /// unless [force]. The write runs off the UI thread; a failure is logged, never thrown. The
  /// returned future completes when the save is done; most callers do not wait for it.
  Future<void> _persist({bool force = false}) {
    final store = this.store;
    if (store == null || _loading) return Future.value();
    final now = clock.now();
    final last = _lastPersist;
    if (!force && last != null && now - last < persistThrottle.inMilliseconds) {
      return Future.value();
    }
    _lastPersist = now;
    return _save(store);
  }

  Future<void> _save(SessionStore store) async {
    try {
      if (_storeUnreadable && !await (_adopting ??= _adoptStored(store))) {
        return;
      }
      final rec = _current ?? _lastEnded;
      await store.save({'session': ?rec?.toJson()});
    } catch (e) {
      log?.call('session not saved: $e');
    }
  }

  /// The file became readable (the first unlock after a reboot): does what the launch could not.
  /// False while it is still unreadable.
  Future<bool> _adoptStored(SessionStore store) async {
    try {
      final stored = await _load(store);
      if (stored is StoredUnreadable) return false;
      _storeUnreadable = false;
      final previous = _savedSession(stored);
      if (previous != null) _closePrevious(previous, clock.now());
      return true;
    } finally {
      _adopting = null;
    }
  }

  /// One timer at the earliest deadline; when it fires, an expired session ends, otherwise the
  /// timer is set again (activity moved the deadline).
  void _schedule() {
    _timer?.cancel();
    final rec = _current;
    if (rec == null) return;
    final deadlines = [
      rec.lastActivity + inactivityTimeout.inMilliseconds,
      rec.startedAt + maxDuration.inMilliseconds,
      if (rec.backgroundAt case final at?)
        at + backgroundTimeout.inMilliseconds,
    ];
    final delay = max(0, deadlines.reduce(min) - clock.now());
    _timer = clock.timer(Duration(milliseconds: delay), _onTimer);
  }

  void _onTimer() {
    _timer = null;
    final rec = _current;
    if (rec == null) return;
    final now = clock.now();
    final reason = _expiredReason(rec, now);
    if (reason != null) {
      _expire(rec, reason, now);
    } else {
      _schedule();
    }
  }

  void _emit(SessionEvent event) {
    try {
      onEvent(event);
    } catch (_) {
      // the SDK's own emitter never throws; nothing reaches the app
    }
  }
}
