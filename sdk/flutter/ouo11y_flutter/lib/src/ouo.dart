import 'dart:io' show Directory, File;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'attributes.dart';
import 'lifecycle.dart';
import 'native.dart' as native;
import 'options.dart';
import 'otlp_json.dart';
import 'session/manager.dart';
import 'session/store.dart';
import 'telemetry/resource.dart';
import 'transport/log_batcher.dart';
import 'transport/otlp_log_exporter.dart';
import 'transport/outbox.dart';
import 'transport/outbox_files.dart';

/// Writes a debug diagnostic (spec ERR-8: only when `debug` is on, never a record payload or the
/// project token).
typedef _Diagnose = void Function(String message);

/// ouo Real User Monitoring: OpenTelemetry sessions and events for a Flutter app.
///
/// Every method is safe to call before [init] and never throws into the app (spec API-1,
/// ERR-1): an SDK failure is at most a debug diagnostic.
abstract final class Ouo {
  static _Rum? _rum;

  /// The directory the next [init] keeps its files in, instead of the one the native side
  /// gives; for tests, which have no native side.
  @visibleForTesting
  static String? storageDirectoryForTesting;

  /// Starts the SDK and a session (`session.start`). Returns at once; nothing waits for the
  /// network or the disk (spec LIF-2). Starts Flutter's binding if the app has not yet
  /// (`WidgetsFlutterBinding.ensureInitialized`), so it can be called first thing in `main()`.
  ///
  /// A launch never continues the previous run's session: that one is ended (`session.end`), and
  /// the new one names it in `session.previous_id`. A launch in the background (a push, a
  /// background fetch) starts no session until the app comes to the foreground (spec LIF-13).
  ///
  /// [endpoint] is the collector's OTLP/HTTP base URL, for example `http://localhost:4318` (the
  /// Android emulator reaches the host at `http://10.0.2.2:4318`). [projectId] and
  /// [projectToken] are the project's credential (ADR-0007). [serviceVersion] is the app version.
  /// [session] sets when a session ends, [sampling] which sessions are sent.
  ///
  /// An invalid value leaves the SDK a no-op, and with [debug] a diagnostic says why (spec
  /// CFG-1); a session or sampling value out of range is brought into range. A second call is
  /// ignored (spec LIF-1).
  static void init({
    required String endpoint,
    required String projectId,
    required String projectToken,
    required String serviceName,
    required String serviceVersion,
    String environment = 'production',
    OuoSessionOptions session = const OuoSessionOptions(),
    OuoSamplingOptions sampling = const OuoSamplingOptions(),
    bool debug = false,
  }) {
    final _Diagnose diagnose = debug
        ? (message) => debugPrint('[ouo] $message')
        : (_) {};
    try {
      if (_rum != null) {
        diagnose('init: already started, this call is ignored');
        return;
      }
      final url = _logsUrl(endpoint);
      final problem = url == null
          ? '`endpoint` must be the collector OTLP/HTTP base URL, for example http://localhost:4318'
          : projectId.trim().isEmpty
          ? '`projectId` is required'
          : projectId.contains(':')
          ? '`projectId` must not contain ":" (it is the user name of the Basic credential)'
          : projectToken.trim().isEmpty
          ? '`projectToken` is required'
          : serviceName.trim().isEmpty
          ? '`serviceName` is required'
          : null;
      if (problem != null) {
        diagnose('init: $problem; the SDK stays off');
        return;
      }
      final exporter = OtlpLogExporter(
        url: url!,
        headers: {
          'Authorization': basicAuthorization(
            projectId.trim(),
            projectToken.trim(),
          ),
        },
        resource: _withDevice(
          buildResource(
            serviceName: serviceName.trim(),
            serviceVersion: serviceVersion,
            environment: environment,
          ),
        ),
        onTooLarge: (count) =>
            diagnose('$count records over the request size dropped'),
      );
      final binding = WidgetsFlutterBinding.ensureInitialized();
      final state = binding.lifecycleState;
      final foreground = _inForeground(state);
      diagnose(
        'init: ${foreground ? 'foreground' : 'background launch, no session until the app opens'}'
        ' (lifecycle ${state?.name ?? 'not reported yet'})',
      );
      final override = storageDirectoryForTesting;
      final storage = override != null
          ? Future.value(override)
          : native.storageDirectory();
      final rum = _rum = _Rum(
        exporter,
        storage,
        serviceVersion,
        diagnose,
        session: checkedSessionOptions(session, diagnose),
        sessionRate: checkedSessionRate(sampling, diagnose),
        foreground: foreground,
      );
      // The session follows the app between foreground and background; leaving sends what
      // waits, coming back retries it (C11, LIF-11, LIF-12).
      binding.addObserver(rum.lifecycle);
      // A finger on the screen is activity (spec SES-5).
      binding.pointerRouter.addGlobalRoute(rum.onPointer);
    } catch (e) {
      diagnose('init failed: ${e.runtimeType}');
    }
  }

