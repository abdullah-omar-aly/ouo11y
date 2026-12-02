import 'dart:async';

/// Time for the session manager: the wall clock in epoch milliseconds and one-shot timers.
/// Injected so tests move time forward without waiting (`@ouo11y/react-native` `session/clock.ts`).
abstract interface class SessionClock {
  /// Epoch milliseconds now.
  int now();

  /// Calls [callback] once after [delay].
  Timer timer(Duration delay, void Function() callback);
}

/// The real clock: `DateTime.now()` and `dart:async` timers.
class SystemClock implements SessionClock {
  const SystemClock();

  @override
  int now() => DateTime.now().millisecondsSinceEpoch;

  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(delay, callback);
}
