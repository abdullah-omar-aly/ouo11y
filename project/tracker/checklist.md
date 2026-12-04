# Work checklist: paid beta

Rewritten on 2026-12-04 for the paid beta by the beta-cleanup session (summary: [2026-12-04-checklist-and-gc.md](../agents/beta-cleanup/summaries/2026-12-04-checklist-and-gc.md)). The MVP-era list, with every item's run log, is in git history: `git show 8cc1a3fc:project/tracker/checklist.md`. What it closed or dropped, and why, is in [Closed by this rewrite](#closed-by-this-rewrite).

**This file is the one place to pick work from.** Ids are kept from the old list (A = bridge parity, B = founder backlog, G = SDK gap, N = new, Q = QA); new items continue at N93; clean-up items are GC1 to GC9. Agent trackers stay run logs. Items marked **[founder]** need an answer or an account from the founder. Business material (pricing, plans, clients, pitch) is not tracked here: it lives in `ouo11y/company`.

The beta stack is: SDKs on the client SDK spec (`@ouo11y/browser` 0.4, `@ouo11y/react-native` 0.4, `sdk/ios`, `sdk/android`), `ouo-collector` (with the Sentry bridge) on the spec wire, Muninn for replays ([ADR-0019](../../docs/adr/0019-collector-to-muninn.md)), Loki / Tempo / Mimir, and the libraries `libs/ouo-go` and `@ouo11y/kit` from which each client builds its own Grafana plugin ([ADR-0025](../../docs/adr/0025-generic-libs-clients-own-plugin-and-access.md)). rum-api and the MVP plugin are gone once GC1 merges.

## Workstreams and order

Clean-up first, so the docs and the demo never describe code that is about to be deleted. Then the four streams run in parallel:

| Stream | Section | Session (2026-12-04) |
|---|---|---|
| Clean-up (GC) | [1](#1-clean-up-gc) | beta-cleanup |
| Kit update | [2](#2-kit-ouo11ykit) | beta-kit |
| Demo | [3](#3-demo) | beta-demo |
| SDK releases | [4](#4-sdk-releases) | not started |
| Website and docs | [5](#5-website-and-docs) | not started |
| Sentry bridge | [6](#6-sentry-bridge) | between streams |
| Platform and operations | [7](#7-platform-and-operations) | between streams |

## 1. Clean-up (GC)

Goal: nothing in the tree, CI or releases that the beta stack does not use. Decisions that touch what a client deployment may still run go to the founder first (shared note `beta-cleanup-gc-decisions.md`, 2026-12-04). Published images, tags, GitHub releases and chart versions are never deleted: a deployment pinned to them keeps running.

- [x] GC1 [2026-12-04, merged as d0ced8a7] Remove rum-api, the MVP plugin and the MVP replay path: PR [#208](https://github.com/ouo11y/ouo11y/pull/208) (`services/rum-api`, `plugins/ouo11y-rum-app`, `ouoreplay` receiver and exporter, images `rum-api` and `grafana`, their release-please components, CI jobs, compose / Helm / VM pieces, rum-api e2e suites, plugin-only quickstarts; Muninn becomes the default replay path). Closes N8, N11, N28, N30 (old), N41's rum-api part, N90. Green, in review (reviewer session `review-208`). No client deployment runs rum-api or the MVP plugin (founder, 2026-12-04): ready for the founder's merge after its review.
- [x] GC2 Close release PRs [#203](https://github.com/ouo11y/ouo11y/pull/203) (rum-api 0.7.0) and [#204](https://github.com/ouo11y/ouo11y/pull/204) (plugin 0.11.0) once GC1 merges; check release-please does not reopen them. [2026-12-04: both closed with their branches; release-please no longer lists the components]
- [x] GC3 Close the stale, conflicting PRs written before the SDK rebuilds or made obsolete by GC1, each idea kept below as an item: #148 (browser retries, done in 0.4), #150 (native suite CI, suite deleted), #152 (N93), #159 (browser consent, done in 0.4), #163 (N104), #164 (N102), #166 (N94), #167 (N103), #214 (bridge next to Muninn, the default stack after GC1). Done 2026-12-04 on the founder's yes, each with a comment naming its item.
- [x] GC4 Delete merged and abandoned remote branches (list in the shared note); keep `claude/plugin-bff-player-3a00ee` (#189) and `claude/clearance-idp-groups-f56458` (#191), which ADR-0025 keeps for the record. Done 2026-12-04 on the founder's yes: 27 branches deleted (names and last SHAs in the [summary](../agents/beta-cleanup/summaries/2026-12-04-checklist-and-gc.md)), none used by a running session or an open PR; `claude/plugin-bff-full` kept as reference for the demo plugin.
- [x] GC5 Delete the vendor-research capture harnesses `examples/datadog-capture` and `examples/posthog-capture`: not product examples; the findings stay in `project/kb/vendor-internals/`. Approved and done 2026-12-04 (`chore: remove MVP onboarding and vendor capture harnesses, archive MVP trackers`).
- [x] GC6 Delete the MVP onboarding that describes rum-api and replay to `:4319`: `examples/fast-tracked/` and `examples/quickstarts/tiny-shop` (`@ouo11y/browser` ^0.2.1). Replacement is N116 (quickstart series, #207). Approved and done 2026-12-04, same PR as GC5.
- [x] GC7 `docs/` after GC1: `docs/MVP.md` goes with GC1; `docs/operations/{existing-lgtm,upgrade,data-lifecycle}.md` keep a removal banner over a rum-api body: rewrite each for the Muninn stack or cut it to what is true; `docs/index.md`, `docs/compatibility.md` and `docs/specs/{sentry-bridge,mobile-vitals}.md` rows that name rum-api endpoints. Done 2026-12-04: the three operations pages rewritten for Muninn, `ouo-erase` and `ouo-go`; the rum-api sections of `sentry-bridge.md` (status, section 10 wiring, section 11, verification) and `mobile-vitals.md` (sections 4, 7, 8) replaced; re-verification on the current stack is N119.
- [x] GC8 Archive `project/tracker/mvp.md` and `project/tracker/roadmap.md` (phases 8 to 14 are replaced by this list) under `project/tracker/archive/` (approved 2026-12-04, in GC5's commit); mark retired agents (rum-api, grafana-plugin, web-demo, qa, collector's replay receiver) in `project/agents/index.md`, folders kept as history. Done 2026-12-04: rum-api, grafana-plugin and qa marked retired, the collector row updated; web-demo stays (it owns `examples/ouo-web`, still a demo app).
- [ ] GC9 `project/kb-archive/` entries whose subject is deleted code (rum-api config, the plugin, the video player, the ingest gateway, the e2e scenario, the upgrade rehearsal, Loki / Tempo session queries of rum-api): delete them with a line in its index; `docs/adr-archive/` stays whole (it is the record, and AGENTS.md links into it).
- [ ] GC10 Delete all of `examples/` (backend, kit-player, ouo-ios, ouo-mobile, ouo-web, quickstarts, sentry-mobile, sentry-web, tools), the demo backend in compose / VM / ouo-env, CI job `examples` (the browser SDK's Playwright suite moves to job `browser-e2e`), the Expo-module step of job `android`, workflow `benchmark.yml`. Founder 2026-12-04: "All old examples can go we will write our own from scratch". Closes N91 and N100. PR `chore(examples)!: delete the old examples`.
- [ ] GC11 Sentry bridge: `replay_wire` defaults to `muninn`, `legacy` removed (its `ouoreplay` exporter went with GC1).
- [ ] GC12 Env Grafanas still list the MVP plugin `ouo11y-rum-app` (kept `grafana-data` volume from before GC1): `ouo-env up` removes it.
- [ ] GC13 CI coverage lost with GC10, to bring back with the new examples or the local-test redesign: the React Native Kotlin module (`sdk/react-native/android`) compiled in a host app's Gradle build (job `android` now covers only `sdk/android`), the bridge and React Native SDK against a live stack, the web journey in three browsers, the device-cost benchmark.

## 2. Kit (`@ouo11y/kit`)

`@ouo11y/kit` 0.2.0 plays `rrweb/2` and `ouo-video/1` replays from Muninn; seekable players with shared controls since #227.

- [ ] N95 Kit update: bring the replay player built for a pilot client into `@ouo11y/kit` (generic, no client code or name), with its tests and README; then release.
- [ ] N96 Release kit 0.3.0: PR [#228](https://github.com/ouo11y/ouo11y/pull/228) (release-please), after N95 if N95 is part of it.
- [ ] N97 A minimal "your own plugin" example built on `libs/ouo-go` + `@ouo11y/kit` (the reference the demo and clients copy), replacing the MVP plugin as the thing a new client starts from.

## 3. Demo

- [ ] N98 Full demo: the OpenTelemetry Demo running on the ouo stack (collector, Muninn, Loki / Tempo / Mimir) with `@ouo11y/browser` in its frontend, plus the mobile apps (React Native, and native iOS / Android once released), traces joined from device to backend, replays playing through a demo plugin built on N97.
- [ ] N99 Where the hosted demo runs and who can reach it. **[founder]** (was B8's open question)
- [x] N100 [closed by GC10: examples removed] Keep `examples/{ouo-web,ouo-mobile,ouo-ios,sentry-mobile,backend}` and their CI journey + `verify` (Loki, Tempo, Muninn checks after GC1) green; drop any example the full demo makes redundant.

## 4. SDK releases

Every SDK follows the client SDK spec and the golden rule (the app never pays for the SDK's failures, `project/kb/client-sdk-safety/`). Shared first:

- [ ] N101 Mobile conformance suite on the beta stack: the React Native, native iOS and Android suites were deleted with GC1 because they read rum-api; rewrite the checks against Loki, Tempo and Muninn, then run them in CI (was N78, N85).
- [ ] N105 Native replay uploaders in `sdk/ios` (`OuoReplayCore/ChunkUploader.swift`) and `sdk/android` (`replay-core/ChunkUploader.kt`) still post to `:4319/v1/replay/chunks`, which GC1 removes: move them to OTLP `/v1/logs` (`ouo.replay.chunk`, as React Native 0.4 does). Blocks the iOS and Android releases.
- [ ] B3 Device-cost benchmark ouo vs latest stable Sentry per SDK release, regression blocks the release (`docs/benchmarks.md`, `benchmark.yml`; #206 measures ouo replay over OTLP). **[founder]** approve the gate thresholds. Phone time stays within the budget in `docs/benchmarks.md`.
- [ ] N50 Mobile replay bytes about 2× Sentry's at matched quality (JPEG frames): compare with `pixel/video` (React Native 0.4) and decide the default per platform.
- [ ] N94 User and session attributes (`setUser({ id, attributes })`, `setAttributes`, `removeAttribute`) and OTA bundle identity in every SDK (from #166, minus its rum-api and plugin parts).

### Browser (`@ouo11y/browser` 0.4.1, npm)

- [ ] N93 Replay recorder from `@rrweb/record` only (the recorder without the replayer: 77 to 22 KB gzip measured in #152 on 0.3).
- [ ] N44 Beacons without a proxy: `sendBeacon` cannot send `Authorization`; decide how the collector accepts the public credential for beacons, then wire `transport.beacon`.
- [ ] N106 Opt-in visitor id (`enduser.pseudo.id`) across visits: PR [#217](https://github.com/ouo11y/ouo11y/pull/217), review and merge or close.
- [ ] N26 Tracked limits, not blocking: OTel JS logs API still 0.x (pinned), browser semconv in development, no async context without zone.js, no OTel replay standard, OTel Browser SIG SDK pre-1.0.

### React Native (`@ouo11y/react-native` 0.4.0, npm)

- [ ] N82 Feedback frame: `rum.feedback({ screenshot: true })` asks the native recorder for a `feedback` frame (iOS has `frameForFeedback()` since N76), checked by C10.1.
- [ ] N102 Bare (non-Expo) React Native support (from #164: React Native 0.82 through `install-expo-modules`).
- [ ] N103 Rage and dead taps (from #167).

### Swift (`sdk/ios`, SwiftPM mirror `ouo11y-ios`)

- [ ] N107 Release ios 0.4.0: PR [#139](https://github.com/ouo11y/ouo11y/pull/139), after N105.
- [ ] N51 Replay capture holds the main thread about 2× Sentry's on a real iPhone (44–45 ms vs 22 ms per capture); W1's run-loop capture is measured on the simulator only; measure on the phone within the budget.
- [ ] N84 `Ouo.feedback` decides `ouo.feedback.screenshot` before touching the session, which may rotate it: touch first, then ask.
- [ ] N87 A session rotation can reuse replay seq 0 (`ChunkBuilder.sessionDidRotate` resets after JS switched the id): drop the reset, as Android did.
- [ ] N108 Swift test suite races on hosted macOS runners (CI runs it with `--no-parallel`): PR [#205](https://github.com/ouo11y/ouo11y/pull/205), rebase or redo.

### Kotlin (`sdk/android`)

- [ ] N109 Release pipeline: `sdk/android` is not a release-please component and is published nowhere; pick the channel (Maven Central or GitHub Packages), artifact ids, signing, and add it to `docs/releasing.md` and `docs/compatibility.md`. **[founder]** Maven Central namespace and signing key.
- [ ] N104 NDK native crashes from `ApplicationExitInfo` tombstones on Android 12+ (from #163).
- [ ] N110 R8 / ProGuard mapping ids, upload and retrace (ADR-0027): PR [#210](https://github.com/ouo11y/ouo11y/pull/210), rebase on GC1.
- [ ] N86 Android replay gaps: only the topmost full-screen window is captured; `TextureView` / `SurfaceView` masked whole; Compose masked whole with `maskText`.
- [ ] N92 Replay ends at the last draw before a crash on a still screen: close the open chunk at the crash time (C8.3).

### Flutter

- [ ] N111 Flutter SDK: none exists. Decide scope for the beta (spec subset, replay or not, which OTel Dart base) in an ADR before any code. **[founder]** in or out of the beta.

### Debug files CLI (`@ouo11y/sourcemaps`)

- [ ] N41 Publish `@ouo11y/sourcemaps` from release-please (PR [#209](https://github.com/ouo11y/ouo11y/pull/209)); a Vite / webpack plugin wrapping `inject` + `upload`; the symbolication e2e on simulators (PR [#211](https://github.com/ouo11y/ouo11y/pull/211)). The rum-api upload path of the old N41 is replaced by ADR-0026.

## 5. Website and docs

- [ ] N112 Website: product site with the docs, linked from the README; where it is built and hosted. **[founder]** domain and host.
- [ ] N113 User docs for the beta stack, one path from an empty machine to a replay in a plugin: install (compose, Helm, VM), each SDK, the Sentry bridge, debug files, erasure (`ouo-erase`), building your own plugin on `ouo-go` + kit. Starts from GC7's rewrite.
- [ ] N116 Quickstart series (stack, web, React Native, your own plugin): PR [#207](https://github.com/ouo11y/ouo11y/pull/207), rebase on GC1; replaces GC6's guides. `tiny-shop-otel` stays (no ouo SDK; check it after GC1).
- [x] N91 [closed by GC10: examples removed] `examples/ouo-web` builds only inside the workspace (`@types/node` hoisted): add it to its devDependencies.
- [ ] N114 Public repo hygiene: the repo is public since 2026-11-15; some PR descriptions and old refs still carry material that should not be public. List and edit or close them. **[founder]**
- [ ] N115 Replay explainers in open PRs [#178](https://github.com/ouo11y/ouo11y/pull/178) and [#179](https://github.com/ouo11y/ouo11y/pull/179): website material or close. **[founder]**

## 6. Sentry bridge

- [ ] N37 Every envelope item type per platform translated, kept raw or dropped and counted (matrix in `docs/specs/sentry-bridge.md`); gzip / deflate / br, header-only DSN auth, oversized and malformed envelopes, a real upstream 429, envelope-parser fuzzing.
- [ ] N38 React Native: the full `@sentry/react-native` surface on iOS and Android (feedback widget, attachments, profiling, Expo successors, Hermes source maps, release health aggregates).
- [ ] N39 Web: CORS on the bridge port or a documented tunnel, `sessions` aggregates, browser transactions and web vitals, framework packages, a `sentry-web` example with trace checks. rrweb replays reach Muninn since collector 0.7.0 (#221).
- [ ] N40 Native iOS (`sentry-cocoa` without React Native): golden journey, app hangs, watchdog terminations, MetricKit, attachments.
- [ ] B6 Android (`sentry-android` / `sentry-java`), last of the four.
- [ ] N53 A transaction can be translated before its session init (4 workers, no per-device order): shard by project + did or hold unresolved transactions; add a concurrent test.
- [ ] N117 Unproven mobile replays keyed by replay id, every replay outcome counted: PR [#226](https://github.com/ouo11y/ouo11y/pull/226), review and merge.
- [ ] N23 The bridge stamps `ouo.project.id=demo` whatever the install's project; the Helm chart has no Sentry bridge port or route.

## 7. Platform and operations

- [x] N118 [2026-12-04] Helm deploys Muninn: the chart is renamed `ouo11y` and public ([ADR-0029](../../docs/adr/0029-helm-chart-ouo11y.md)), runs Muninn on a PVC or S3 and points the collector at it; collector default 0.7.0. #161 (chart 0.3.0 of `ouo`) closed; release-please opens chart 0.3.0 of `ouo11y`. The replay-queue part moved to N120.
- [ ] N119 Re-verify on the Muninn stack what the operations pages last verified through rum-api (GC7): the existing-LGTM run (`docs/operations/existing-lgtm.md` section 9), a user erasure followed through Loki compaction and `tempo-cli redact`, S3 lifecycle rules on Muninn's tags (`data-lifecycle.md` section 6), an upgrade across two Muninn releases (`upgrade.md` section 7), and the bridge's replays in Muninn checked by `examples/sentry-mobile/scripts/verify-bridge.py` (it reads only Loki and Tempo today).
- [ ] N120 Helm: the collector's replay queue survives a pod restart by default (today an `emptyDir` unless `collector.replayQueue.persistence.enabled`, and one RWO claim cannot serve several replicas): a StatefulSet with a volume per pod, or document the trade-off.
- [ ] N29 Helm collector config authenticates with `basicauth/server` directly (no `ouoauth` counter, no `ouoratelimit` middleware) and has no `internal` project for the platform's own telemetry.
- [ ] N14 Token rotation: basicauth cannot overlap tokens while ADR-0007 promises an overlap. Deferred by the founder 2026-10-17.
- [ ] N27 `ouo-env`: every env builds the collector as `ouo/collector`, so one env's build re-tags another's image; give it a per-env name.
- [ ] 8b Leftovers: server-side session cap on OTLP at the collector; retention per signal and S3 lifecycle on a real cluster; masking proof and DPA material for the beta (the DPA text itself goes to `ouo11y/company`).
- [ ] 8c Self-observability dashboards, alert rules, backup / restore drill, runbook.
- [ ] 8a exit criterion: someone other than the founder installs from the docs on fresh Kubernetes and a fresh VM, resolves a staged incident, verifies retention and erasure, restores from backup.
- [ ] B4 Releases from CI for every component: done for npm (trusted publishing), images, chart, iOS mirror. Left: Android (N109), the grafana.com org is no longer needed after GC1. **[founder]** source maps in SDK tarballs.
- [ ] B7 Supply chain: **[founder]** install the Renovate app; the disclosure address in `SECURITY.md`.

## 8. Later (after the beta)

- [ ] Release health (version comparison, regression alerts) and a public benchmark site against other RUM tools.
- [ ] Scale and multi-project: shared state for the Sentry bridge (one replica today, `docs/sentry-bridge-deployment.md`), Muninn tenancy.
- [ ] Our cloud (hosted ouo).
- [ ] AI investigation experiment.

## Founder decisions waiting

1. GC1 to GC6: answered yes on 2026-12-04 (no client deployment runs rum-api or the MVP plugin); the founder merged GC1 on 2026-12-04.
2. Hosted demo location (N99), website domain and host (N112).
3. Flutter in or out of the beta (N111); Android channel and signing (N109).
4. Benchmark gate thresholds (B3); Renovate app and disclosure address (B7); source maps in tarballs (B4).
5. Old stopped compose projects' volumes (`ouo-8a`, `ouo-sb`, `ouo-taps`, `ouo-cmp`, `ouo-flags`): keep or delete (was B2).

## Closed by this rewrite

Done (code on `main`): post-MVP Steps 7 web (#182, browser 0.4), 8 Muninn (#185), 9 libraries (#192), 9b `ouo-go` readers (#196), ADR-0026 debug files and erasure (#197), ADR-0028 bridge mirrors (#213), Sentry replays on the Muninn wire (#221), React Native 0.4 on ADR-0021 (#183, #184); N36 and its parts (superseded by the browser rebuild); N88 (browser 0.4 retries only 429 and 502–504); N13, N15, N16 (old docs drift, now GC7 / N113), N18, N19, N21, N24, N25, N29 quickstart, N31, N46 to N49, N52, N54, N55, N75 to N77, N79, N81, N83, N89, Q2, A1 to A11, C1 to C8, B1, B5, G1 to G6, 8a VM and upgrade runs, N3, N4, N5, N12.

Closed by GC1: N8, N11, N28, N30 (compose images path), the old N30 (Viewer delete, plugin gone), N80 (rum-api upload tokens in Helm), N90, Q1's remaining parts (rum-api timeline, web `crash_count`), the rum-api line of "Later", the plugin's `Select` to `Combobox`.

Dropped as obsolete: N7 and N9 (the MVP `ouo.rum.mode` rollout, rebuilt SDKs), N22 (iPhone run of the MVP capture; the open part is N51), N85 and N78 (suites deleted; N101), B2 (built; only the volumes question is left, above), N20 (the repo went public on 2026-11-15 by a different route; the hygiene left is N114), N17 (platform list: now section 4), B8 and 8d (business material, `ouo11y/company`), the old phases 9 to 14 (section 8).