  /// Records a custom event named [name] on the current session, with `ouo.event.custom = true`
  /// (funnels count these as event steps). [body] defaults to [name].
  ///
  /// Names in the reserved prefixes `session.` and `ouo.` are dropped, for the event and for
  /// its [attributes] (spec API-3). Attribute values are strings, bools, ints and finite doubles;
  /// anything else is left out. With no valid session (it ended, and no activity has started the
  /// next yet) the event is dropped (spec SES-10); in a session outside the sample it is not sent.
  static void recordEvent(
    String name, {
    Map<String, Object?>? attributes,
    String? body,
  }) {
    final rum = _rum;
    try {
      rum?.recordEvent(name, attributes, body);
    } catch (e) {
      rum?.diagnose('recordEvent failed: ${e.runtimeType}');
    }
  }

  /// The current session's id (32 lowercase hex characters); null before [init] and while no
  /// session is valid. Reading it is not activity: it starts no session.
  static String? getSessionId() {
    try {
      return _rum?.sessions.active()?.id;
    } catch (_) {
      return null;
    }
  }

  /// Ends the current session (`ouo.session.end_reason = manual`) and starts the next at once,
  /// linked to it by `session.previous_id`: after a logout, for example.
  static void restartSession() {
    final rum = _rum;
    try {
      rum?.sessions.restart();
    } catch (e) {
      rum?.diagnose('restartSession failed: ${e.runtimeType}');
    }
  }

  /// Sends what is queued now rather than within the next second, and retries at once what
  /// waits for a retry. Completes when everything was sent or a request has to wait (offline, the
  /// collector busy), at the latest after 10 s; never throws (spec API-2: waiting is
  /// asynchronous).
  static Future<void> flush() async {
    try {
      final rum = _rum;
      if (rum == null) return;
      await rum.flush().timeout(_flushDeadline, onTimeout: () {});
    } catch (_) {
      // nothing to report to the app
    }
  }

  /// Back to the state before [init], for tests. Like a kill: the session is not ended.
  @visibleForTesting
  static void resetForTesting() {
    final rum = _rum;
    _rum = null;
    if (rum == null) return;
    WidgetsBinding.instance.removeObserver(rum.lifecycle);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(rum.onPointer);
    rum.sessions.dispose();
    rum.batcher.close();
    rum.outbox.stop();
    rum.exporter.close();
  }
}

/// How long [Ouo.flush] waits (`exportTimeoutMillis` of `@ouo11y/react-native`).
const _flushDeadline = Duration(seconds: 10);

/// Whether the app is in the foreground at `init`. Before the platform reports a state (null) it is
/// taken as a normal launch; `hidden`, `paused` and `detached` are a launch in the background.
bool _inForeground(AppLifecycleState? state) =>
    state == null ||
    state == AppLifecycleState.resumed ||
    state == AppLifecycleState.inactive;

/// [base], completed with the native side's device attributes (which win: `iPadOS` over Dart's
/// `iOS`). `init` does not wait for them (spec LIF-2); the first batch does, at most
/// [outboxLoadTimeout], then goes without them.
Future<Map<String, Object>> _withDevice(Map<String, Object> base) async {
  final info = await native.deviceInfo().timeout(
    outboxLoadTimeout,
    onTimeout: () => null,
  );
  return {...base, ...deviceAttributes(info)};
}

/// The outbox's folder, `<storage directory>/otlp`; null when there is no storage directory
/// (the outbox then keeps requests in memory).
Future<OutboxFiles?> _outboxFiles(Future<String?> storage) async {
  final base = await storage;
  return base == null ? null : OutboxFiles(Directory('$base/otlp'));
}

/// The session's file, `<storage directory>/session.json`; null when there is no storage
/// directory (the session then lives in memory only).
Future<SessionStore?> _sessionStore(Future<String?> storage) async {
  final base = await storage;
  return base == null ? null : FileSessionStore(File('$base/session.json'));
}

/// `<endpoint>/v1/logs`, or null when [endpoint] is not an absolute http(s) URL.
Uri? _logsUrl(String endpoint) {
  final base = endpoint.trim().replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(base);
  if (uri == null ||
      !(uri.isScheme('http') || uri.isScheme('https')) ||
      uri.host.isEmpty) {
    return null;
  }
  return Uri.parse('$base/v1/logs');
}

