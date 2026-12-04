# 2026-11-30 W10 Flutter batch 3: reliable delivery

Branch `feat/flutter-sdk` on a contributor fork, not pushed, no PR yet; follows [batch 2](2026-11-30-w10-flutter-batch-2.md). Package `sdk/flutter/ouo11y_flutter`. Stack: the raw compose stack (`deploy/compose/compose.yaml` + `compose.muninn.yaml`), not an `ouo-env` env. Simulator: iPhone 17, iOS 26.1 (33AC9BBC-B203-4C0C-B807-D0546FCEEDE9). One commit per step: `ab2d872`, `e48ae8a`, `1c3267c`, `b0ccc38`, `6c29bb3`.

What an event goes through now:

```
recordEvent → check and stamp → LogBatcher (1 s or 64) → encode (isolate) → disk outbox → gzip + POST
                                                                            ↑ retry on 429, 502–504, no answer
               app to the background → flush inside an iOS background task;  back → retry now
```

## What was done

- **Step 1, batching** (`transport/log_batcher.dart`), with the values of `@ouo11y/react-native` and `sdk/ios`: a batch leaves 1 s after its first record or at once at 64; at most 2048 records wait, the oldest dropped first (TRN-11); one batch in flight, oldest first. JSON encoding and gzip run in background isolates (`Isolate.run` from top-level functions, so only the arguments are copied); requests are cut to 1 MiB before gzip, split in halves as RN `OutboxExporter.requests`; a record alone over it is dropped. `Ouo.flush()` sends what waits, at most 10 s, never throws.
- **Step 2, retries** (`transport/outbox.dart`): no answer, 429, 502, 503, 504 are retried; any other answer is final and costs one attempt, so a request answered 500 every time never blocks the ones behind it (C11.3). A retryable answer keeps the request first; new requests wait behind it; `flush` retries at once. The wait is full jitter over 1 s doubling to 5 min (TRN-7, RN); `Retry-After` is a minimum (TRN-8, `sdk/ios`), capped at 5 min. The exporter is split into `encode` (UTF-8 bodies) and `send` (gzip, POST).
- **Step 3, disk outbox** (`transport/outbox_files.dart`): every request is written before it is sent and its file deleted on a final answer; what an earlier run left is loaded and sent first (C11.1). Files are named as `sdk/ios` `DiskQueue` names them (`<stamp 13>-<counter 6>.logs.json`), written as `.tmp` then renamed; names stay in `put` order when the clock moves back (N77); bounds 500 requests and 5 MB, the oldest dropped first, files too; no age. Memory only when the directory is unusable or not ready in 5 s (TRN-15, RN `LOAD_TIMEOUT_MS`). The directory comes from the plugin's native half over the `ouo11y_flutter` channel: iOS `Application Support/ouo/flutter`, excluded from backups (as `OuoSDK` keeps `ouo/sdk`); Android `noBackupFilesDir/ouo/flutter`; disk work off the main thread (ERR-4).
- **Step 4, background** (`lifecycle.dart`): a `WidgetsBindingObserver` registered by `Ouo.init`. `hidden`, `paused`, `detached` begin an iOS background task, flush (at most 10 s) and end it, one flush for `hidden` then `paused`; `resumed` retries the outbox at once (LIF-11, LIF-12). Swift `beginBackgroundTask` / `endBackgroundTask`; the expiration handler ends the task at once. Android gets no task; the flush still runs.
- **Step 5, device** (`deviceInfo` over the channel, `deviceAttributes` in `telemetry/resource.dart`): `os.name` (`iPadOS` on iPads, `macOS` for an app on a Mac), `os.version`, `device.model.identifier` (on a simulator the simulated model, as `OuoSDK`), `device.manufacturer`, `ouo.device.simulator`. Kotlin reads `Build` in a pure function. The exporter takes the resource as `FutureOr`: `init` does not wait (LIF-2), the first batch does, at most 5 s.
- `Ouo.init` calls `WidgetsFlutterBinding.ensureInitialized()` (the lifecycle observer and the channel need the binding, and apps call `init` first in `main()`), as Sentry's Flutter SDK does.
- The template's native tests were replaced: Swift `RunnerTests` (8), Kotlin `Ouo11yFlutterPluginTest` (6).
- **Dependencies**: none added. `path_provider` was not used: it cannot exclude a folder from backups nor give Android's no-backup directory.

