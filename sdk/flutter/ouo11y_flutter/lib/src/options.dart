import 'sampling.dart';

/// When a session ends (`session` in `@ouo11y/react-native`; docs/specs/session-lifecycle.md).
class OuoSessionOptions {
  const OuoSessionOptions({
    this.inactivityTimeout = const Duration(minutes: 30),
    this.maxDuration = const Duration(hours: 4),
    this.backgroundTimeout = const Duration(minutes: 15),
  });

  /// No activity (a touch, a return to the foreground) for this long ends the session. Default
  /// 30 minutes, at least 1 minute.
  final Duration inactivityTimeout;

  /// A session older than this ends, and the next starts at once if the user is there. Default
  /// 4 hours, from 1 minute to 24 hours.
  final Duration maxDuration;

  /// A stay in the background longer than this ends the session. Default 15 minutes, at least
  /// 1 minute (spec CFG-2).
  final Duration backgroundTimeout;
}

/// Which sessions are sent (`sampling` in `@ouo11y/react-native`).
class OuoSamplingOptions {
  const OuoSamplingOptions({this.sessionRate = 1});

  /// The fraction of sessions whose telemetry is sent, 0 to 1. Default 1: every session. The
  /// decision is a hash of the session id (the rule a server-side cap shares,
  /// docs/operations/data-lifecycle.md), made once when the session starts and kept with it.
  final double sessionRate;
}

const _minTimeout = Duration(minutes: 1);
const _maxSessionDuration = Duration(hours: 24);

/// [OuoSessionOptions] with every value in range; [diagnose] says what was changed (spec CFG-1:
/// a wrong value never stops the SDK).
OuoSessionOptions checkedSessionOptions(
  OuoSessionOptions options,
  void Function(String message) diagnose,
) {
  const defaults = OuoSessionOptions();
  Duration checked(
    String name,
    Duration value,
    Duration fallback, [
    Duration? max,
  ]) {
    if (value <= Duration.zero) {
      diagnose('session.$name is not positive: using the default $fallback');
      return fallback;
    }
    final clamped = value < _minTimeout
        ? _minTimeout
        : max != null && value > max
        ? max
        : value;
    if (clamped != value) {
      diagnose('session.$name $value is out of range: using $clamped');
    }
    return clamped;
  }

  return OuoSessionOptions(
    inactivityTimeout: checked(
      'inactivityTimeout',
      options.inactivityTimeout,
      defaults.inactivityTimeout,
    ),
    maxDuration: checked(
      'maxDuration',
      options.maxDuration,
      defaults.maxDuration,
      _maxSessionDuration,
    ),
    backgroundTimeout: checked(
      'backgroundTimeout',
      options.backgroundTimeout,
      defaults.backgroundTimeout,
    ),
  );
}

/// The session rate, 0 to 1; NaN is the default 1. [diagnose] says what was changed.
double checkedSessionRate(
  OuoSamplingOptions options,
  void Function(String message) diagnose,
) {
  final value = options.sessionRate;
  final rate = sampleRate(value, 1);
  if (rate != value) {
    diagnose('sampling.sessionRate $value is out of range: using $rate');
  }
  return rate;
}