/// The running SDK. The session manager decides which session each record belongs to and whether
/// it is sent; records are batched, each batch is encoded into requests, and the outbox writes
/// them to disk and sends them, retrying what may succeed later.
class _Rum {
  _Rum(
    this.exporter,
    Future<String?> storage,
    this.serviceVersion,
    this.diagnose, {
    required OuoSessionOptions session,
    required double sessionRate,
    required bool foreground,
  }) {
    batcher = LogBatcher(
      _export,
      onDropped: (count) =>
          diagnose('queue full: the $count oldest records dropped'),
    );
    outbox = Outbox(exporter.send, files: _outboxFiles(storage), log: diagnose);
    sessions = SessionManager(
      onEvent: _onSessionEvent,
      store: DeferredSessionStore(_sessionStore(storage)),
      inactivityTimeout: session.inactivityTimeout,
      maxDuration: session.maxDuration,
      backgroundTimeout: session.backgroundTimeout,
      sampleRate: sessionRate,
      serviceVersion: serviceVersion,
      log: diagnose,
    );
    started = sessions
        .start(foreground: foreground)
        .catchError((Object e) => diagnose('session start failed: $e'));
  }

  final OtlpLogExporter exporter;
  final String serviceVersion;
  final _Diagnose diagnose;
  late final LogBatcher batcher;
  late final Outbox outbox;
  late final SessionManager sessions;

  /// Done once the launch has read the previous run's session and queued `session.start`.
  late final Future<void> started;

  late final LifecycleFlush lifecycle = LifecycleFlush(
    flush: flush,
    retryNow: outbox.drain,
    onBackground: sessions.onBackground,
    onForeground: sessions.onForeground,
    log: diagnose,
  );

  /// Every pointer event of the app; a finger (or mouse button) going down is activity.
  void onPointer(PointerEvent event) {
    if (event is! PointerDownEvent) return;
    try {
      sessions.touch();
    } catch (_) {
      // nothing reaches the app's gestures
    }
  }

  /// Waits for `session.start` (queued once the launch is done with the saved session); then what
  /// waits in the batcher becomes requests and the outbox sends what it holds, while the session
  /// is saved, so its last activity survives a kill.
  Future<void> flush() async {
    await started;
    await Future.wait([sessions.persistNow(), _send()]);
  }

  Future<void> _send() async {
    await batcher.flush();
    await outbox.drain();
  }

  void recordEvent(
    String name,
    Map<String, Object?>? attributes,
    String? body,
  ) {
    if (name.isEmpty || isReservedName(name)) {
      diagnose('recordEvent: "$name" is empty or reserved, dropped');
      return;
    }
    emit(name, {
      ...appAttributes(
        attributes,
        onReserved: (key) =>
            diagnose('recordEvent: reserved attribute "$key" dropped'),
      ),
      'ouo.event.custom': true,
    }, body: body);
  }

  /// One event on the current session, with the identifiers every record carries
  /// (docs/specs/mobile-sdk.md rule 2; the SDK's values win over the app's). Dropped while no
  /// session is valid: telemetry never starts one (spec SES-10). Not sent for a session outside
  /// the sample (spec SMP-3).
  void emit(
    String name,
    Map<String, Object> attributes, {
    String? body,
    DateTime? time,
    Severity severity = Severity.info,
  }) {
    final session = sessions.active();
    if (session == null) {
      diagnose('$name dropped: no session (the next touch starts one)');
      return;
    }
    if (!session.sampled) return;
    _add(
      name,
      {
        ...attributes,
        'session.id': session.id,
        'session.previous_id': ?session.previousId,
        'ouo.platform': platform,
        'service.version': serviceVersion,
      },
      body: body,
      time: time,
      severity: severity,
    );
  }

  /// A `session.start` or `session.end` from the session manager. It names its own session (a
  /// `session.end` the one that ended, with the version it ran on), so its attributes win; it is
  /// sent only when that session is in the sample.
  void _onSessionEvent(SessionEvent event) {
    final id = event.attributes['session.id'];
    if (id is String && sessions.sampledFor(id) == false) return;
    _add(event.name, {
      'ouo.platform': platform,
      'service.version': serviceVersion,
      ...event.attributes,
    }, time: DateTime.fromMillisecondsSinceEpoch(event.time));
  }

  /// One log record with `eventName` (Muninn reads it) and the `event.name` attribute (Loki's
  /// `event_name`, which `libs/ouo-go` reads, for funnels among others).
  void _add(
    String name,
    Map<String, Object> attributes, {
    String? body,
    DateTime? time,
    Severity severity = Severity.info,
  }) {
    final record = LogRecord(
      time: time ?? DateTime.now(),
      eventName: name,
      body: body ?? name,
      severity: severity,
      attributes: {...attributes, 'event.name': name},
    );
    diagnose('event $name');
    batcher.add(record);
  }

  /// One batch, encoded into requests and handed to the outbox. Done once queued: from then on
  /// the outbox owns the requests and their retries.
  Future<void> _export(List<LogRecord> batch) async {
    try {
      for (final body in await exporter.encode(batch)) {
        await outbox.put(body);
      }
    } catch (_) {
      // encode and put never throw; a failing diagnostic must not reach the app's zone
    }
  }
}
