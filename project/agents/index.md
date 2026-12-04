# Agents

One folder per agent or team. Each folder has `index.md`, `tracker.md` and `summaries/`. Reports are HTML under `reports/` inside the folder. All of it lives under `project/` (ADR-0010).

| Agent | Owns | Phase |
|---|---|---|
| [orchestrator](orchestrator/) | phase planning, hand-offs, PRs, this index | all |
| [platform-infra](platform-infra/) | `deploy/` (compose, collector, Grafana provisioning) | 1 |
| [backend-demo](backend-demo/) | `examples/backend` (Go API with OTel; removed 2026-12-04, GC10) | 1, retired |
| [sdk-browser](sdk-browser/) | `sdk/browser` | 2 |
| [web-demo](web-demo/) | `examples/ouo-web` (removed 2026-12-04, GC10) | 2, retired |
| [rum-api](rum-api/) | `services/rum-api` (removed 2026-12-04, #208) | 3, retired |
| [grafana-plugin](grafana-plugin/) | `plugins/ouo11y-rum-app` (removed 2026-12-04, #208) | 4, retired |
| [sdk-react-native](sdk-react-native/) | `sdk/react-native`, `examples/ouo-mobile` | 5 |
| [qa](qa/) | end-to-end verification, `project/reports/` (its e2e scenario was removed 2026-12-04, #208) | 6, retired |
| [ios-replay](ios-replay/) | `sdk/ios`, Expo module in `sdk/react-native` (`ios/`, `android/`, `src/replay.ts`), replay in `examples/ouo-mobile` | 7 |
| [fast-tracked](fast-tracked/) | `examples/quickstarts` standalone apps (its `examples/fast-tracked` guides were removed 2026-12-04, checklist GC6); `examples/quickstarts` removed 2026-12-04, GC10 | docs, retired |
| [collector](collector/) | `collector/` custom distribution (ocb), rate limit processor (the replay receiver and exporter were removed 2026-12-04, #208), `deploy/compose/collector/` config and htpasswd | 8a |
| [helm](helm/) | `deploy/helm` Kubernetes chart and kind verification | 8a |
| [release](release/) | versioning, changelogs, package publishing workflows, upgrade procedure (`.github/`, `CHANGELOG.md`, package manifests) | 8a |
| [rum-api-retirement](rum-api-retirement/) | debug files and erasure out of rum-api: Muninn sections 13 and 14, `libs/ouo-go` `symbolicate` / `erase` / `ouo-erase`, the `sdk/sourcemaps` upload (ADR-0026) | post-MVP |
| [sentry-demo](sentry-demo/) | `examples/sentry-mobile` (Expo iOS app with `@sentry/react-native`, `ouo.rum.mode` rollout switch to `@ouo11y/react-native`, journey driver, envelope capture for the Sentry bridge); since batch 2 also the three examples' journeys, `verify` scripts and `examples/tools` (trace-continuity checks) (all removed 2026-12-04, GC10) | ADR-0008, retired |
| [benchmark](benchmark/) | device-cost benchmark ouo vs Sentry (B3): `examples/sentry-mobile/scripts/perf/`, `.github/workflows/benchmark.yml`, `project/reports/benchmarks/`, `docs/benchmarks.md`; iPhone run N22 (harness and workflow removed 2026-12-04, GC10) | B3, retired |
| [mobile-sdk-research](mobile-sdk-research/) | `project/kb-archive/mobile-sdk-research/` research on Sentry, PostHog, Luciq and the field (RUM, replay techniques, wire size, footprint methods, OTel, feature matrix) for phases 10 and 13 | research |
| [mobile-sdk](mobile-sdk/) | the ouo mobile SDK roadmap W1–W10 ([roadmap](../kb-archive/mobile-sdk-research/roadmap.md)): its ADRs (0014, 0015, 0016), the spec `docs/specs/mobile-sdk.md` and its conformance suite `tests/e2e/mobile/`, the sessions that build it, and the package code they write (`sdk/ios`, the Expo module and JS of `sdk/react-native`, the rum-api and plugin pieces a package needs) | W1–W10 |
| [web-sdk-research](web-sdk-research/) | `project/kb-archive/web-sdk-research/` research on Sentry, Datadog, PostHog, Faro and the OTel-shaped vendors, the replay specialists and the field on the web (RUM, replay, bundle and wire cost measured on one page, OTel, 25-vendor matrix), ouo's web stack today, and the web roadmap (WB1–WB10) | research |
| [otel-data-models](otel-data-models/) | Step 1 of the post-MVP plan: `project/kb/opentelemetry/`, explaining OTel logs, traces, metrics and OTLP from primary sources | post-MVP step 1 |
| [rum-semconv](rum-semconv/) | Step 2 of the post-MVP plan: `project/kb/opentelemetry/rum-semantic-conventions/`, on RUM conventions, predictions, and which signals are events or spans | post-MVP step 2 |
| [sdk-spec](sdk-spec/) | Step 3 of the post-MVP plan: the draft SDK spec, `project/kb/opentelemetry/rum-semantic-conventions/sdk-spec.md` | post-MVP step 3 |
| [sdk-features](sdk-features/) | Step 4 of the post-MVP plan: `project/kb/client-sdk-features/`, the feature catalog, vendor comparison, target list and spec gaps | post-MVP step 4 |
| [sdk-state](sdk-state/) | Step 5 of the post-MVP plan: `project/kb/client-sdk-state/`, the SDKs' spec compliance, gaps against Sentry and measured overhead, with the harnesses in `measure/` | post-MVP step 5 |
| [sdk-safety](sdk-safety/) | The golden rule, "the app must not pay for the SDK's failures": `project/kb/client-sdk-safety/`, checklist, incidents, SDK grades and spec proposal | before post-MVP step 7 |
| [vendor-research](vendor-research/) | Step 6 of the post-MVP plan: `project/kb/vendor-internals/`, Sentry, Datadog and PostHog internals (SDKs, wire formats, storage, read APIs) and the capture demos (Datadog and PostHog harnesses removed 2026-12-04, GC5; pinned at `8cc1a3fc` in the kb) | post-MVP step 6 |
| [session-replay](session-replay/) | Session replay internals and borrowing recorders: `project/kb/session-replay/`; the Sentry iOS recorder spike, with its harness in `measure/` | post-MVP |
| [muninn-design](muninn-design/) | Step 8 design of the post-MVP plan: ADR-0019, `docs/specs/muninn.md` and `project/kb/muninn/`, the Collector to Muninn replay path | post-MVP step 8 (design) |
| [muninn-build](muninn-build/) | Muninn, the replay store (`services/muninn`), and the spec-wire Collector config that feeds it (`tests/e2e/muninn/`; its `config.muninn.yaml` and `compose.muninn.yaml` became the default stack in #208), from the ADR-0019 design | post-MVP step 8 |
| [plugin-bff](plugin-bff/) | Generic libraries for clients' own plugins (ADR-0025): `libs/ouo-go` (Loki and Muninn readers, optional `redact` and `oidc`), `libs/ouo-kit` (`@ouo11y/kit` replay player), `project/kb/plugin/` | post-MVP step 9 |
| [beta-cleanup](beta-cleanup/) | Paid-beta clean-up (GC) and the paid-beta checklist: removes what Muninn, `libs/` and the spec-built SDKs superseded (checklist section 1) | paid beta |
| [beta-demo](beta-demo/) | The beta demo: OpenTelemetry Demo on ouo, every feature end to end (`examples/otel-demo/`, `project/kb/demo/`) | beta |

Folders for agents that have not run yet are created by the orchestrator when the phase starts.
