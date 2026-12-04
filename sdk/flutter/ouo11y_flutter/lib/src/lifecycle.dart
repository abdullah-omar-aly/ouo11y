import 'dart:async';

import 'package:flutter/widgets.dart';

import 'native.dart' as native;

/// What the SDK does when the app moves between foreground and background
/// (docs/specs/mobile-sdk.md C11; spec LIF-11, LIF-12):
///
/// - **Leaving the foreground** (`hidden`, `paused`, `detached`): the session counts its
///   background stay ([onBackground]), then what waits is sent now, inside an iOS background task
///   so iOS does not suspend the app in the middle of it, and for at most [deadline]. What cannot
///   be sent stays in the disk outbox for later.
/// - **Back in the foreground** (`resumed`): the session is checked again ([onForeground]: a long
///   stay ended it, and coming back starts the next), then what waits for a retry is tried at
///   once, rather than after its backoff, as `sdk/ios` does on foreground.
///
/// Every callback is guarded: a failure here never reaches the app.
class LifecycleFlush with WidgetsBindingObserver {
  LifecycleFlush({
    required this.flush,
    required this.retryNow,
    this.beginBackgroundTask = native.beginBackgroundTask,
    this.endBackgroundTask = native.endBackgroundTask,
    this.deadline = const Duration(seconds: 10),
    this.onBackground,
    this.onForeground,
    this.log,
  });

  /// Sends what waits (the batcher, then the outbox).
  final Future<void> Function() flush;

  /// Tries the outbox's waiting requests now.
  final Future<void> Function() retryNow;

  final Future<int?> Function() beginBackgroundTask;
  final Future<void> Function(int id) endBackgroundTask;
  final Duration deadline;

  /// The app left the foreground (the session's background stay starts).
  final void Function()? onBackground;

  /// The app is back in the foreground (the session is checked again; it is activity).
  final void Function()? onForeground;

  /// Debug diagnostics.
  final void Function(String message)? log;

  Future<void>? _sending;

  /// Whether a flush for the background is running.
  bool get sending => _sending != null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    try {
      switch (state) {
        case AppLifecycleState.hidden ||
            AppLifecycleState.paused ||
            AppLifecycleState.detached:
          _guarded(onBackground);
          // `hidden` then `paused` arrive in a row: one flush covers both.
          _sending ??= _sendBeforeSuspension().whenComplete(
            () => _sending = null,
          );
        case AppLifecycleState.resumed:
          _guarded(onForeground);
          unawaited(retryNow().catchError((Object _) {}));
        case AppLifecycleState.inactive:
          break;
      }
    } catch (_) {
      // nothing reaches the app
    }
  }

  /// Calls [callback]; a failure stops there, so the flush still runs.
  void _guarded(void Function()? callback) {
    try {
      callback?.call();
    } catch (_) {
      // nothing reaches the app
    }
  }

  Future<void> _sendBeforeSuspension() async {
    final started = DateTime.now();
    int? task;
    try {
      task = await beginBackgroundTask();
      await flush().timeout(deadline, onTimeout: () {});
    } catch (_) {
      // flush never throws; a failing background task must not reach the app
    } finally {
      if (task != null) {
        try {
          await endBackgroundTask(task);
        } catch (_) {
          // already ended
        }
      }
      log?.call(
        'background: sent what waited in '
        '${DateTime.now().difference(started).inMilliseconds} ms'
        '${task != null ? ' (iOS background task $task)' : ''}',
      );
    }
  }
}
