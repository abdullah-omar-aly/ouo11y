import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ouo11y_flutter/src/lifecycle.dart';

void main() {
  /// Every call the observer made, in order.
  late List<String> calls;
  setUp(() => calls = []);

  LifecycleFlush observer({
    Future<void> Function()? flush,
    int? task = 7,
    Duration deadline = const Duration(seconds: 10),
    void Function()? onBackground,
    void Function()? onForeground,
  }) => LifecycleFlush(
    flush:
        flush ??
        () async {
          calls.add('flush');
        },
    retryNow: () async => calls.add('retry'),
    beginBackgroundTask: () async {
      calls.add('begin');
      return task;
    },
    endBackgroundTask: (id) async => calls.add('end $id'),
    deadline: deadline,
    onBackground: onBackground,
    onForeground: onForeground,
  );

  Future<void> settle(LifecycleFlush o) async {
    while (o.sending) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  test('leaving the foreground sends inside a background task', () async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      calls = [];
      final o = observer()..didChangeAppLifecycleState(state);
      await settle(o);
      expect(calls, ['begin', 'flush', 'end 7'], reason: '$state');
    }
  });

  test('hidden then paused: one flush, one task', () async {
    final o = observer()
      ..didChangeAppLifecycleState(AppLifecycleState.inactive)
      ..didChangeAppLifecycleState(AppLifecycleState.hidden)
      ..didChangeAppLifecycleState(AppLifecycleState.paused);
    await settle(o);

    expect(calls, ['begin', 'flush', 'end 7']);
  });

  test('back in the foreground retries what waits, no task', () async {
    observer().didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);

    expect(calls, ['retry']);
  });

  test('leaving the foreground tells the session first, then sends', () async {
    final o = observer(onBackground: () => calls.add('session background'))
      ..didChangeAppLifecycleState(AppLifecycleState.hidden)
      ..didChangeAppLifecycleState(AppLifecycleState.paused);
    await settle(o);

    // paused tells the session again (it counts the stay from the first); one flush covers both.
    expect(calls, [
      'session background',
      'begin',
      'session background',
      'flush',
      'end 7',
    ]);
  });

  test(
    'back in the foreground tells the session first, then retries',
    () async {
      observer(onForeground: () => calls.add('session foreground'))
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);

      expect(calls, ['session foreground', 'retry']);
    },
  );

  test(
    'a session callback that throws stops there: the flush still runs',
    () async {
      final o = observer(onBackground: () => throw StateError('boom'))
        ..didChangeAppLifecycleState(AppLifecycleState.paused);
      await settle(o);

      expect(calls, ['begin', 'flush', 'end 7']);
    },
  );

  test('inactive alone does nothing', () async {
    observer().didChangeAppLifecycleState(AppLifecycleState.inactive);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(calls, isEmpty);
  });

  test(
    'without a background task (Android, or iOS refused) it still sends',
    () async {
      final o = observer(task: null)
        ..didChangeAppLifecycleState(AppLifecycleState.hidden);
      await settle(o);

      expect(calls, ['begin', 'flush']);
    },
  );

  test('a flush that hangs gives the task back at the deadline', () async {
    final o = observer(
      flush: () => Completer<void>().future,
      deadline: const Duration(milliseconds: 50),
    )..didChangeAppLifecycleState(AppLifecycleState.hidden);
    await settle(o);

    expect(calls, ['begin', 'end 7']);
  });

  test('a flush that throws still gives the task back', () async {
    final o = observer(flush: () async => throw StateError('boom'))
      ..didChangeAppLifecycleState(AppLifecycleState.paused);
    await settle(o);

    expect(calls, ['begin', 'end 7']);
  });

  test('the next background trip flushes again', () async {
    final o = observer()..didChangeAppLifecycleState(AppLifecycleState.hidden);
    await settle(o);
    o
      ..didChangeAppLifecycleState(AppLifecycleState.resumed)
      ..didChangeAppLifecycleState(AppLifecycleState.hidden);
    await settle(o);

    expect(calls, [
      'begin',
      'flush',
      'end 7',
      'retry',
      'begin',
      'flush',
      'end 7',
    ]);
  });
}
