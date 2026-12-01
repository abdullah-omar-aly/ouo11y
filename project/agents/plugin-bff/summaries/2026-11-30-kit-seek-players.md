# 2026-11-30 `@ouo11y/kit`: seekable players with one control bar, rrweb read as it arrives

Branch `feat/kit-seek-players`, cut from `origin/main` at `8ec567d`.

## Why

A client plugin built on the kit had to write its own players around it: `VideoPlayer` could not be seeked from outside, so a timeline beside it (errors, taps, network calls) could not move it, and `rrweb-player` waited for every chunk before the first frame, sized by width only and has a white controller that cannot be dragged. Those players are generic; they move into the kit so the next client does not rewrite them.

## What was done

- **`Controls`** (new, exported): play, 10 s back and forward, a scrubber that can be clicked or dragged (preview while dragging, seek on release, stops at what has loaded), marks on it by kind, the time, speeds 1/2/4/8, optional skip idle and full screen; keys on the window (Space/K, arrows 5 s, Shift 30 s, J/L 10 s), not while typing.
- **`loadRrweb` and `RrwebFeed`** (new, `rrweb.ts`): an `rrweb/2` stream's playable runs read 8 chunks at a time, handed to a feed in order as they arrive (a line cut across chunks is carried over; the feed keeps its events sorted, so an event that goes back in time lands at its place); recorded form fields defused against autofill and password managers.
- **`RrwebPlayer`** (replaced): rrweb's `Replayer` from `@rrweb/replay` with `Controls`, fed by an `RrwebFeed`, starts on the first full snapshot and adds the rest as it arrives; scaled to fit its box in width and height. `rrweb-player` (Svelte) is no longer a dependency. Breaking: the prop is `feed` (`RrwebFeed.of(events)` for a whole recording), not `events`.
- **`VideoPlayer`**: its own controls replaced by `Controls`, a ref that seeks to an epoch ms, `marks`, fit to its box; the clock, prefetch, skip and CSP logic is unchanged. `timelineOffset` exported.
- **`ReplayPlayer`**: forwards the ref (`SeekHandle.seek(epochMs)`) to whichever player it mounts; new props `marks` and `onEvents` (the rrweb events as they arrive, for an activity list beside it); a progress bar until the first page is in. `onTime` gets a second argument, the epoch ms.
- **Styles**: one stylesheet added to the page once; every colour a `--ouo-player-*` custom property with a fallback from `currentColor`, so it reads in light and dark pages unthemed.
- README rewritten for the new surface; ADR-0025's `@ouo11y/kit` row names `@rrweb/replay` instead of `rrweb-player`. `CHANGELOG.md` untouched: release-please writes it from the `feat(kit)!` commit.

## Verified, and how

- `npm test -w libs/ouo-kit`: 7 files, 53 tests after the review round (new: `Controls` 5, `RrwebPlayer` 4 with a stand-in `Replayer`, `rrweb.ts` 6, `VideoPlayer` 3 more, `ReplayPlayer` 2 more; the existing `VideoPlayer` tests now drive the shared scrubber).
- `npm run typecheck -w libs/ouo-kit`, `npm run build -w libs/ouo-kit`, `npm pack --dry-run -w libs/ouo-kit`: clean; the bundle imports only `react` and `@rrweb/replay`.
- In a browser (Chromium, the desktop app's pane): a synthetic 40 s `rrweb/2` recording in three chunks, the last held back 4 s, in a light and a dark host page: play started on the first page with the scrubber at full length and "loading 25 %", the rest arrived, the replayed fields were read-only `text`, a click on the scrubber moved to 0:20 and `onTime` reported the epoch. Two Sentry iOS fixture segments wrapped as `ouo-video/1` with a sequence gap: 0:11 total, `seek(epoch)` landed in the second segment at 2 s, play and the touch overlay worked.
- A client Grafana plugin built against this package (packed tarball): its own players removed, typecheck, lint, 126 Jest tests and the webpack build pass.
- Not verified: WebKit and Firefox for the new rrweb player (the video clock logic is unchanged from the reviewed version).

## Review round (PR 227)

The reviewer's findings and what changed:
- **Feed reuse (must fix):** `RrwebStream` made one `RrwebFeed` for its whole life and read again on every new manifest object, so an equal manifest fed every event twice, and under StrictMode the first read's late `finish()` ended the second read's feed. Now one feed per read, read once per stream id, and `loadRrweb` leaves the feed alone once `isLive()` is false. A regression test (equal manifest, then StrictMode) fails on the old code.
- **Out-of-order events:** no longer held to the end; `RrwebFeed.push` inserts each event at its place, so `feed.events` stays sorted, `loadRrweb` returns it as is and `onEvents` gets a copy without a sort per chunk.
- **Play at the loaded end** no longer jumps to 0 while the rest loads; rrweb not resuming by itself when more arrives is written down.
- **Scrubber:** `pointercancel` ends the drag where it is; a right or middle click does not seek. The key guard leaves Space to focused links, buttons and other controls and arrows to tab lists, menus, list boxes and sliders, matched on the focused element and its control ancestors (a page-wide `role="main"` does not take the keys away).
- **Simpler:** `@rrweb/replay`'s stylesheet import is gone, its few rules are in the kit's own stylesheet (one styling mechanism, no CSS loader for the host, one tsup external); `absolutize` dropped (rrweb's recorder already makes asset URLs absolute and no recording that needed it was found); the `id`/`name`/`for` rename in `defuseInputs` dropped (read-only plus the opt-out attributes keep autofill off, and the recorded CSS keeps matching); a failed chunk stops the other workers; video marks outside the recording are left off, as rrweb's are; README export list completed.
- Kept: two mark types (`ReplayMark` in epoch ms for callers, `ControlsMark` offsets for the bar).

## Dependencies

`@rrweb/replay` `^2.1.7` replaces `rrweb-player` `2.1.7` (it was already installed under it). A caret, so a host that has its own `@rrweb/replay` 2.x shares one copy.

## Next

- Review by a second session, then merge; release as `kit` 0.3.0 (breaking under 0.x: `RrwebPlayer`'s prop).
