# Beta demo plan (for founder approval)

Goal: one demo that shows every ouo feature end to end, on any mobile stack, and feeds the website and docs. Research: [OTel Demo 3.1.0 findings](../../kb/demo/otel-demo/otel-demo-3.1.0.md), [feature map](../../kb/demo/otel-demo/feature-map.md). Status 2026-12-04: the founder chose a narrower round (the shop, both SDKs, a load test, a Grafana plugin on `ouo-go` and kit); see [tracker.md](tracker.md). The rest of this plan stays as the backlog.

## What the research found

- The OpenTelemetry Demo **does** ship an Expo / React Native app (`src/react-native-app`, Expo 57, RN 0.86.3, the same versions as our `examples/ouo-mobile`). It sends traces only and already propagates `traceparent`. Pin **3.1.0** (2026-09-18).
- No Swift, Kotlin or Flutter client exists in it.
- ouo can show almost every feature on web, RN and Swift. Three gaps: **Kotlin** (no standalone Android SDK, only replay and signals modules), **Flutter** (no SDK), and **the read side** (after the clean-up there is no UI for sessions, funnels, health and replay in this repo; client zero does not exist yet).

## Build (after approval)

Everything under `examples/otel-demo/`, one PR per step, each reviewed by its own session.

1. **Shop on ouo.** A pinned fetch of OTel Demo 3.1.0 (script, not vendored code), run with `compose.yaml` (core) plus our extras: their collector exports traces, logs and metrics to the env's `ouo-collector`; `compose.observability.yaml` is left out (ouo's Loki, Tempo, Mimir and Grafana replace it, about 4.2 GB for the shop). `ouo-env up <env> --muninn` for our side; a wrapper starts both and prints the URLs.
2. **Web on `@ouo11y/browser`.** A patch replaces `FrontendTracer.ts`, replay on, source maps uploaded at build. Locust's Playwright users then make real RUM sessions with replays.
3. **RN app on `@ouo11y/react-native`.** A patch replaces `hooks/useTracer.ts`, replay `pixel/video` (the only mobile format kit plays today), a chaos screen and a feedback form. A build flag makes the **Sentry flavour** (`@sentry/react-native` to the bridge with passthrough), so "keep Sentry" is shown on the same shop.
4. **Swift client** (sub-session): a thin SwiftUI shop on `/api/*` with `OuoSDK`.
5. **Traffic and walk-through.** One script: Locust on, flags flipped on a schedule (`imageSlowLoad`, `paymentFailure`, `cartFailure`, `productCatalogFailure`), scripted simulator journeys for RN and Swift (iOS Simulator; Android emulator for RN). A README that walks every row of the feature map, with the gaps listed as gaps.

## Decisions I need from you

1. **Read side**: where do sessions, funnels, health and replay show up? (a) a small viewer under `examples/otel-demo/viewer` (Go on `ouo-go` + React on `@ouo11y/kit`), recommended: fastest, and it doubles as client zero's seed; (b) client zero as a Grafana app plugin in its own repo first, then the demo; (c) Grafana Explore only, no funnels, health or replay on screen.
2. **Kotlin**: (a) list as a gap until the standalone Android SDK exists, recommended; (b) a thin app with `opentelemetry-android` plus `OuoReplay`, labelled as partial.
3. **Flutter**: listed as a gap (no SDK). No client built.
4. **Timing**: start step 1 now on `main`, or wait until the clean-up PR (rum-api and plugin removal) merges so the env is the post-MVP stack only. Recommended: build now with `--muninn` and touch nothing MVP-era.
