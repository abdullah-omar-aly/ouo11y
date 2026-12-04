# What a pilot client's plugin proved about the kit's player

A pilot client built its own Grafana app plugin on `ouo-go` 0.2.0 and `@ouo11y/kit` 0.2.0 in its own repository (ADR-0025's model: the client owns backend, frontend and access), and ran it on its own recordings from 2026-11-17 to 2026-12-03. Its replay page went beyond the kit of the time; the generic parts are now in the kit. Engineering lessons only; nothing of the client is recorded here.

## What it proved

- **The ADR-0025 split works with nothing of ours in between.** A Go plugin backend reading Loki, Tempo and Muninn through `ouo-go`, redacting with `ouo-go/redact`, verifying the viewer with `ouo-go/oidc`, and a frontend that hands `@ouo11y/kit` a manifest and a `fetchChunk`: enough for a session list, a session page and both replay formats (`rrweb/2` from a web app, `ouo-video/1` from a mobile app) fed by the Sentry bridge.
- **The 0.2.0 player was not enough on its own**, and the client wrote its own around it: a seekable player (a timeline beside it moves it), one control bar, marks on the scrubber, `rrweb/2` played from the first full snapshot while the rest loads, the recorded form fields defused. Those came into the kit in #227 (kit 0.3.0); a build of the plugin against it with its own copies deleted passed its tests.
- **The activity list comes from the recording itself.** Sentry's browser SDK writes breadcrumbs and spans into the `rrweb/2` recording as custom events, so clicks, page loads, fetch and XHR calls (with status and duration) and console lines need no second store. `recordedActivity` and `activityMarks` are that reader, in the kit now.
- **A chunk cache in the page is needed inside Grafana.** Grafana answers a plugin's resource calls with `Cache-Control: no-store` whatever the plugin sets, so the browser re-reads every chunk on each visit. A per-page, byte-bounded cache keyed by replay, stream and sequence fixed it (a stored chunk never changes): `chunkCache` in the kit.
- **Send chunks compressed.** `ouo-go`'s `Muninn.Chunk` returns the body decompressed; written to the browser as is, an `rrweb/2` chunk of about 130 KB stored went out as about 1.1 MB, around 11 s over a VPN. Gzip on the way out when the browser accepts it (Grafana passes `Content-Encoding` through and does not compress plugin answers itself) brings it back to the stored size. A backend that serves chunks should do this; an `ouo-go` helper is the follow-up.

## What it left in the client's repository

Everything tied to its data model and pages: its list windows and paging rules, its access levels, its own timeline of backend events next to the recording, its metric reads (ouo-go has no Prometheus reader). One trap met there: `ouo-go`'s `Loki.QueryRange` always answers oldest first, as its doc says; `backward` only picks which lines the limit keeps (the newest), so a newest-first list reverses the answer itself.
