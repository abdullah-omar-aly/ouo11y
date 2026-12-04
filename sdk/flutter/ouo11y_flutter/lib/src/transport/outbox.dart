import 'dart:async';
import 'dart:math';

import 'otlp_log_exporter.dart' show SendResult;
import 'outbox_files.dart';

/// Sends one request body.
typedef Send = Future<SendResult> Function(List<int> body);

/// Whether an answer is worth sending again: no answer (status 0), 429, 502, 503 or 504
/// (docs/specs/mobile-sdk.md C11, as `retryable` in `@ouo11y/react-native` and `sdk/ios`).
/// Any other answer is final.
bool retryable(int status) =>
    status == 0 ||
    status == 429 ||
    status == 502 ||
    status == 503 ||
    status == 504;

/// The wait before retry number [failures] (1 for the first): full jitter over [initial]
/// doubling up to [max] (spec TRN-7), [random] being between 0 and 1; never less than the
/// answer's [retryAfter] (TRN-8), and never more than [max].
///
/// `Retry-After` is a minimum, as `sdk/ios` waits the longer of the two: a server that answers
/// `Retry-After: 0` every time still meets a growing backoff, not a tight loop.
Duration retryDelay(
  int failures, {
  required double random,
  Duration? retryAfter,
  Duration initial = const Duration(seconds: 1),
  Duration max = const Duration(minutes: 5),
}) {
  final doubled = initial.inMilliseconds * pow(2, min(failures - 1, 30));
  final ceiling = min(doubled, max.inMilliseconds);
  final jittered = Duration(milliseconds: (random * ceiling).round());
  final wait = retryAfter != null && retryAfter > jittered
      ? retryAfter
      : jittered;
  return wait > max ? max : wait;
}

/// How long the outbox waits for its directory and the previous run's files before it runs
/// in memory only (`LOAD_TIMEOUT_MS` of `@ouo11y/react-native`).
const outboxLoadTimeout = Duration(seconds: 5);

/// One request waiting.
class _Entry {
  _Entry(this.name, this.size, this.bytes);

  /// Its file name; also its place in the queue.
  final String name;
  final int size;

  /// The body while it is only in memory; null once it is on disk.
  List<int>? bytes;

  /// Completes once the body is on disk, or writing it failed.
  Future<void> written = Future.value();
}

