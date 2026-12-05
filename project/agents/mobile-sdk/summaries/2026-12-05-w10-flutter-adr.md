# 2026-12-05 W10 Flutter: the scope ADR (checklist N111)

Branch `flutter/adr-scope`, cut from `main` `3c456e2`, a pull request on a contributor fork beside the three stacked Flutter pull requests (`flutter/first-event`, `flutter/delivery`, `flutter/sessions`), which wait for it. No code changed.

## What was done

- [ADR-0030](../../../../docs/adr/0030-flutter-sdk-scope.md) proposed, with its row in the [ADR index](../../../../docs/adr/README.md). It answers N111: Flutter in the beta as a `0.x` preview without replay (the founder decides); the capabilities in the preview and after the beta; no OpenTelemetry Dart SDK, OTLP/JSON written by hand as `sdk/ios`; Dart owns session, queue and exporter as JavaScript does in ADR-0021; the same wire and records as React Native and iOS; the package, its minimum versions and its release through release-please and pub.dev; replay later with Dart capture and native encoding; checks until N101 rebuilds the suite.
- The two OpenTelemetry Dart SDKs were read on pub.dev for the alternatives: Workiva's `opentelemetry` (renamed `opentelemetry_wk`; its documentation lists logs as unimplemented, a claim taken from a search summary, not read on the page) and `dartastic_opentelemetry` (logs, OTLP/HTTP protobuf, 0.12.0 stable and 1.1.0 beta, proposed to the CNCF, no disk buffer described).
- The maintainer questions of the batch summaries that are scope (folder, Dart or native sessions, JSON or protobuf, pub.dev name) are decided in the ADR; the others (event name, background timeout, retry waits, `ensureInitialized`, `os.version`, the activity save interval, the `terminated` stamp) stay open in the batch summaries on the Flutter branches.

## Verified, and how

- Every fact the ADR states about the package was read from `flutter/sessions`: `ouo.platform = mobile`, iOS 15 (`Package.swift` and the podspec), Android `minSdk = 24`, the same minimums as `sdk/ios` and `sdk/android`.
- No upstream pull request uses the number 0030 (open pull requests touching `docs/adr/` listed with `gh`).
- Links: lychee is not installed on this machine; every relative link of the two changed files was checked to resolve by a script. The CI job `links` runs the real check.

## What is left

- The founder's answers: Flutter in or out of the beta (decision 1), and the pub.dev verified publisher (decision 6).
- `pubspec.yaml` still carries the template description ("A new Flutter plugin project.") and an empty `homepage`; pub.dev shows both. Fix before the first publish.
- The fork has run no CI yet: GitHub Actions has to be enabled on it once, by hand.

## What the next session must know

- On a branch cut from `main`, `sdk/flutter/` shows as untracked: build caches (`.dart_tool`, `.gradle`, `local.properties`) left by the Flutter branches, whose `.gitignore` is not on `main`. They are not part of any commit; add files by name.
- The index rows of this summary and those of the batch summaries go in the same place, so whichever pull request merges second rebases on a one-line conflict.
