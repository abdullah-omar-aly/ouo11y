# 2026-12-04 `@ouo11y/kit`: what a pilot client's player had that the kit did not

Branch `claude/beta-kit-player-7bfd9f`, cut from `origin/main` at `8cc1a3f` (#227).

## Why

A pilot client built its own Grafana plugin on `ouo-go` 0.2.0 and kit 0.2.0 in its own repository. For the paid beta, what it proved generic should be in the kit so every client has it. Its seekable player, controls and streaming `rrweb/2` load came in with #227; this run compared the client's replay code (player, controls, loader, session page, chunk fetcher, chunk handler) with `main` and ported what was still missing and generic.

## What was done

- **`recordedActivity(events)`** (`src/replay/activity.ts`): the steps (clicks, navigation, page loads, other breadcrumbs), calls (page loads, fetch, XHR: method, status, whole-ms duration) and console lines Sentry's browser SDK records in an `rrweb/2` recording as custom events, each sorted. Focus crumbs and the SDK's `replay.*` crumbs are left out, as Sentry's viewer does. The client's version had a hard-coded origin for relative URLs; here a page's path is read without one.
- **`activityMarks(activity)`**: scrubber marks from it; every step, plus `error` for a 5xx or unanswered call and a console error. New beside the port (the client marked errors from its own backend events), small and tested.
- **`chunkCache(maxBytes = 64 MiB)`** (`src/replay/cache.ts`): chunk bytes kept for the page's life, least recently used dropped first, one load shared by concurrent reads, a failed load not kept. Ported from the client's fetcher with one fix: a load evicted before it finished no longer counts its bytes.
- **`examples/kit-player/`**: a runnable page on the kit's source (Vite from the root `node_modules`, no new dependency): a made-up 40 s recording in three chunks with Sentry-style custom events, the player, the activity list, marks, click-to-seek, the chunk cache.
- README section "Activity beside the player, and a chunk cache", export list; kb `project/kb/plugin/ouo-kit/pilot-player.md` (what the pilot proved, engineering only).

Not ported, as client-specific: list windows and paging, access levels, its backend-event timeline, its metric reads, its Grafana-themed loading bar (the kit's own `ReplayPlayer` has one).

## Verified, and how

- `npm test -w libs/ouo-kit`: 9 files, 69 tests after the review round (new: `activity.test.ts` 9, `cache.test.ts` 7). `npm run typecheck -w libs/ouo-kit` clean. `npx tsc -p examples/kit-player/tsconfig.json` clean.
- The example in a browser (Chromium, the desktop app's pane): play started while the third chunk was held back, the activity list filled in as chunks arrived, marks on the scrubber (error marks red), a click on the 0:18 row seeked to 0:18 and play from there showed the recorded mutation.
- The diff grepped for the client's name, domains and identifiers: none.

## Review round (PR 230)

- **chunkCache eviction (must fix, both):** eviction dropped loads still under way (no bytes freed, sharing lost: a second read started a second load), and it stopped at the key just loaded, so newer entries were never looked at when an older load finished last (over the limit until the next load). Now the loop skips the key just loaded and pending loads and drops complete ones until within the limit. Two tests, each failing on the old code.
- **`failed` on `RecordedCall`:** the 5xx-or-no-answer rule lives in one place; `activityMarks` and the example use it.
- **Tests:** payload times differ from event times (payload wins), and the span fallback to the event time is covered.

## Dependencies

None added.

## Next

- Second-session review, then the founder merges; release-please folds the `feat(kit)` into kit 0.3.0 (PR #228).
- `ouo-go`: a gzip writer for chunk handlers (the client's measured 9x on `rrweb/2`), a separate PR.
