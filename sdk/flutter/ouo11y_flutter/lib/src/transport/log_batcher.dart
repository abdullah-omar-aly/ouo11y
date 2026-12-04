import 'dart:async';
import 'dart:collection';

import '../otlp_json.dart';

/// Hands one batch to the exporter.
typedef ExportBatch = Future<void> Function(List<LogRecord> batch);

/// Batches log records in memory before they are exported, as `@ouo11y/react-native`
/// (`BatchLogRecordProcessor`) and `sdk/ios` (`Exporter`) do: a batch leaves [delay] after the
/// first record waiting (1 s), or at once when [maxBatch] records wait (64). At most [maxQueue]
/// records wait (2048); beyond it the oldest are dropped (spec TRN-11). Batches are exported one
/// at a time, oldest first.
///
/// What is lost: the records still in memory when the app is killed (the disk outbox comes next).
class LogBatcher {
  LogBatcher(
    this._export, {
    this.delay = const Duration(seconds: 1),
    this.maxBatch = 64,
    this.maxQueue = 2048,
    this.onDropped,
  });

  final ExportBatch _export;
  final Duration delay;
  final int maxBatch;
  final int maxQueue;

  /// Told how many records the queue bound dropped.
  final void Function(int count)? onDropped;

  final _queue = ListQueue<LogRecord>();
  Timer? _timer;
  bool _draining = false;
  Completer<void>? _idle;
  bool _closed = false;

  /// Records waiting for a batch.
  int get pending => _queue.length;

  void add(LogRecord record) {
    if (_closed) return;
    _queue.addLast(record);
    var dropped = 0;
    while (_queue.length > maxQueue) {
      _queue.removeFirst();
      dropped++;
    }
    if (dropped > 0) onDropped?.call(dropped);
    if (_queue.length >= maxBatch) {
      unawaited(flush());
    } else {
      _timer ??= Timer(delay, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  /// Exports what waits now, in batches of [maxBatch]. Completes once nothing waits and no batch
  /// is in flight, records added meanwhile included. Never throws.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final idle = _idle ??= Completer<void>();
    if (!_draining) {
      _draining = true;
      unawaited(_drain());
    }
    return idle.future;
  }

  Future<void> _drain() async {
    try {
      while (_queue.isNotEmpty && !_closed) {
        final batch = <LogRecord>[];
        while (batch.length < maxBatch && _queue.isNotEmpty) {
          batch.add(_queue.removeFirst());
        }
        try {
          await _export(batch);
        } catch (_) {
          // the exporter never throws; a batch that fails anyway is not retried here
        }
      }
    } finally {
      _draining = false;
      final idle = _idle;
      _idle = null;
      idle?.complete();
    }
  }

  /// Stops: what waits is dropped and later records are ignored.
  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
    _queue.clear();
  }
}
