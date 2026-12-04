# Tempo 3 search: a window that starts 30 s ago answers 400

Learned 2026-12-04, while fixing `main`'s `examples (journey + verify)` job (agent plugin-bff).

Tempo 3.0's query frontend clamps a search's `end` to `now - query_end_cutoff` (30 s by default) before it validates the request (`pkg/api.ClampDateRangeReq`):

- clamped `end` later than `start`: searched as is;
- clamped `end` earlier than `start`: `start` is reset to `now - query_backend_after` (15 min), and the search works;
- clamped `end` **equal** to `start`: `400 http parameter start must be before end. received start=N end=N`.

So a check that searches from "when the test started" and retries every few seconds fails only when one retry lands exactly 30 s after its start: an intermittent 400, in whichever browser or leg happens to hit that second. Reproduced every time against the compose stack's Tempo 3.0.3 with `start = now - 30`.

What to do: never send a `start` that can equal `now - 30 s`. `examples/tools/tracecheck.py`'s `tempo_search` asks from `start - 60` (the same minute of clock slack its filter keeps), so `start` is always before the clamped `end`. Spans newer than 30 s are not searchable at all, which the checks' retry loops already wait out.
