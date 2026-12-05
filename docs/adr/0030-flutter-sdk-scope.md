# ADR-0030 Flutter SDK: Dart owns the pipeline, a preview without replay for the beta

Status: proposed (2026-12-05, W10 Flutter session). Decision 1, whether Flutter is in the beta, is the founder's ([checklist N111](../../project/tracker/checklist.md)); the pub.dev publisher in decision 6 needs the founder's account.

## Context

ouo has no Flutter SDK. N111 asks for an ADR on its scope before any code: which part of the spec, replay or not, and which OpenTelemetry Dart base. The [roadmap](../../project/kb-archive/mobile-sdk-research/roadmap.md) (W10, 2026-10-29) put Flutter last, with Dart capturing the screen and the native halves doing chunking, upload, crashes and vitals. Two things changed since: [ADR-0021](0021-react-native-sdk-keep-and-extend.md) moved React Native's session, queue and exporter into JavaScript, and the conformance suites went with rum-api (checklist N101).

To answer N111 with evidence instead of guesses, a prototype was written on a contributor fork, as three stacked pull requests that wait for this ADR (branches `flutter/first-event`, `flutter/delivery`, `flutter/sessions`; summaries in `project/agents/mobile-sdk/summaries/`, W10 batches 2 to 4):

- the first event over OTLP/JSON with gzip, `Ouo.init` that never throws;
- delivery: batching, retries (C11.3), a disk outbox that survives a kill (C11.1), a flush inside an iOS background task;
- sessions by [session-lifecycle.md](../specs/session-lifecycle.md): the end rules, the session saved across launches, `session.previous_id`, sampling with React Native's hash, touches and lifecycle as activity.

It has 120 Dart tests and was checked on an iOS simulator against the compose stack, read back from Loki. Android has native unit tests and no device run yet.

What Flutter imposes: the app is one drawn surface, so a native view walk sees no widgets. Taps, screens, Dart errors and replay masking can only come from Dart. Native crashes, hangs and OS vitals can only come from native code.

## Decision

1. **In the beta as a preview, without replay** (founder). The package ships as `0.x`, called a preview on pub.dev and in the docs: fewer capabilities than the other mobile SDKs, and its API may change between minor versions, with breaking changes listed in the changelog.
2. **The preview covers**, by the capabilities of [mobile-sdk.md](../specs/mobile-sdk.md):

   | In the preview | After the beta |
   |---|---|
   | C1 sessions and lifecycle | C2 native crashes (C2.2, C2.3) |
   | C2 Dart errors (`FlutterError.onError`, `PlatformDispatcher.onError`, handled errors; C2.1) | C3 hangs and terminations |
   | C5 network: HTTP spans with `traceparent` | C4 vitals |
   | C6 interactions | C8 replay |
   | C7 screens and navigation | C10 feedback |
   | C9 span and log API | C12 cost (benchmarks) |
   | C11 delivery | |

   The preview also has the spec's safety rules: every call guarded, configuration that never throws, drop counting and self-disable, truncation, consent, `setUser`, `shutdown`.
