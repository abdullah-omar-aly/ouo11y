# 2026-12-04 Research and plan

- Done: verified in a clone of `open-telemetry/opentelemetry-demo` at 3.1.0 that it ships an Expo / RN app (`src/react-native-app`, traces only, traceparent on) and no native clients; mapped every ouo feature to a demo client from the SDK READMEs, `libs/ouo-go`, `libs/ouo-kit` and the collector on `main` 8cc1a3fc.
- Verified how: file reads at the tag (package.json, `hooks/useTracer.ts`, compose and collector files), `gh release list`; ouo side by reading `sdk/*` sources and READMEs (no `Ouo.start` equivalent in `sdk/android`, kit plays `rrweb/2` and `ouo-video/1` only).
- Not verified: building the OTel RN app on a simulator; RN Hermes source maps; iOS dSYM symbolication end to end.
- Left: founder approval of [plan.md](../plan.md), then steps 1 to 5. No env running, no PR.
- Next agent: build only on the post-MVP stack (`--muninn`, ouo-go, kit); the clean-up session is removing rum-api and the MVP plugin in parallel.
