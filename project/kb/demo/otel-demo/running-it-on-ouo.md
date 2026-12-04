# Running the OTel Demo on ouo: what broke and what works

What running the OpenTelemetry Demo 3.1.0 on an ouo env (`ouo-env up <env> --muninn`) taught on 2026-12-04, with `@ouo11y/browser` 0.4.1 in its frontend and `@ouo11y/react-native` 0.4.0 in its Expo app. How to run it: [examples/otel-demo/README.md](../../../../examples/otel-demo/README.md).

## Traps

- **The upstream `.env` is not pinned.** At tag 3.1.0, `.env` says `DEMO_VERSION=latest` and `IMAGE_VERSION=3.0.0`: `docker compose up` pulls `ghcr.io/open-telemetry/demo:latest-*`. Set `DEMO_VERSION=3.1.0` (the `3.1.0-*` images exist).
- **`host.docker.internal` from Envoy fails.** With `extra_hosts: host.docker.internal:host-gateway` the container's `/etc/hosts` gets an IPv6 gateway address on this Docker Desktop, and Envoy (c-ares, `STRICT_DNS`) answers 503 to the published IPv4 port. Join the ouo env's network instead (`ouo-<env>_default`, external) and address the collector by container name, `ouo-<env>-otel-collector-1`: the shop has its own `otel-collector` service, which the plain service name would hit.
- **Compose relative paths in an override resolve against the project directory** (the upstream checkout with `--project-directory`), not the override file's folder. The override uses `${OUO_SHOP_DIR}` / `${OUO_UPSTREAM_DIR}`, exported by `shop.sh`.
- **Collector config lists replace, they do not merge.** The extras file must name every exporter of a pipeline (`[span_metrics, otlp_http/ouo]` for traces).
- **Docker ran out of network pools** ("all predefined address pools have been fully subnetted") with ~30 networks on the Mac. `deploy/envs/ouo-env gc` (merged or closed PRs only, volumes kept) freed enough. The shop adds one network.
- **Docker Hub timeouts** on `postgres:18.4` and the Envoy base image: retry; the Envoy image is not rebuilt (the released `3.1.0-frontend-proxy` image with the patched template mounted at `/home/envoy/envoy.tmpl.yaml`, which its entrypoint renders with `envsubst`).
- **Expo 57.0.20 has no `ExpoAppSceneDelegate`**, which the UIScene config plugin iOS 27 needs (`examples/ouo-mobile/plugins/withUIScene.js`); the app is moved to Expo 57.0.26 (and the expo-* packages `expo install --check` asks for). The other packages it flags (React 19.2.3, async-storage 2.2) were left at the demo's newer versions; the Release build runs.
- **CocoaPods needs a UTF-8 locale**: `pod install` dies with "Unicode Normalization not appropriate for ASCII-8BIT" unless `LANG=en_US.UTF-8`.
- **Locust's Playwright users hang after a stop and a new start.** `locust_plugins` creates its asyncio loop on each `test_start` and runs it in a greenlet. Under Python 3.14 (the demo's load-generator image) a second start in the same process fails with "Cannot run the event loop while another loop is running", and every new `PlaywrightUser` then waits on that loop forever: the spawner stays at `spawning` with a few users, and throughput stays near 1 rps whatever the requested user count. Changing the user count of a running test is fine. `loadtest.py` restarts the `load-generator` container before each run.
- **Never reset the upstream checkout from a script while editing it**: an early `shop.sh` did `git checkout -- . && git clean` before applying patches and wiped unsaved app edits. It now applies only the patches that are not in the tree (`git apply --reverse --check`).

## Baggage: whose `session.id`

Both upstream clients put the shop's anonymous user id into `baggage: session.id` through the OTel API (a Proxy around the API gateway). With ouo, `session.id` is the RUM session, sent by the SDK (`propagation.sessionBaggage`). The SDKs' propagators inject only `traceparent` and `baggage: session.id`; they do not forward baggage the app puts in the OTel context (`RumPropagator` in `sdk/browser/src/pipeline/otel.ts`). So both patches drop the Proxy, and the shop's user id reaches the SDK through `setUser`. Same-origin requests get `traceparent` without `propagation.urls`; listing `/.*/` there would also send the session id to every cross-origin host.

## What works, checked

- One Place Order click is one trace from the client span to `payment`: 47 spans over 12 services, web (`frontend-web`) and mobile (`react-native-app`) alike, found from the session with TraceQL on `span.session.id`.
- Muninn holds `rrweb/2` for the web session and `ouo-video/1` for the RN session.
- Web records after a soft navigation carry `ouo.view.name` = the Next.js route template (`/product/[productId]`); the `browser.navigation` event itself has none.
- A page that loads without user activity drops its first navigation and span as `no_session` (`ouo.sdk.dropped`): the web SDK starts a session on activity, and a page loaded in a hidden or automated tab has none yet.
- The RN app started while the shop was down kept recording: one session sent 150 `ouo-video/1` chunks while idle on an error screen for about 20 minutes, which is worth a look against the overhead budget.

## Load test

`examples/otel-demo/scripts/loadtest.py` reads ouo-collector's own metrics from Mimir: they carry `job="ouo-collector"` and no `_total` suffix (`otelcol_receiver_accepted_spans`, `otelcol_process_memory_rss`); the shop's collector reports as `job="otelcol-contrib"`. Results: [load test report](load-test-2026-12-04.md).