3. **No OpenTelemetry Dart SDK in the app; OTLP written by hand**, as `sdk/ios` does. [ADR-0016](../adr-archive/0016-opentelemetry-in-process.md) already says OTel-native means the wire and the names, not the reference library in every process. What a mobile SDK needs (spec sessions, a disk outbox that survives a kill, the retry rules, the shared sampling hash) is in neither Dart library and would be written anyway. If customers ask to see ouo's spans in their own Dart tracer, an opt-in bridge comes then, on whichever Dart SDK OpenTelemetry has adopted.
4. **Dart owns the session, the telemetry queue and the exporter**, as JavaScript does in ADR-0021 decision 2. The native half of the plugin does only what Dart cannot: today the storage folder (excluded from backups), device information and the iOS background task; later the crash, hang and vitals reports, which Dart sends at the next launch under the saved session, and replay encoding. That later work reuses the code of `sdk/ios` and `sdk/android`; how the plugin links it is decided when it starts.
5. **The same wire and records as React Native and iOS**: OTLP/HTTP JSON with gzip for logs and traces (mobile-sdk.md C11), the spec's event and attribute names, `ouo.platform = mobile`, `ouo.sdk.name = ouo11y_flutter`. Readers (`libs/ouo-go`, plugins) need no Flutter case. Where the draft SDK spec and the normative one differ (protobuf on mobile, the activity save interval), Flutter follows the normative spec and moves when the other SDKs move.
6. **Package and release.** The plugin lives in `sdk/flutter/ouo11y_flutter`, not `sdk/flutter`: Flutter's Swift Package Manager integration needs the folder named after the package, and a package cannot be named `flutter`. One package (no federated plugin), pub name `ouo11y_flutter`, iOS 15 and Android API 24 and up. It becomes a release-please component (`flutter`, release type `dart`) and is published to pub.dev from its tag by a release workflow, without a stored token (pub.dev's automated publishing from GitHub Actions). The founder creates the pub.dev verified publisher, on a domain the organisation owns.
7. **Replay after the beta: Dart captures, native encodes.** Dart takes the frame (`RenderRepaintBoundary.toImage`) and masks it by walking the `Element` tree; the native halves chunk, encode and queue it in the format the other mobile SDKs send at that time ([mobile-replay.md](../specs/mobile-replay.md) already says Flutter emits the same contract; [ADR-0019](0019-collector-to-muninn.md) for the route). Sentry, Datadog and OpenReplay split Flutter replay the same way ([kb](../../project/kb-archive/mobile-sdk-research/sentry-react-native-flutter.md)).
8. **Checked without the shared suite until N101 rebuilds it.** CI runs the Dart analyzer and tests (job `flutter`); the Swift and Kotlin unit tests run by hand until CI has runners for them. Every work package is checked on an iOS simulator and an Android emulator against an `ouo-env` env, read back from Loki and Tempo, and recorded in its summary. When N101 rebuilds the suite, Flutter gets the same check ids and its column in the mobile-sdk.md matrix.

## Consequences

- Flutter apps get sessions, taps, screens, Dart errors, network spans and traces in the beta. A crash in Swift or Kotlin code is not reported, and there is no replay; the docs say so.
- ouo owns a few hundred lines of OTLP/JSON in Dart and follows semantic convention changes by hand, as on iOS. The shared sampling vectors and the same check ids keep the three pipelines (JavaScript, Swift, Dart) in step.
- Session rules now live in JavaScript, Swift and Dart. Where they differ, the spec decides and all three change.
- The prototype's three pull requests land after this ADR, in order, each reviewed as [ADR-0013](../adr-archive/0013-session-to-session-review.md) says.
- A preview API can change; customers pin a minor version.

## Alternatives considered

- **Out of the beta.** Flutter ships after it. The beta keeps four SDKs; Flutter prospects wait and the prototype idles. The founder's call (decision 1).
- **Replay in the beta.** Puts the hardest part (Dart capture, masking proof, native encoding on two platforms) on the beta's critical path, and the beta's masking proof would need a Flutter section.
- **Wrap the native SDKs**, Dart calling `OuoSDK` and `sdk/android` over a platform channel, as Embrace's Flutter SDK does, and Sentry's for sessions and native crashes. One pipeline per platform for native and Flutter apps. Not now: `sdk/android` has no session or transport layer yet (ADR-0016 and ADR-0017 put it on opentelemetry-android, not built), every Dart event would cross the channel, and Flutter's own signals start in Dart anyway. Worth reopening once native Android has its pipeline.
- **An OpenTelemetry Dart SDK** (pub.dev, read 2026-12-05). Workiva's `opentelemetry` is renamed `opentelemetry_wk`, and its documentation lists logs as unimplemented. `dartastic_opentelemetry` has logs and an OTLP/HTTP protobuf exporter, is at 0.12.0 stable and 1.1.0 beta, and is being proposed to the CNCF as the official Dart SDK; it describes no disk buffer or retry for offline use. Either would add a dependency and still leave sessions, the outbox and the retry rules to ouo.
- **The folder `sdk/flutter`**, as the roadmap's lane named it. Swift Package Manager cannot resolve the plugin there (decision 6).
