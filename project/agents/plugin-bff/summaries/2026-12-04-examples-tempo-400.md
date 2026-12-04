# 2026-12-04: main's examples job, Tempo search 400

**What happened.** `main` went red on `examples (journey + verify)` (first finished run at 302c966f; the runs for #208, #229 and #230 were cancelled by the next merge). `examples/ouo-web/scripts/verify.py` got a bare `HTTP Error 400` from Tempo's search, in Firefox one run and WebKit the next.

**Cause.** Tempo 3 clamps a search's `end` to `now - 30 s` and answers 400 when that equals `start`. verify searches from the journey's start and retries every few seconds, so a retry that lands exactly 30 s after the start fails. It doesn't depend on the browser, so it is intermittent. kb: [tempo-search-window.md](../../../kb/opentelemetry/storage-backends/tempo-search-window.md).

**Fix.** `examples/tools/tracecheck.py`:
- `tempo_search` asks from `start - 60`, the minute of clock slack its filter already keeps (`CLOCK_SLACK`).
- `http_json` keeps the server's reason in an `HTTPError`, which is how the cause showed up.
- New unit test `TempoSearch`.

**Verified.**
- Against the compose stack's Tempo 3.0.3 (`ouo-env` `fix-examples-tempo-400`), `start = now - 30` answered 400 three times out of three, and `start - 60` answered 200.
- The three-browser journey passes locally (36/36 checks per browser).
- `python3 -I -m unittest discover -s examples/tools` passes.
- CI on the PR showed the 400 with its reason before the fix.

**Left.** Nothing. The env `fix-examples-tempo-400` is torn down after the PR's CI.
