# Compatibility matrix

Which versions of the ouo components work together. One row per **release line** (major.minor;
patches never change a contract). The release check (`.github/workflows/release-check.yml`, on
every release PR) reads the two tables below with `.github/scripts/compat-check.mjs` and fails
when:

- a component's version in `.github/release-please/manifest.json` has no line here and no earlier
  line of the same major (a new minor without its own row is held to the newest earlier row, with
  a warning: add its row when the line needs something new; a new major always needs its row);
- a "needs" bound names a version newer than the current version of that component;
- the replay `schema_version` values below differ from what the code accepts and emits;
- a Helm chart default image tag is newer than the released image.

It then starts the stack from the release PR's head and runs
`deploy/scripts/wait-ready.sh` and `deploy/scripts/smoke.sh`: collector and Muninn at their newest lines, together.

Policy for bumps is in [`releasing.md`](releasing.md); the upgrade order in
[`operations/upgrade.md`](operations/upgrade.md).

## Release lines

`>= x.y.z` is a minimum; `-` means no dependency. SDKs talk only to the collector (ADR-0007).

<!-- compat:lines -->
| Component | Line | Needs collector | Needs Grafana | Replay | Notes |
|---|---|---|---|---|---|
| browser | 0.4 | >= 0.2.0 | - | `rrweb/2` as `ouo.replay.chunk` log records (OTLP protobuf) on `/v1/logs` | rebuilt on the client SDK spec `0.1.0-draft` ([ADR-0020](adr/0020-web-sdk-rebuilt-on-the-spec.md)): new API (`init`, `recordEvent`, ...) and the spec's wire names, so it is a breaking upgrade from 0.3. Replay chunks reach Muninn through a Collector running `deploy/compose/collector/config.yaml` (scope `ouo.replay` routed to Muninn) |
| browser | 0.3 | >= 0.2.0 | - | rrweb (no `schema_version`) | gzip OTLP and replay with retry and an offline store; its replay endpoint (`replayEndpoint`) has no receiver on the current stack |
| browser | 0.2 | >= 0.2.0 | - | rrweb (no `schema_version`) | HTTP Basic project credentials on OTLP and replay; 0.1.x posted unauthenticated; its replay endpoint has no receiver on the current stack |
| react-native | 0.4 | >= 0.2.0 | - | `ouo-frames/3` and `ouo-video/1` as `ouo.replay.chunk` log records (OTLP protobuf) on `/v1/logs`, ended by `ouo.replay.ended` | failure isolation, consent, `beforeSend`, bypass sampling and the spec API ([ADR-0021](adr/0021-react-native-sdk-keep-and-extend.md) step A), so it is a breaking upgrade from 0.3: `session.id` is 32 lowercase hex, session baggage is opt-in, query values in recorded URLs are redacted, timeouts below 60 s are clamped. Replay chunks are stored in Muninn >= 0.1.0 by a Collector running `deploy/compose/collector/config.yaml`. The separate replay endpoint (`replayEndpoint`) is gone |
| react-native | 0.3 | >= 0.5.0 | - | frames, schema 2 | iOS replay tiles (schema 2), offline OTLP outbox, feedback, readable steps; vendors the `sdk/ios` Swift sources of its release commit through CocoaPods; its replay endpoint has no receiver on the current stack |
| react-native | 0.2 | >= 0.2.0 | - | frames, schema 1 | vendors the `sdk/ios` Swift sources through CocoaPods; its replay endpoint has no receiver on the current stack |
| ios | 0.3 | >= 0.5.0 | - | frames, schema 2 | first mirrored release; `OuoSDK` for native apps (sessions, screens, taps, OTLP logs and traces, network, crashes, hangs, vitals, feedback); its replay endpoint has no receiver on the current stack |
| ios | 0.2 | >= 0.2.0 | - | frames, schema 1 | its replay endpoint has no receiver on the current stack |
| collector | 0.8 | - | - | accepts schema <= 2 | not released yet. Sentry bridge: replays are always Muninn chunks; `replay_wire` accepts only `muninn` or nothing, and a config with `replay_wire: legacy` (the old default, read only by the removed rum-api) fails validation. Configs that set nothing now get Muninn chunks instead of `kind: "video"` JSON, so route scope `ouo.replay` to Muninn as `deploy/compose/collector/config.yaml` does |
| collector | 0.7 | - | - | accepts schema <= 2 | Sentry bridge `replay_wire: muninn`: Sentry replays as Muninn chunks (`rrweb/2` for browser recordings, `ouo-video/1` for mobile video) for a Collector that routes scope `ouo.replay` to Muninn >= 0.1.0 ([spec 9d](specs/sentry-bridge.md)); the current `deploy/compose/collector/config.yaml` sets it |
| collector | 0.6 | - | - | accepts schema <= 2 | first release with `file_storage` (runs the current `deploy/compose/collector/config.yaml`); Sentry bridge `mirrors` and `passthrough_upstream` for production DSNs ([ADR-0028](adr/0028-sentry-bridge-mirrors-and-passthrough.md)), the request's `X-Forwarded-For` reaches `ouoratelimit`; React Native replay over OTLP (`pixel/frames`, `pixel/video`, ADR-0021). 0.6.1: a numeric Sentry `user.id` no longer drops the event |
| collector | 0.5 | - | - | accepts schema <= 2 | frames schema 2 checked at the edge, Sentry `feedback` / `user_report` as `feedback` records; has no `file_storage`, so it cannot run the current `deploy/compose/collector/config.yaml` (needs >= 0.6.0) |
| collector | 0.4 | - | - | accepts schema <= 1 | `ouo.rum.mode` on bridged data |
| muninn | 0.1 | - | - | stores any `ouo.replay.format` opaquely (`rrweb/2`, `ouo-frames/3`, `ouo-video/1`, `ouo-wireframe/1`) | the replay store ([ADR-0019](adr/0019-collector-to-muninn.md), [spec](specs/muninn.md)); fed by a Collector running `deploy/compose/collector/config.yaml`, which needs the `file_storage` extension (ouo-collector >= 0.6.0, or any contrib Collector) |
| muninn | 0.2 | - | - | stores any `ouo.replay.format` opaquely (`rrweb/2`, `ouo-frames/3`, `ouo-video/1`, `ouo-wireframe/1`) | adds debug files and erasure ([ADR-0026](adr/0026-debug-files-and-erasure-without-rum-api.md), [spec](specs/muninn.md)): a public, write-only upload route checked by a per-project upload token (source maps and dSYM slices, write-once), private reads, project delete and create-only audit entries behind `auth.admin_token`. Breaking: `@ouo11y/sourcemaps` uploads here, and erasure runs through `ouo-erase` (`libs/ouo-go`). Same Collector config as 0.1 |
| kit | 0.3 | - | - | plays `rrweb/2` and `ouo-video/1`; names `ouo-frames/3` and `ouo-wireframe/1` as stored, not playable | seekable players with one control bar and marks; `rrweb/2` plays on `@rrweb/replay` as chunks arrive, so the host bundler must handle its `style.css` (breaking: `RrwebPlayer` takes `feed`, `onTime` gets offset and epoch ms); `recordedActivity`/`activityMarks` read the Sentry browser SDK's breadcrumbs and spans from an `rrweb/2` recording; `chunkCache`. Same CSP (`media-src blob:`), Muninn >= 0.1.0 manifest and React >= 18 as 0.2 |
| kit | 0.2 | - | - | plays `rrweb/2` and `ouo-video/1`; names `ouo-frames/3` and `ouo-wireframe/1` as stored, not playable | `ouo-video/1` plays in a paused `<video>` stepped frame by frame from an object URL, so the host page's CSP must allow `media-src blob:`; plays a Muninn >= 0.1.0 manifest; React >= 18 |
| kit | 0.1 | - | - | plays `rrweb/2`; names `ouo-frames/3`, `ouo-video/1` and `ouo-wireframe/1` as stored, not playable | `@ouo11y/kit` ([ADR-0025](adr/0025-generic-libs-clients-own-plugin-and-access.md)): the replay player for a client's own frontend; it plays a Muninn >= 0.1.0 manifest (spec 7.2) with chunks fetched by the caller; React >= 18 |
| chart | 0.3 | >= 0.7.0 | - | - | renamed `ouo11y` and public ([ADR-0029](adr/0029-helm-chart-ouo11y.md)): `oci://ghcr.io/ouo11y/charts/ouo11y`; deploys Muninn 0.2 by default (filesystem PVC, or S3 for several replicas) and points the collector at it; defaults to collector 0.7.0. No in-place upgrade from chart `ouo` 0.2: install as a new release; Kubernetes >= 1.25 |
| chart | 0.2 | >= 0.5.0 | - | - | first published chart; defaults to collector 0.5.0, which cannot run its own collector config (needs `file_storage`); package deleted 2026-12-04; roll forward only, no rollback to chart 0.1.x; Kubernetes >= 1.25 |
| chart | 0.1 | >= 0.3.0 | - | - | defaults to the collector 0.3.0 line; Kubernetes >= 1.25 |