## Verified, and how

- `flutter analyze`: no issues. `flutter test`: 69 package tests (batcher 8, outbox 19, exporter 13, lifecycle 8, `Ouo` 15, encoder 6) and the example's widget test. Every step had a negative control: 500 made retryable fails 3 tests; stored files ignored fails 5; the lifecycle observer not registered fails the background test.
- Swift: `xcodebuild test` on the simulator, 8/8. Kotlin: `./gradlew :ouo11y_flutter:testDebugUnitTest` in `example/android`, 6/6.
- On the simulator against the stack, read back from Loki:
  - batching: `session.start` and three taps delivered through the isolates;
  - retries: with the `otel-collector` service stopped, two taps were retried five times (waits 0.2, 0.6, 3.7, 4.9, 11.3 s), then delivered by the next scheduled retry once it was started, stamped when they happened;
  - C11.1: two taps with the collector stopped were written to `Application Support/ouo/flutter/otlp`, the app was killed (`simctl terminate`), the collector started, the app relaunched from the simulator; the new run sent them under the killed session and emptied the folder; the folder carries `com.apple.metadata:com_apple_backup_excludeItem`;
  - background: sent to the background 300 ms after `session.start`, the SDK sent it in 41 ms inside iOS background task 8 (read from the simulator's `log stream`);
  - device: `session.start` carries `device_model_identifier=iPhone18,3` (the simulator's `SIMULATOR_MODEL_IDENTIFIER`), `os_version=26.1`, `os_name=iOS`, `device_manufacturer=Apple`, `ouo_device_simulator=true`.

## What is left

- **Batch 4, sessions**: session manager, `session.end` and its reasons, inactivity, maximum duration and background timeout, `session.previous_id`, the session persisted across restarts, no session on a background launch (LIF-13), sampling with RN's hash and salts.
- **Batch 5**: errors, screens, network spans with `traceparent` and `baggage`, `app.lifecycle` events (the observer of step 4 is where they go), the rest of the API (`shutdown`, `setUser`, `setConsent`, ...), REC-8 truncation, ERR-7 drop counts, ERR-6 self-disable.
- **Batch 6**: the shop example on the demo backend, a trace in Tempo, the session in the plugin, the Android emulator (cleartext to `10.0.2.2` in the debug manifest, `INTERNET` in the main manifest).
- Before a PR: an `ouo-env` env instead of the raw stack, a CI job for the package, the Flutter column of the `docs/specs/mobile-sdk.md` matrix, a review session.

## Questions for the maintainer

Questions 1 to 6 are in the [batch 2 summary](2026-11-30-w10-flutter-batch-2.md#questions-for-the-maintainer). New:

7. Retry waits: the 5 min cap of RN and the spec (TRN-7), not the 30 s of `sdk/ios`; and `Retry-After` as a minimum (`sdk/ios`), not a replacement (RN), so a server answering `Retry-After: 0` meets a growing backoff. Fine?
8. `WidgetsFlutterBinding.ensureInitialized()` inside `Ouo.init`, so `init` can run first in `main()`. Fine for an SDK?
9. iOS `os.version`: `26.1` here and in RN (`UIDevice.systemVersion`), `26.1.0` in `OuoSDK` (`operatingSystemVersion`): the same version shows as two values across SDKs.

## What the next session must know

- `xcodebuild test` shuts the simulator down when it ends: boot it again (`xcrun simctl boot <udid>`). Maestro could not reach the simulator after that reboot ("Device became unreachable during deviceInfo"); `xcrun simctl launch` and `simctl spawn <udid> log stream --predicate 'eventMessage CONTAINS "[ouo]"'` replaced it. `simctl launch --console-pty` prints nothing when it has no terminal.
- `session_id` is Loki structured metadata, not a label: `{service_name="flutter-example"} | session_id="<id>"`.
- `./gradlew --stop` stops every daemon of that Gradle version on the machine, not only this run's.
- The `Ouo` tests start `TestWidgetsFlutterBinding` and set `HttpOverrides.global = null` ([kb](../../../kb/client-sdk-flutter/testing.md)); each test gets its own storage directory through `Ouo.storageDirectoryForTesting`.
- Nothing this run started is running; the compose stack was running before and still is. The staging area still holds no unrelated files; `package-lock.json` (npm `"peer": true` annotations) and two `.gradle/` cache folders stay uncommitted on purpose.
