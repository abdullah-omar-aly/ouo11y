# Every ouo feature and where the beta demo shows it

Which ouo features exist on `main` at `8cc1a3fc` (2026-12-04), which client of the demo shows each one, and what cannot be shown yet. Read with [the OTel Demo findings](otel-demo-3.1.0.md). "Gap" means the SDK or piece is missing: the demo records it and does not fake it.

## Clients and the SDK each one runs

| Client | Stack | ouo SDK | State |
|---|---|---|---|
| Shop web frontend | Next.js (OTel Demo `src/frontend`) | `@ouo11y/browser` 0.4.x replaces `FrontendTracer.ts` | Buildable |
| Shop mobile app | Expo / RN (OTel Demo `src/react-native-app`) | `@ouo11y/react-native` 0.4.0 replaces `hooks/useTracer.ts` | Buildable (Expo 57, RN 0.86.3 like `examples/ouo-mobile`) |
| Shop mobile app, Sentry flavour | same app, `@sentry/react-native` | none: Sentry SDK to the collector's Sentry bridge | Buildable (bridge + passthrough, ADR-0028) |
| Swift client | new thin SwiftUI app on `/api/*` | `OuoSDK` (`sdk/ios`, `Ouo.start`) | Buildable |
| Kotlin client | new thin Android app on `/api/*` | **Gap**: `sdk/android` has replay and signals modules consumed by the RN SDK, no standalone entry point or exporter (W9 part 2). Only `OuoReplay` could run on its own | Partial at best |
| Flutter client | new thin app | **Gap**: no ouo Flutter SDK | Not shown |
| Shop backend | OTel Demo services, their collector | none: OTel SDKs; their collector exports to ouo-collector | Buildable |

## Features

| Feature | Where the demo shows it | Read side | State |
|---|---|---|---|
| Sessions (start, rotation, end reasons, `device.id`, user) | every ouo client; Locust's Playwright users create real web sessions | `ouo-go` `Loki.ListSessions`, `SessionEvents` | Shown |
| Page views / screens, taps and clicks | web navigation; RN `navigationStateListener` with expo-router; SwiftUI `.ouoScreen` | session timeline | Shown |
| Errors: handled, unhandled, console | web: `cartFailure`, `productCatalogFailure`; mobile: the same flags through `/api/*` | session events, Loki | Shown |
| Crashes, hangs, terminations | RN (JS fatal + native `OuoCrash`), Swift (`OuoSDK`); a demo-only chaos screen in each app triggers them | session events, `session.end` reason `crash` | Shown; Kotlin gap |
| Web vitals (TTFB, FCP, LCP, CLS, INP) | `imageSlowLoad` makes LCP bad on product cards | `ouo-go` `Loki.SessionVitals`, Mimir | Shown |
| Mobile vitals (app start, slow / frozen frames, TTID) | RN and Swift clients | `Loki.SessionVitals` | Shown; Kotlin gap |
| Network spans and **trace continuity** tap → backend | traceparent from every client through Envoy, frontend, checkout, payment, … into Tempo; `paymentFailure` gives a red trace behind a user-visible error | `ouo-go` `Tempo.SessionTraces`, Grafana Explore on Tempo | Shown (web, RN, Swift, Sentry flavour) |
| Session replay, web (`rrweb/2`) | web frontend, real and Locust browser sessions | Muninn → `@ouo11y/kit` `RrwebPlayer` | Shown |
| Session replay, mobile (`ouo-video/1`) | RN and Swift with `replay.mode: "pixel/video"` | Muninn → kit `VideoPlayer` | Shown. `pixel/frames` (`ouo-frames/3`) is stored but **not playable** in kit yet: the demo uses video |
| Replay from the Sentry bridge | Sentry flavour of the RN app (Sentry mobile replay) | Muninn (`ouo-video/1`, collector 0.7.0) → kit | Shown |
| Masking and never-record screens | checkout card fields masked; `emitRawPii` flag for the redaction story | replay; `ouo-go/redact` on reads | Shown |
| Feedback with screenshot | "Report a problem" on the cart screen (RN, Swift), web form | session events, replay seek | Shown (web: to verify the 0.4 API) |
| Funnels | home → product → add to cart → checkout → order, across web and mobile | `ouo-go` `Loki.Funnel`, `FunnelDropped` | Shown |
| Session health % | crashed / errored / healthy across all clients while flags flip | `ouo-go` `Loki.Health` | Shown |
| Source maps | web: the Next.js build uploads maps with `@ouo11y/sourcemaps`; stack resolved with `ouo-go/symbolicate` | symbolicated stacks | Web shown; **RN Hermes debug ids open** (checklist N41): to verify, else gap |
| iOS crash symbolication (dSYM) | Swift client Release build | `ouo-go/symbolicate`, Muninn debug files (ADR-0026) | To verify |
| Sentry bridge, keep-Sentry path | Sentry flavour: same shop, same dashboards, Sentry upstream kept by `passthrough_upstream` | as for ouo clients | Shown |
| Consent, sampling | a consent toggle in each app's settings | absence of data | Shown (light) |
| Offline delivery | mobile: airplane mode on the simulator, then back | late but complete session | Shown (mobile) |
| Erasure | `ouo-erase` on one demo user | Loki and Muninn without that user | Shown (CLI) |
| Backend logs and metrics in the same stack | OTel Demo services via their collector | Grafana Explore on Loki / Mimir | Shown |

## The read side: what shows the data

After the clean-up removes `services/rum-api` and `plugins/ouo11y-rum-app`, the repository has **no product UI**: ADR-0025 gives clients their own plugin, and the demo "client zero" lives outside this repository and does not exist yet (no repo under the `ouo11y` org). Grafana Explore shows raw Loki, Tempo and Mimir data, but sessions, funnels, health % and replay need a frontend on `ouo-go` and `@ouo11y/kit`. This is the demo's biggest gap and a founder decision.
