# helm

Owns `deploy/helm/**` (the `ouo11y` Helm chart, ADR-0029), `deploy/images/**` (pointer to the collector Dockerfile) and the kind verification (`project/kb-archive/helm-kind.md`).

- [tracker.md](tracker.md)
- `summaries/` dated run summaries
  - [2026-10-10-phase-8a.md](summaries/2026-10-10-phase-8a.md) Phase 8a chart, kind verification with command output, what qa must re-run
  - [2026-12-04-chart-ouo11y.md](summaries/2026-12-04-chart-ouo11y.md) chart renamed `ouo11y`, public, deploys Muninn (N118); kind verification
