# The OpenTelemetry Demo 3.1.0 as the ouo beta demo's shop

Can the OpenTelemetry Demo ("Astronomy Shop") be the shop behind the ouo beta demo, and what does it give us for web and mobile? Checked 2026-12-04 in a clone of `open-telemetry/opentelemetry-demo` at tag **3.1.0** (commit `dedc0178918e260823323b8d95005a8cb924b007`, released 2026-09-18, the latest release; `main` has moved on since). Paths below are relative to that tag.

## Answer

- **Yes, it ships a mobile app**: `src/react-native-app`, an Expo app ("Astronomy Shop App", `io.opentelemetry.reactnativeapp`). Expo `~57.0.19`, React Native `0.86.3`, React `19.2.8`, expo-router. Our `examples/ouo-mobile` is on Expo 57 and RN 0.86.3 too, and `@ouo11y/react-native` 0.4.0 accepts RN `>=0.74`, so the versions line up.
- It is **not part of compose**: it runs on the host (`npm run ios` / `npm run android`, i.e. `expo run:*`, CocoaPods for iOS, `ios/` generated at prebuild). An Android APK can be built in a container (`make build-react-native-android`). We did not build it yet.
- **No native clients**: no Swift, Kotlin (Android app) or Flutter code. The only Kotlin is the backend `src/fraud-detection`.
- **License**: Apache-2.0. Patched copies keep the "Copyright The OpenTelemetry Authors" headers and say they were modified.
- **Pin: 3.1.0.**

## The mobile app's telemetry today

- `hooks/useTracer.ts`: the *web* OTel packages (`WebTracerProvider`, `BatchSpanProcessor`, OTLP/HTTP trace exporter, fetch and XHR instrumentations) plus a `SessionIdProcessor`. Traces only: no logs, metrics, sessions, errors, crashes, vitals or replay. Its own TODO calls the setup a stopgap. Replacing this one file with `@ouo11y/react-native` is the swap.
- **traceparent: yes**: W3C TraceContext and Baggage propagators, `FetchInstrumentation({ propagateTraceHeaderCorsUrls: /.*/ })` on every request, so tap-to-backend continuity already works on the wire.
- **Backend**: the frontend-proxy (Envoy) at `http://localhost:8080` (`EXPO_PUBLIC_FRONTEND_PROXY_PORT` in `src/react-native-app/.env`; `10.0.2.2` on the Android emulator, `utils/Localhost.ts`; editable in the app's Settings tab). API used: `/api/products`, `/api/products/{id}`, `/api/cart` (GET, POST, DELETE), `/api/currency`, `/api/shipping`, `/api/checkout`, `/api/recommendations`, `/api/data`. These are the routes a thin Swift, Kotlin or Flutter client calls too.

## The web frontend

- `src/frontend`, Next.js 16.3.5. Browser tracing in `utils/telemetry/FrontendTracer.ts` (called from `pages/_app.tsx`), `@opentelemetry/auto-instrumentations-web` 0.67.0, fetch instrumentation propagating to every origin. Server-side Node OTel through `utils/telemetry/Instrumentation.js`.
- The browser endpoint comes from server env `PUBLIC_OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` (written into `window.ENV` by `pages/_document.tsx`), default `http://localhost:8080/otlp-http/v1/traces`. Envoy (`src/frontend-proxy/envoy.tmpl.yaml`) strips `/otlp-http/` and forwards to the demo collector. Replacing `FrontendTracer.ts` with `@ouo11y/browser` is the swap.
- Our collector's CORS default (`OUO_ALLOWED_ORIGINS`, `http://localhost:*`) already admits the shop at `localhost:8080`. A same-origin Envoy route to ouo-collector is the alternative and doubles as the first-party endpoint story.

## Collector and compose

- Collector config: `src/otel-collector/otelcol-config.yml` (core, `debug` exporter only), `-full`, `-observability`, and `otelcol-config-extras.yml`, empty and loaded last as the hook for forks. **Lists are replaced, not merged**: an extras file that adds an exporter must repeat the pipeline's existing exporters.
- Compose: `compose.yaml` (core), `compose.full.yaml` (kafka, accounting, fraud-detection), `compose.observability.yaml` (Jaeger, Grafana, Prometheus, OpenSearch), `compose.extras.yaml` (empty hook), plus profiling, tests and agent files. There is no `docker-compose.minimal.yml` any more. `make start` = full + observability + extras; `make start-minimal` = core + observability + extras. UIs sit behind `:8080` (`/jaeger/ui`, `/grafana/`, `/loadgen/`, `/feature/`).
- Memory, summed from compose `memory:` limits (no official figure): core ≈ 4.2 GB (the load generator alone 1.5 GB), observability ≈ 2.7 GB, full adds ≈ 1.1 GB. **On ouo we skip `compose.observability.yaml`**: ouo's Loki, Tempo, Mimir and Grafana replace it, which keeps the shop near 4.2 GB next to our env.

## Load generator and failure flags

- `src/load-generator/locustfile.py`, Locust with `PlaywrightUser`: real browser traffic is on by default (`LOCUST_BROWSER_TRAFFIC_ENABLED=true`, weights HTTP 9 : browser 1, `LOCUST_USERS=5`). The browser user changes currency on the cart page and adds a product, so with our web SDK in the frontend it produces real RUM sessions, with replay.
- flagd flags (`src/flagd/demo.flagd.json`): adFailure, adHighCpu, adManualGc, aiRunawayAgent, aiSlowResponse, cartFailure, emailMemoryLeak, emitRawPii, failedReadinessProbe, imageSlowLoad, intlShippingSlowdown, kafkaQueueProblems, loadGeneratorFloodHomepage, paymentFailure, paymentUnreachable, productCatalogFailure, productCatalogLockContention, recommendationCacheFailure.
- The ones a user sees: **imageSlowLoad** (the browser sends `x-envoy-fault-delay-request`, `components/ProductCard/ProductCard.tsx`: slow LCP and resources), **paymentFailure** / **paymentUnreachable** / **cartFailure** (checkout and cart errors), **productCatalogFailure** (one product page fails), **intlShippingSlowdown**, **adFailure**. **emitRawPii** is worth a look for the masking and redaction story.

## What this means for ouo

The shop gives us a real multi-service backend, a browser frontend, an Expo app with traceparent already wired, a browser load generator and switchable failures, all Apache-2.0. Native mobile clients (Swift, Kotlin, Flutter) do not exist and have to be thin clients of the `/api/*` routes above. Where they stand against ouo's SDKs is in [the feature map](feature-map.md).
