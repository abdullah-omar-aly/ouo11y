# plugin-bff summaries

| Summary | What |
|---|---|
| [2026-11-14-generic-libs.md](2026-11-14-generic-libs.md) | #189 and #191 turned into one libs-only PR: generic `libs/ouo-go` (readers, `redact`, `oidc`), publishable `@ouo11y/kit`, ADR-0025, kb under `project/kb/plugin/` |
| [2026-11-14-ouo-go-readers.md](2026-11-14-ouo-go-readers.md) | rum-api's funnels, health %, vitals and session traces ported to `ouo-go` readers (Tempo reader added), compared live with rum-api, install from client repositories, ADR-0025 amendment 1 |
| [2026-11-25-kit-video-player.md](2026-11-25-kit-video-player.md) | `@ouo11y/kit` plays `ouo-video/1`: `VideoPlayer`, header/mp4 parser, segments back to back over gaps, touch overlay; `ReplayPlayer` dispatches it with no new prop |
| [2026-11-30-kit-seek-players.md](2026-11-30-kit-seek-players.md) | `@ouo11y/kit`: one `Controls` bar, seekable `ReplayPlayer`/`VideoPlayer` (ref, marks), `RrwebPlayer` on `@rrweb/replay` fed as chunks arrive, `--ouo-player-*` theming |
| [2026-12-04-kit-pilot-port.md](2026-12-04-kit-pilot-port.md) | What a pilot client's plugin had beyond the kit: `recordedActivity`/`activityMarks` (Sentry events in an `rrweb/2` recording), `chunkCache`, `examples/kit-player`, kb on what the pilot proved |
| [2026-12-04-ouo-go-serve-chunk.md](2026-12-04-ouo-go-serve-chunk.md) | `ouogo.ServeChunk`: a `Muninn.Chunk` body written gzip'd when the client accepts it (a pilot client measured about 9x on `rrweb/2`) |
| [2026-12-04-examples-tempo-400.md](2026-12-04-examples-tempo-400.md) | main's examples job: Tempo 3 answers 400 when its clamped search end equals start; `tempo_search` asks from start - 60 |
