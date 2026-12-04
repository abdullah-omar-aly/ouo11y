# ouo11y

*Open Unified Observability.* Say "oh-you-oh-eleven-why", or **"ouo"** for short; always written
lowercase ([ADR-0009](docs/adr-archive/0009-org-and-product-naming.md)).

OpenTelemetry-native Real User Monitoring. Browser, React Native and iOS SDKs emit sessions, errors,
traces and replay through an OpenTelemetry Collector into Loki, Tempo and Mimir; replay chunks and
debug files go to Muninn, ouo's replay store ([ADR-0019](docs/adr/0019-collector-to-muninn.md)).
Clients build their own Grafana plugin on the generic libraries in `libs/` (`ouo-go`,
`@ouo11y/kit`; [ADR-0025](docs/adr/0025-generic-libs-clients-own-plugin-and-access.md)).

Status: the MVP is done; rum-api, the MVP Grafana plugin and the MVP replay path were removed by #208
(merged 2026-12-04). Current work:
[`project/tracker/checklist.md`](project/tracker/checklist.md).

## Prerequisites

- Docker with Compose v2
- Node 24 and npm (npm workspaces)
- Go 1.26 (only to run the Go tests; the services build inside Docker)

## Quickstart

Only want to run the stack, without the source? Copy
[`deploy/compose/quickstart.yaml`](deploy/compose/quickstart.yaml) into an empty folder and
`docker compose up -d` (released images, public on ghcr.io so no `docker login`; all config
inlined). From a clone:

```bash
# 1. the platform: Grafana, Loki, Tempo, Mimir, OTel Collector, Muninn + MinIO
cp deploy/compose/.env.example deploy/compose/.env    # edit the OUO_*_PORT values if ports collide
docker compose -f deploy/compose/compose.yaml up -d --build
deploy/scripts/wait-ready.sh

# 2. the SDKs
npm install
npm run -w sdk/browser build
npm run -w sdk/react-native build
```

Open Grafana at `http://localhost:${OUO_GRAFANA_PORT:-3000}` (admin / testing567) and use
Explore on Loki and Tempo.

Check the pipeline:

```bash
deploy/scripts/e2e.sh                                # exit 0 = every assertion passed
deploy/scripts/smoke.sh                              # 1 trace, 1 log, 1 metric round trip
```

Unit tests: `npm run -w sdk/browser test`, `npm run -w sdk/react-native test`,
`cd services/muninn && go test ./...`, `cd libs/ouo-go && go test ./...`.

## Where things live

| Path | What |
|---|---|
| `sdk/browser`, `sdk/react-native`, `sdk/ios` | the SDKs (`@ouo11y/browser`, `@ouo11y/react-native`, `OuoReplay`) |
| `collector/` | `ouo-collector`, the OpenTelemetry Collector distribution that is the only ingest (replay, Sentry bridge, rate limit) |
| `services/muninn` | Muninn, the replay and debug-file store (Go) |
| `libs/` | `ouo-go` (Go) and `@ouo11y/kit`, generic libraries for a client's own plugin |
| `deploy/` | `compose/` local stack and configs, `helm/` chart, `vm/` single-VM install, `envs/` named local environments (`ouo-env`), `images/`, `scripts/` |
| `examples/` | demo apps: [`otel-demo`](examples/otel-demo/README.md), the OpenTelemetry Demo on ouo with the browser and React Native SDKs |
| `tests/e2e` | `muninn/`, the Muninn end-to-end check |
| `docs/` | user-facing docs: [vision](docs/VISION.md), [specs](docs/specs/), [ADRs](docs/adr/README.md), [operations](docs/operations/index.md), [releasing](docs/releasing.md) ([index](docs/index.md)) |
| `project/` | how the project is run, not shipped: `agents/` (one folder per agent), `kb/` (knowledge base), `kb-archive/` (MVP-era knowledge base), `tracker/` ([checklist](project/tracker/checklist.md) and phase trackers), `reports/` (HTML verification reports) |

Working in this repository: read `AGENTS.md` first.
