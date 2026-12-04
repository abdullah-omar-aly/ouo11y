# 2026-12-04: the OTel Demo shop on ouo, both SDKs, load test

The founder's brief for this round: run the OpenTelemetry Demo, put its web frontend on `@ouo11y/browser` and its React Native app on `@ouo11y/react-native`, load test it, and build a Grafana plugin on `ouo-go` and kit. The plugin was built by its own session (PR #236, reviewed and agreed, waiting for the founder). Minikube was optional; this round runs on Docker Compose through `ouo-env`.

## Done

- `examples/otel-demo/`: `scripts/shop.sh` fetches OTel Demo 3.1.0 (pinned commit) into a git-ignored `upstream/`, applies `patches/*.patch` (only the ones not yet in the tree), builds the patched frontend image and starts the core `compose.yaml` with `shop/compose.ouo.yaml`. The shop's collector exports to the env's ouo-collector, and Envoy routes `/ouo/` to ouo-collector (first-party ingest). The demo's own observability stack is not started.
- `patches/frontend.patch`: `@ouo11y/browser` 0.4.1 (`init` with replay, session baggage, `setUser` (the API gateway's baggage Proxy removed), `trackNavigation` with the Next.js route template, `recordException` on failed API calls); the Envoy route.
- `patches/react-native-app.patch`: `@ouo11y/react-native` 0.4.0 (`initRUM`, `pixel/video` replay, `RUMProvider`, expo-router navigation, `captureError`); the OTel web packages removed; Expo 57.0.26 and the UIScene config plugin for iOS 27.
- `patches/load-generator.patch`: a Playwright `browse_and_checkout` task.
- `scripts/mobile.sh`: Release build of the app in the iOS Simulator.
- `scripts/loadtest.py`: staged Locust load with flag flips, samples ouo-collector's own metrics from Mimir and container stats, counts what arrived in Loki, writes `loadtest.{html,json}` (default `examples/otel-demo/reports/`, git-ignored; this run used `--out project/agents/beta-demo/reports`).
- kb: [running-it-on-ouo.md](../../../kb/demo/otel-demo/running-it-on-ouo.md), [load-test-2026-12-04.md](../../../kb/demo/otel-demo/load-test-2026-12-04.md).

## Verified, and how

- Web session `4ef575723c88c5e70eb92640150b54d0` (browser on the host): its events in Loki, `ouo.view.name` on records after a soft navigation, the `rrweb/2` replay in Muninn, and the Place Order trace in Tempo (47 spans, 12 services) found by TraceQL on `span.session.id`.
- RN session `03ef7b3506b444ff825bacd2ab936d14` (simulator `ouo-beta-demo`, Release build): `session.start`, `ouo.app.start`, screens, taps, `http.request`, jank, lifecycle, the `ouo-video/1` replay in Muninn, and the checkout trace from `react-native-app` to `payment`.
- Load test (18 min, 10 → 30 → 60 users with flag flips): ouo-collector peaked at about 660 spans/s and 220 log records/s with 0 refused and empty queues; 365 sessions, 24 exceptions, 440 replay chunks arrived. Details in the kb entry; the HTML report is [reports/loadtest.html](../reports/loadtest.html).

## Dependencies added

Only inside the upstream patches (the shop's own `package.json` files), not in this repo's workspaces: `@ouo11y/browser` 0.4.1 in the frontend and `@ouo11y/react-native` 0.4.0 in the app, because putting the shop on ouo's SDKs is the point of the demo. The app's Expo packages moved to 57.0.26 because 57.0.20 lacks `ExpoAppSceneDelegate`, which iOS 27 needs.

## Left

- Kubernetes (minikube or kind) with `deploy/helm/ouo` and the upstream `opentelemetry-demo` chart.
- Swift client, the Sentry flavour of the RN app; Kotlin and Flutter once their SDKs exist.
- `ouo-go` `Loki.Health` over all services times out on this Loki (the 12 backend services' logs are in the same streams' selector); pick one service in the plugin until it is fixed.
- An idle RN app on an error screen sent 150 video chunks in about 20 minutes: worth a look against the overhead budget.

## Next agent

- Locust: restart the `load-generator` container before a run (`loadtest.py` does); a stop and a new start in the same process hang the Playwright users.
- Edit under `examples/otel-demo/upstream/src`, then `scripts/patches.sh`; never reset `upstream/`.

## Running now

- ouo env `beta-demo`: http://grafana.beta-demo.ouo.localhost (admin / testing567). Stop with `deploy/envs/ouo-env down beta-demo`.
- Shop compose project `otel-shop`: http://localhost:8080. Stop with `examples/otel-demo/scripts/shop.sh down --env beta-demo`.
- Simulator `ouo-beta-demo` (UDID 1922DEA9-3351-4FD8-82F2-F429626355DE) with the app installed.
