# 2026-11-30 W10 Flutter batch 2: the first event from Dart

Branch `feat/flutter-sdk` on a contributor fork, not pushed, no PR yet. Package `sdk/flutter/ouo11y_flutter` (pub name `ouo11y_flutter`). Stack: the raw compose stack (`deploy/compose/compose.yaml` + `compose.muninn.yaml`), not an `ouo-env` env (see the last section). Simulator: iPhone 17, iOS 26.1 (33AC9BBC-B203-4C0C-B807-D0546FCEEDE9).

The plan follows the React Native SDK: sessions, records and transport in Dart; the native halves (W10 in the [roadmap](../../../kb-archive/mobile-sdk-research/roadmap.md)) come later for device info, crashes, vitals and replay.

## What was done

- **Layout.** The plugin lives in `sdk/flutter/ouo11y_flutter`, not in `sdk/flutter` (the roadmap's lane E folder): Flutter's SwiftPM integration needs the plugin folder named after the package, and a package cannot be named `flutter` ([kb](../../../kb/client-sdk-flutter/swiftpm-plugin-folder-name.md)). The template's platform interface and method channel were removed (one package, no federated plugin); the native template classes stay for the device-info call.
- **`lib/src/otlp_json.dart`**: OTLP/JSON encoded by hand, as `sdk/ios` `OTLP.swift` does (ADR-0016): attributes sorted by key, int64 and nanosecond times as decimal strings, `eventName` only on events; null, lists, maps, NaN and objects are left out without calling `toString()` (as RN `primitiveAttributes`).
- **`lib/src/transport/otlp_log_exporter.dart`**: one request, gzip with `content-encoding: gzip` (C11, C11.2), the Basic credential, a 15 s timeout that aborts the request (`http.AbortableRequest`); never throws (status 0 for no answer); reads `Retry-After` and `partialSuccess` rejections, as RN `transport/send.ts`.
- **`lib/src/ouo.dart`**: `Ouo.init`, `Ouo.recordEvent`, `Ouo.getSessionId`, every call guarded (API-1, ERR-1). `init` checks its options without throwing (CFG-1: bad endpoint, empty or `:` project id, empty token or service name leave the SDK off with a `debug` diagnostic), ignores a second call (LIF-1), makes a UUID v4 hex `session.id` (SES-1) and sends `session.start` with `ouo.session.started_at` and `ouo.session.sample_rate` (1.0 until sampling). Every event has `eventName` and the `event.name` attribute, `session.id`, `ouo.platform`, `service.version` (the SDK's values win). `recordEvent` adds `ouo.event.custom = true` and drops reserved names (API-3). Options are flat as in `OuoConfig.swift` (`serviceName`, `serviceVersion`, `environment` default `production`).
- **Resource** (`lib/src/telemetry/resource.dart`): `service.*`, `deployment.environment.name`, `ouo.platform`, `ouo.sdk.name` = `ouo11y_flutter`, `ouo.sdk.version`, `os.name`. Scope name and version = SDK name and version (`lib/src/version.dart`), as RN and iOS.
- **Example app**: `Ouo.init` in `main()` (service `flutter-example`, environment `local`, `debug: kDebugMode`), a Send event button, the session id on screen. Dev credential as defaults, overridable with `--dart-define` (`OUO_ENDPOINT`, `OUO_PROJECT_ID`, `OUO_PROJECT_TOKEN`, `OUO_ENV`), as `examples/ouo-mobile/app.config.ts`. `Info.plist`: `NSAppTransportSecurity` / `NSAllowsLocalNetworking`.
- **Dependencies**: `http` (Dart team's client; abortable requests give a real timeout; used by the exporter only). Removed `plugin_platform_interface` (template, unused).

## Verified, and how

- `flutter analyze`: no issues. `flutter test`: 26 tests (encoder 6, exporter 10, `Ouo` 10) against an in-process fake collector (`test/support/fake_collector.dart`): gzip body and headers, `Retry-After`, partial rejections, timeout abort, refused connection, use after close, invalid configurations, reserved names, a second `init`, a collector that is down. Example widget test: the button works before `init`.
- The exporter against the real collector from the host (a scratch Dart script): 200 with the dev credential, 401 with a wrong token; in Loki `event_name`, `scope_name=ouo11y_flutter`, `scope_version`, `ouo_project_id=demo`.
- The example on the simulator: `flutter run`, Maestro tapped Send event twice; Loki `{service_name="flutter-example"}` holds `session.start` and two `button.tapped` with the on-screen `session_id`, `ouo_event_custom=true`, `count` 1 and 2, `os_name=iOS`, `ouo_sdk_name=ouo11y_flutter`.
- The layout: scratch copies with `flutter build ios --config-only --simulator` and `xcodebuild -resolvePackageDependencies`: the plugin at `sdk/flutter` fails, at `sdk/flutter/ouo11y_flutter` it resolves.

## What is left

- **12b, device info from native**: `os.version`, `device.model.identifier`, `device.manufacturer`, `ouo.device.simulator`, iPadOS. Moved after the batch 3 queue: `init` must not wait for the channel (LIF-2), so records need a queue that holds them until the resource is known. Dart cannot read them (`Platform.operatingSystemVersion` on Android is the Linux kernel's).
- **Batch 3, transport**: batching, encoding and gzip off the UI isolate, retries (429, 502–504, `Retry-After`; any other answer final, C11.3), the disk outbox (5 MB, 500 requests, no age, C11), flush on background and `Ouo.flush()`.
- **Batch 4, sessions**: session manager, timeouts, `session.previous_id`, no session on a background launch (LIF-13), sampling with RN's hash and salts.
- **Batch 5**: errors, screens, network spans with `traceparent` and `baggage`, lifecycle, the rest of the API (`shutdown`, `flush`, `setUser`, `setConsent`, ...), REC-8 truncation, ERR-7 drop counts, ERR-6 self-disable.
- **Batch 6**: the example as a shop on the demo backend, a trace in Tempo, the session in the plugin, the Android emulator (it needs cleartext to `10.0.2.2` in the debug manifest and `INTERNET` in the main manifest).
- Not touched: the Flutter column of the `docs/specs/mobile-sdk.md` matrix (no capability is complete), CI (no job builds the package).

## Questions for the maintainer

1. Folder `sdk/flutter/ouo11y_flutter` instead of `sdk/flutter`?
2. Session state in Dart (as React Native) or native: Dart today, because `sdk/android` has no session or transport layer and W10 gives the native halves chunking, upload, crash and vitals.
3. Encoding: `docs/specs/mobile-sdk.md` C11 says OTLP/HTTP JSON with gzip, the draft `sdk-spec.md` section 8.1 says protobuf on mobile. JSON is used, as RN and iOS.
4. Event name: both `eventName` (Muninn reads it) and the `event.name` attribute (Loki's `event_name`, which rum-api reads), as RN and iOS; the draft spec's REC-1 says not to set the attribute.
5. Background timeout: `mobile-sdk.md` C1 and `OuoConfig.swift` 30 s, RN and the draft spec 15 min.
6. Open from before this run: the Flutter replay format, what the conformance checks assert once rum-api is removed, the pub.dev package name (`ouo11y_flutter` is in `ouo.sdk.name` and the scope).

## What the next session must know

- Commands, from `sdk/flutter/ouo11y_flutter`: `flutter analyze && flutter test && (cd example && flutter test)`; on a simulator `cd example && flutter run -d <udid>`.
- This run used the raw compose stack the contributor had running, not `deploy/envs/ouo-env up <env>` as AGENTS.md asks; batch 6 should move to an env.
- Tests that use the fake collector are plain `test()`: `testWidgets` installs Flutter's mock `HttpClient`, which answers 400 to every request.
- The branch's staging area held `.gradle/` caches (under `examples/ouo-mobile/modules/ouo-chaos/android/` and `project/agents/sdk-state/measure/android/host/`) and a changed `package-lock.json` that are not part of this work: unstage them before committing.
