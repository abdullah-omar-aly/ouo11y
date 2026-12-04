# beta-demo tracker

- [x] 2026-12-04 Research: OTel Demo 3.1.0 (RN app exists, Expo 57 / RN 0.86.3), feature map, gaps; plan written ([plan.md](plan.md)).
- [x] 2026-12-04 Founder decision: run the OTel Demo, web on `@ouo11y/browser`, RN app on `@ouo11y/react-native`, load test it, and a Grafana plugin on `ouo-go` and `@ouo11y/kit` (session beta-plugin, PR #236). Swift, Kotlin, Flutter and the Sentry flavour are out of this round.
- [x] Shop on ouo (`examples/otel-demo/`, `scripts/shop.sh`), web and RN patches, simulator run, trace continuity and replays checked.
- [x] Staged load test (`scripts/loadtest.py`), report under [reports/](reports/index.md); Locust restart fix after a hung run.
- [ ] Kubernetes (minikube or kind) with the ouo Helm chart and the upstream `opentelemetry-demo` chart: not started.
- [ ] Swift client, Sentry flavour of the RN app, Kotlin and Flutter once their SDKs exist.
