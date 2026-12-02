import 'dart:async';
import 'dart:math' show max, min;

import '../sampling.dart';
import 'clock.dart';
import 'ids.dart';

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

  /// The session this one replaced (`session.previous_id`).
  final String? previousId;

  /// The app version the session ran on, copied onto its `session.end`.
  final String? serviceVersion;

  int lastActivity;

  /// Set while the app is in the background; cleared on return.
  int? backgroundAt;

  int? endedAt;
  EndReason? endReason;
}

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
/// `@ouo11y/react-native` `session/manager.ts`). In memory: time comes from [SessionClock].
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
class SessionManager {
  SessionManager({
    required this.onEvent,
    this.clock = const SystemClock(),
    this.inactivityTimeout = const Duration(minutes: 30),
    this.maxDuration = const Duration(hours: 4),
    this.backgroundTimeout = const Duration(minutes: 15),
    this.sampleRate = 1,
    this.serviceVersion,
    this.log,
  });

  /// Receives `session.start` and `session.end`.
  final void Function(SessionEvent event) onEvent;

  final SessionClock clock;
  final Duration inactivityTimeout;
  final Duration maxDuration;
  final Duration backgroundTimeout;

  /// `sampling.sessionRate`, 0 to 1, decided per session at its start.
  final double sampleRate;

  final String? serviceVersion;

  /// Debug diagnostics.
  final void Function(String message)? log;

  SessionRecord? _current;
  SessionRecord? _lastEnded;
  Timer? _timer;

  /// The last session that ended, if any.
  SessionRecord? get lastEnded => _lastEnded;

  /// The current session without side effects (null when it ended and was not replaced).
  SessionRecord? peek() => _current;

  /// Starts the first session, at `init` with the app in the foreground.
  void start() {
    if (_current != null) return;
    _create(clock.now());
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
  /// the previous one has ended.
  void touch() {
    final now = clock.now();
    final rec = _ensure(now);
    rec.lastActivity = now;
  }

  /// The app left the foreground: its background stay starts counting.
  void onBackground() {
    final rec = _current;
    if (rec == null || rec.backgroundAt != null) return;
    rec.backgroundAt = clock.now();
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

  SessionRecord _create(int now) {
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
    _emit(
      SessionEvent('session.start', {
        'session.id': id,
        'ouo.session.started_at': now,
        // Lets consumers scale counts of sampled sessions (spec SMP-3).
        'ouo.session.sample_rate': sampleRate,
        'session.previous_id': ?rec.previousId,
      }, now),
    );
    _schedule();
    return rec;
  }

  /// Ends [rec], stamped at the moment it really ended.
  void _end(SessionRecord rec, EndReason reason, int now) {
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
