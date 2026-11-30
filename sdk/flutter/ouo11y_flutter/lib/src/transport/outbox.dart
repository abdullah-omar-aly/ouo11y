import 'dart:async';
import 'dart:math';

import 'otlp_log_exporter.dart' show SendResult;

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

/// The requests waiting to be sent, oldest first, as `@ouo11y/react-native`'s `Outbox`
/// keeps them. In memory for now; the next step writes them to disk.
///
/// A drain sends the oldest request, then the next, until none is left or one gets a retryable
/// answer: that one stays first (so the order holds) and a retry is scheduled after
/// [retryDelay]. While it waits, new requests are queued, not sent. A final answer removes the
/// request: 2xx, or any status that is not [retryable]; so a request the collector always
/// refuses costs one attempt and never blocks the ones behind it (check C11.3).
///
/// At most [maxEntries] requests and [maxBytes] wait; beyond them the oldest are dropped,
/// never the one being sent.
class Outbox {
  Outbox(
    this._send, {
    this.maxBytes = 5 * 1024 * 1024,
    this.maxEntries = 500,
    this.retryInitial = const Duration(seconds: 1),
    this.retryMax = const Duration(minutes: 5),
    Random? random,
    this.log,
  }) : _random = random ?? Random();

  final Send _send;
  final int maxBytes;
  final int maxEntries;
  final Duration retryInitial;
  final Duration retryMax;
  final Random _random;

  /// Debug diagnostics.
  final void Function(String message)? log;

  final _items = <List<int>>[];
  int _bytes = 0;
  List<int>? _inFlight;
  int _failures = 0;
  Timer? _retry;
  bool _running = false;
  Completer<void>? _idle;
  bool _stopped = false;

  /// Requests waiting, the one being sent included.
  int get length => _items.length;

  /// Whether a retry is scheduled (the head got a retryable answer).
  bool get waiting => _retry != null;

  /// Queues [body] and sends it unless a retry is scheduled.
  void put(List<int> body) {
    if (_stopped) return;
    _items.add(body);
    _bytes += body.length;
    _evict();
    if (_retry == null) unawaited(drain());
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

  /// Stops: nothing more is sent, the scheduled retry is cancelled.
  void stop() {
    _stopped = true;
    _retry?.cancel();
    _retry = null;
  }

  Future<void> _run() async {
    _retry?.cancel();
    _retry = null;
    try {
      while (!_stopped && _items.isNotEmpty) {
        final head = _items.first;
        _inFlight = head;
        SendResult result;
        try {
          result = await _send(head);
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

  void _remove(List<int> body) {
    if (_items.remove(body)) _bytes -= body.length;
  }

  void _evict() {
    var dropped = 0;
    while (_items.length > maxEntries || _bytes > maxBytes) {
      final i = identical(_items.first, _inFlight) ? 1 : 0;
      if (i >= _items.length) break;
      _bytes -= _items.removeAt(i).length;
      dropped++;
    }
    if (dropped > 0) log?.call('outbox full: $dropped oldest requests dropped');
  }
}