/// The requests waiting to be sent, oldest first, as the outboxes of `@ouo11y/react-native`
/// (`Outbox`) and `sdk/ios` (`DiskQueue`) keep them (docs/specs/mobile-sdk.md C11).
///
/// **On disk.** Each request is written to [files] before it is sent and its file is deleted
/// when the collector answers it finally, so an outage, a crash or a kill mid-request loses
/// nothing. What a previous run left is loaded first and sent oldest first. Delivery is at
/// least once: a request answered just before a kill is sent again. Without [files], or when the
/// directory is not ready within [outboxLoadTimeout], or a write fails, requests are kept in
/// memory only (spec TRN-15).
///
/// **Sending.** A drain sends the oldest request, then the next, until none is left or one gets
/// a retryable answer: that one stays first (so the order holds) and a retry is scheduled after
/// [retryDelay]. While it waits, new requests are queued, not sent. A final answer removes the
/// request: 2xx, or any status that is not [retryable]; so a request the collector always
/// refuses costs one attempt and never blocks the ones behind it (check C11.3).
///
/// **Bounds.** At most [maxEntries] requests and [maxBytes] wait; beyond them the oldest are
/// dropped, never the one being sent. No age bound: the wall clock is the user's to move
/// (checklist N77), and names stay in `put` order whatever it does.
class Outbox {
  Outbox(
    this._send, {
    Future<OutboxFiles?>? files,
    this.maxBytes = 5 * 1024 * 1024,
    this.maxEntries = 500,
    this.retryInitial = const Duration(seconds: 1),
    this.retryMax = const Duration(minutes: 5),
    Random? random,
    int Function()? now,
    this.log,
  }) : _random = random ?? Random(),
       _now = now ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _loaded = _load(files);
  }

  final Send _send;
  final int maxBytes;
  final int maxEntries;
  final Duration retryInitial;
  final Duration retryMax;
  final Random _random;
  final int Function() _now;

  /// Debug diagnostics.
  final void Function(String message)? log;

  late final Future<void> _loaded;
  OutboxFiles? _files;
  final _items = <_Entry>[];
  int _bytes = 0;
  int _lastStamp = 0;
  int _counter = 0;
  _Entry? _inFlight;
  int _failures = 0;
  Timer? _retry;
  bool _running = false;
  Completer<void>? _idle;
  bool _stopped = false;

  /// Requests waiting, the one being sent included.
  int get length => _items.length;

  /// Whether a retry is scheduled (the head got a retryable answer).
  bool get waiting => _retry != null;

  /// Whether requests are written to disk.
  bool get persistent => _files != null;

  /// Completes once the previous run's requests are loaded (or the outbox runs in memory).
  Future<void> get ready => _loaded;

  /// Queues [body]: on disk first, then it is sent unless a retry is scheduled. Completes once
  /// it is on disk (or kept in memory because the disk refused it). Never throws.
  Future<void> put(List<int> body) async {
    if (_stopped) return;
    await _loaded;
    if (_stopped) return;
    final entry = _Entry(_nextName(), body.length, body);
    _items.add(entry);
    _bytes += entry.size;
    entry.written = _write(entry);
    _evict();
    if (_retry == null) unawaited(drain());
    await entry.written;
  }

  /// Sends what waits, now: a scheduled retry is tried at once (`flush`, foreground). Completes
  /// when the outbox is empty or a request got a retryable answer. Never throws.
  Future<void> drain() {
    if (_stopped) return Future.value();
    final idle = _idle ??= Completer<void>();
    if (!_running) {
      _running = true;
      unawaited(_run());
    }
    return idle.future;
  }

  /// Stops: nothing more is sent and the scheduled retry is cancelled. What is on disk stays
  /// there for the next run.
  void stop() {
    _stopped = true;
    _retry?.cancel();
    _retry = null;
  }

  Future<void> _load(Future<OutboxFiles?>? files) async {
    try {
      final candidate = await files?.timeout(
        outboxLoadTimeout,
        onTimeout: () => null,
      );
      if (candidate == null) return;
      final stored = await candidate.list().timeout(outboxLoadTimeout);
      _files = candidate;
      for (final request in stored) {
        _items.add(_Entry(request.name, request.size, null));
        _bytes += request.size;
        _lastStamp = max(_lastStamp, OutboxFiles.stampOf(request.name));
      }
      _evict();
      if (_items.isNotEmpty) {
        log?.call('${_items.length} requests from an earlier run waiting');
        unawaited(drain());
      }
    } catch (_) {
      _files = null;
      log?.call('outbox directory not usable: requests are kept in memory');
    }
  }

  /// The next file name: stamped with the wall clock, raised above the newest name when the
  /// clock moved back, so names sort in `put` order (checklist N77).
  String _nextName() {
    _lastStamp = max(_now(), _lastStamp + 1);
    return OutboxFiles.nameFor(_lastStamp, ++_counter);
  }

  Future<void> _write(_Entry entry) async {
    final files = _files;
    final bytes = entry.bytes;
    if (files == null || bytes == null) return;
    try {
      await files.write(entry.name, bytes);
      entry.bytes = null;
    } catch (_) {
      log?.call('could not write a request to disk: it is kept in memory');
    }
  }

  Future<void> _run() async {
    _retry?.cancel();
    _retry = null;
    try {
      await _loaded;
      while (!_stopped && _items.isNotEmpty) {
        final head = _items.first;
        _inFlight = head;
        SendResult result;
        try {
          // On disk before it is sent: a kill now loses nothing.
          await head.written;
          final body = head.bytes ?? await _files?.read(head.name);
          if (body == null) {
            _inFlight = null;
            _remove(head);
            log?.call('a stored request is gone from disk, skipped');
            continue;
          }
          result = await _send(body);
        } catch (_) {
          result = const SendResult(0);
        } finally {
          _inFlight = null;
        }
        if (_stopped) return;
        if (result.accepted || !retryable(result.status)) {
          _remove(head);
          _failures = 0;
          if (!result.accepted) {
            log?.call('HTTP ${result.status}: request dropped (not retryable)');
          } else if (result.rejected > 0) {
            log?.call('accepted, ${result.rejected} records rejected');
          }
          continue;
        }
        _failures++;
        final delay = retryDelay(
          _failures,
          random: _random.nextDouble(),
          retryAfter: result.retryAfter,
          initial: retryInitial,
          max: retryMax,
        );
        log?.call(
          '${result.status == 0 ? 'no answer' : 'HTTP ${result.status}'}: '
          '${_items.length} requests kept, retry in ${delay.inMilliseconds} ms',
        );
        _retry = Timer(delay, () {
          _retry = null;
          unawaited(drain());
        });
        return;
      }
      _failures = 0;
    } finally {
      _running = false;
      final idle = _idle;
      _idle = null;
      idle?.complete();
    }
  }

  /// Forgets [entry] and deletes its file once it is written.
  void _remove(_Entry entry) {
    if (!_items.remove(entry)) return;
    _bytes -= entry.size;
    final files = _files;
    if (files != null) {
      unawaited(entry.written.then((_) => files.delete(entry.name)));
    }
  }

  void _evict() {
    var dropped = 0;
    while (_items.length > maxEntries || _bytes > maxBytes) {
      final i = identical(_items.first, _inFlight) ? 1 : 0;
      if (i >= _items.length) break;
      _remove(_items[i]);
      dropped++;
    }
    if (dropped > 0) log?.call('outbox full: $dropped oldest requests dropped');
  }
}