## Replay schema

The replay chunk `schema_version` ([`specs/mobile-replay.md`](specs/mobile-replay.md)) is one
integer across the platform. Raising it is a breaking change for stored data (Muninn minor bump,
upgrade note in [`operations/upgrade.md`](operations/upgrade.md), section 4).

<!-- compat:schema -->
| Where | schema_version | Source |
|---|---|---|
| iOS and React Native emit (frames) | 2 | `sdk/ios/Sources/OuoReplayCore/Models.swift` |

## Sentry SDKs through the bridge

Which Sentry SDK versions the `ouosentry` bridge (collector) is tested against
([`specs/sentry-bridge.md`](specs/sentry-bridge.md), checklist N3). Each captured version has a golden
journey in `collector/receiver/ouosentryreceiver/testdata/golden/ios-rn-<version>/` and a row in
`versions_test.go`: launch, navigation, network calls, a shop round, errors, 40 s background, native
crash, relaunch, captured from the former `examples/sentry-mobile` app (removed 2026-12-04) on the iOS 27 simulator. Client setup:
[`sentry-client-setup.md`](sentry-client-setup.md).

| `@sentry/react-native` | sentry-cocoa | Status | Notes |
|---|---|---|---|
| 8.30.0 to 8.32.0 (current major; 8.30.0 and 8.32.0 captured) | 9.30.1, 9.31.0 | **supported** | Everything in the spec: sessions, errors and native crashes, transactions with `http.client` spans, backend traces with `propagateTraceparent`, video replay with touches, logs, breadcrumbs, mobile vitals (app start, TTID, frames, stalls) |
| 7.11.0 (the Expo SDK 57 default) | 8.58.0 | **partial, upgrade to 8.x** | Sessions, errors, the native crash (`EXC_BREAKPOINT` instead of `EXC_BAD_ACCESS`), replay, logs and navigation are translated. Under Expo 57 (React Native 0.86) the SDK traces no `fetch`: no `http.client` spans, no `traceparent`, so no backend correlation and no failed-request records. It sends no app start, reports TTID in days (dropped) and stamps transactions hours in the past, so their spans fall outside their sessions. These are what the SDK sends; the bridge cannot repair them |
| other 8.x | 9.x | expected to work | Same envelope format; capture a golden journey before relying on it |
| 7.x other than 7.11.0, older majors | | untested | Only if a client runs one (founder decision 2026-10-17) |

Not built yet (medium term, checklist N3 and B6): native `sentry-cocoa` apps without React Native,
and `sentry-java` / `sentry-android` (no Android envelope or replay has been captured). Browser SDKs
are out of scope: the bridge has no CORS and does not translate rrweb replays.

A new SDK version is supported once its journey is captured (a React Native app on that SDK, with
`collector/tools/sentrytap` between the app and the bridge), committed under
`testdata/golden/ios-rn-<version>/journey`, and given a row in `versions_test.go`.

## Rules of thumb

- Upgrade the collector and Muninn before the SDKs. An SDK one minor **behind** the collector
  is supported; an SDK **ahead** of it is not.
- The chart pins image versions; a chart release never points at an image that is not tagged.
- Released together and verified: the release trains table in [`CHANGELOG.md`](../CHANGELOG.md).
