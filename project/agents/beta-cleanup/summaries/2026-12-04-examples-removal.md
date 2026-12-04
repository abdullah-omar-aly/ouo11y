# 2026-12-04: GC10 to GC12, the last clean-up leftovers

Founder, 2026-12-04: "All old examples can go we will write our own from scratch", "clean up all
three leftovers too". Three PRs, one at a time, each reviewed by a fresh session; the founder merges.

## GC10: `chore(examples)!: delete the old examples`

Done:
- `examples/` removed whole (backend, kit-player, ouo-ios, ouo-mobile, ouo-web, quickstarts,
  sentry-mobile, sentry-web, tools); the root workspace entry, its lockfile entries and its
  release-please `extra-files`.
- The demo backend: compose service, VM TLS override and installer build step, ouo-env route and
  published port (offset +3 stays free, like 4319), `stack-env.sh` URLs, `.env.example` port,
  gen-quickstart's skip list.
- CI: job `examples` gone. Its only non-example step, the browser SDK's Playwright suite (collector
  stub, no stack), is now job `browser-e2e` (path `sdk/browser/`). Job `quickstart` stays: it checks
  `deploy/compose/quickstart.yaml`, which is not an example; only its embeds step went. Job `android`
  loses the Expo-module compile step. `benchmark.yml` deleted (it only drove
  `examples/sentry-mobile/scripts/perf`). No branch protection lists the removed check names.
- `examples/tools/tracecheck.py`: used only by the examples' `verify` scripts and by CI job
  `examples`; nothing else needs it, so it went too. `docs/sentry-client-setup.md` section 8 keeps
  the three manual checks.
- Docs: every link into `examples/` and every live-operator mention of the demo backend fixed.
  Dated verification records (`docs/specs/sentry-bridge.md` §verification, `masking-proof.md`,
  `mobile-sdk.md` conformance, ADRs, `project/agents/*`, `kb-archive`) keep their prose: they record
  what was run then.

Verified: `node --test deploy/envs/*.test.mjs` (16 pass), `docker compose config` of compose.yaml
alone and with compose.images.yaml, `deploy/scripts/gen-quickstart.sh --check` (up to date),
`npm ci`, `bash -n` of the edited scripts, the ci.yml parses, lychee offline 0 errors.

Coverage lost with the examples (for the founder's new examples to bring back): the bridge's CI
journey + verify (Sentry headers and envelopes through the real bridge, trace continuity), the RN
SDK driven in Node against a stack, the ouo-web journey in three browsers, the Expo module compiled
in an app's Gradle build, the device-cost benchmark (`docs/benchmarks.md`, the release gate in
`docs/releasing.md` now says it is not run).

## Note for the next design (out of scope here)

The founder wants local testing much simpler: "just have template some where and agent does the
rest". What this run saw: the old examples each carried their own run.sh, verify.py, journey driver
and CI leg, plus a shared tracecheck and a demo backend wired into compose, VM and ouo-env ports.
A template (one app skeleton plus one checks script against `ouo-env`'s URLs) that an agent copies
per test would keep all of that out of `deploy/` and CI.
