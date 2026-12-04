# The OpenTelemetry Demo on ouo

The OpenTelemetry Demo 3.1.0 ("Astronomy Shop": a multi-service backend, a Next.js frontend, an Expo / React Native app and a Locust load generator) running on the ouo stack:

- the shop's web frontend runs **`@ouo11y/browser`** 0.4.1 instead of its bare `WebTracerProvider`;
- its React Native app runs **`@ouo11y/react-native`** 0.4.0 instead of its web OTel tracer;
- its backend services keep their OTel SDKs; the shop's collector exports everything to **ouo-collector**;
- replays go to **Muninn**; the demo Grafana app plugin ([PR #236](https://github.com/ouo11y/ouo11y/pull/236), `examples/grafana-plugin`, on `ouo-go` and `@ouo11y/kit`) shows sessions, funnels, health, vitals and replays.

Research and the full feature map: [project/kb/demo/otel-demo/](../../project/kb/demo/otel-demo/index.md).

```
 browser (@ouo11y/browser) ─┐                    ┌─ /api/* ─> frontend (Next.js) ─> checkout, cart, payment, … ─┐
 Locust + Playwright ───────┼─> frontend-proxy ──┤                                                              │ OTLP
 RN app (@ouo11y/react-native) ┘   (Envoy :8080) └─ /ouo/*  ─┐                       shop otel-collector <──────┘
                                                             v                               │ OTLP + Basic auth
                                                      ouo-collector (ouo env) <──────────────┘
                                                        ├─ traces  -> Tempo
                                                        ├─ logs    -> Loki     (RUM events, backend logs, replay index)
                                                        ├─ metrics -> Mimir
                                                        └─ replay  -> Muninn   (rrweb/2 web, ouo-video/1 mobile)
```

The SDKs post to `/ouo` on the shop's own origin; Envoy forwards it to ouo-collector. That is the first-party ingest path (no CORS, harder for ad blockers), and one URL serves the browser on the host, the Playwright browsers inside Docker and the app in the simulator.

## Run it

Needs Docker with about 8 GB for the shop and the ouo env together, Node 24, and Xcode with an iOS 27 simulator for the app.

```bash
deploy/envs/ouo-env up beta-demo --muninn
```

```bash
examples/otel-demo/scripts/shop.sh up --env beta-demo
```

`shop.sh up` clones the OTel Demo at 3.1.0 into `examples/otel-demo/upstream/` (git-ignored), applies `patches/*.patch`, builds the patched frontend image and starts the core services with `shop/compose.ouo.yaml`. The demo's own observability stack (Jaeger, Prometheus, OpenSearch, Grafana) is not started: ouo replaces it.

| What | Where |
|---|---|
| Shop | http://localhost:8080 |
| Locust | http://localhost:8080/loadgen/ |
| Feature flags | http://localhost:8080/feature/ (or `scripts/shop.sh flag <name> <variant>`) |
| Grafana (Explore on Loki, Tempo, Mimir) | http://grafana.beta-demo.ouo.localhost, admin / testing567 |
| Demo plugin | see [PR #236](https://github.com/ouo11y/ouo11y/pull/236) |

The app, in the iOS Simulator:

```bash
examples/otel-demo/scripts/mobile.sh ios --device <simulator name or UDID>
```

Stop:

```bash
examples/otel-demo/scripts/shop.sh down
```

```bash
deploy/envs/ouo-env down beta-demo
```

## Walk-through

Every step below was checked on 2026-12-04 against env `beta-demo`. Queries use project `demo`.

1. **A web session.** Open the shop, open Roof Binoculars, add it to the cart, place the order. In Loki: `{ouo_project_id="demo", service_name="frontend-web"} | session_id="<id>"` shows `session.start`, `browser.navigation` (one per route; the records after it carry `ouo.view.name`, the route template, e.g. `/product/[productId]`), `browser.user_action.click`, `browser.web_vital`, `browser.navigation_timing` and `ouo.replay.chunk`. The session id is in the page's `localStorage` key `ouo.session`.
2. **Trace continuity.** The Place Order click is one trace: `frontend-web` `POST` → `frontend-proxy` → `frontend` `/api/checkout` → `checkout` → `cart`, `product-catalog`, `currency`, `shipping`, `quote`, `payment`, `email`, `flagd`. 47 spans over 12 services in Tempo; TraceQL `{ resource.service.name = "frontend-web" && span.session.id = "<id>" }` finds it from the session.
3. **Web replay.** Muninn holds the session's `rrweb/2` replay (`GET /api/v1/projects/demo/sessions/<id>/replays`); the plugin plays it with kit's `RrwebPlayer`.
4. **A mobile session.** In the app: Add to Cart on a product, the cart tab, Place Order. Loki, `service_name="react-native-app"`: `session.start`, `ouo.app.start`, `ouo.screen.display`, `navigation` (expo-router paths), `ui.tap`, `http.request`, `app.jank`, `app.lifecycle` and `ouo.replay.chunk`. The checkout trace goes from `react-native-app` to `payment` (47 spans, 12 services). The replay is `ouo-video/1` in Muninn, played by kit's `VideoPlayer`.
5. **Errors users see.** `scripts/shop.sh flag paymentFailure 50%` (or `cartFailure 25%`, `productCatalogFailure on`): failed API calls become handled `exception` events in the session (the patched `utils/Request.ts` in both clients), and the backend trace carries the error.
6. **Slow pages.** `scripts/shop.sh flag imageSlowLoad 5sec`: product images are delayed by Envoy fault injection, and LCP in `browser.web_vital` grows.
7. **Funnels, health, vitals.** The plugin's pages read them with `ouo-go`: e.g. funnel `page:/`, `page:/product/*`, `page:/cart`, `page:/cart/checkout/*` over web sessions; health % moves while the flags are on. Pick a service on the Health page (`frontend-web` or `react-native-app`): over all services, `ouo-go`'s `Loki.Health` selector also scans the 12 backend services' logs and times out on this Loki (answers in 0.5 s for one service; the fix belongs in `ouo-go`).
8. **Load.** `scripts/loadtest.py` below.

## Load test

```bash
examples/otel-demo/scripts/loadtest.py --env beta-demo
```

Stages of Locust users (default: 10 users 3 min; 30 users 5 min with `imageSlowLoad`; 60 users 5 min with `paymentFailure 50%` and `cartFailure`; 60 users 3 min recovered; stop), sampled every 30 s: Locust throughput, failures and p95; ouo-collector accepted and refused spans and log records, the Muninn replay queue and the collector's memory (its own metrics in Mimir, `job="ouo-collector"`); the shop collector's export queue; memory and CPU of the containers. At the end it counts what arrived in Loki (sessions, exceptions, web vitals, replay chunks) and writes `reports/loadtest.json` and a self-contained `reports/loadtest.html`. `--stages` takes `users:duration[:flag=variant+flag=variant],…`. The script restarts the `load-generator` container first: Locust's Playwright users hang when a test is stopped and started again in the same process. Results of the 2026-12-04 run: [load test](../../project/kb/demo/otel-demo/load-test-2026-12-04.md).

Locust's HTTP users exercise the backend; its Playwright users (weight 1 in 10) run real Chromium pages, so they are the ones that produce RUM sessions and replays. `browse_and_checkout` (added by `patches/load-generator.patch`) walks the whole funnel. The `POST /prompt` failures in Locust are the demo's AI agent, which is part of `compose.full.yaml` and not started here.

## What the patches change

| Patch | Files | Change |
|---|---|---|
| `frontend.patch` | `src/frontend` | `utils/telemetry/FrontendTracer.ts` calls `@ouo11y/browser` `init` (endpoint `/ouo`, replay on, `traceparent` and `baggage: session.id` on every same-origin request) and `setUser` with the shop's anonymous user id; `_app.tsx` names each view by its route template; `utils/Request.ts` reports a failed API call as a handled exception; the API gateway's baggage Proxy is removed (the SDK sends `baggage: session.id` with the RUM session's id and does not forward OTel context baggage) |
| | `src/frontend-proxy` | Envoy route `/ouo/` → ouo-collector |
| `react-native-app.patch` | `src/react-native-app` | `utils/rum.ts` calls `initRUM` (endpoint `<proxy>/ouo`, replay `pixel/video`, `traceparent` and `baggage` on `/api/` calls); `RUMProvider` and expo-router navigation in `app/_layout.tsx`; failed API calls reported; the OTel web packages and the baggage proxy removed; Expo 57.0.26 and the UIScene config plugin from `examples/ouo-mobile`, which iOS 27 needs |
| `load-generator.patch` | `src/load-generator` | a Playwright `browse_and_checkout` task |

Edit under `upstream/src`, then `scripts/patches.sh` writes the patches again. `shop.sh up` applies only the patches that are not in the tree yet and never resets it.

## Not shown

- **Swift, Kotlin and Flutter clients.** Out of this round's scope. Kotlin and Flutter have no standalone ouo SDK yet ([feature map](../../project/kb/demo/otel-demo/feature-map.md)).
- **Sentry bridge** on the shop: not wired in this round.
- **Kubernetes.** This round runs on Docker Compose through `ouo-env` (the AGENTS.md rule for local stacks). The ouo Helm chart (`deploy/helm/ouo`) and the upstream `opentelemetry-demo` Helm chart are the way to minikube or kind; not done yet.
