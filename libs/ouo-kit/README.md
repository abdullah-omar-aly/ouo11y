# @ouo11y/kit

Frontend building blocks for a client's own ouo11y plugin or app ([ADR-0025](../../docs/adr/0025-generic-libs-clients-own-plugin-and-access.md)): a replay player that plays a Muninn manifest, with chunks fetched by a function you supply. React and `@rrweb/replay` only: no Grafana dependency, and no backend of ours is assumed. Where the manifest and the chunks come from, and who may see them, is yours to decide.

```tsx
import { ReplayPlayer, type Manifest, type SeekHandle } from '@ouo11y/kit';

const player = useRef<SeekHandle>(null);

<div style={{ height: 600 }}>
  <ReplayPlayer
    ref={player}                             // player.current.seek(epochMs) from a timeline beside it
    manifest={manifest}                      // Muninn spec 7.2, e.g. from ouo-go's Muninn.Manifest
    fetchChunk={(stream, seq) =>             // one chunk's bytes, decompressed, from your backend
      fetch(`/my-backend/replays/${manifest.replay_id}/streams/${stream}/chunks/${seq}`).then((r) => r.arrayBuffer())}
    marks={[{ time: errorAt, kind: 'error' }]} // moments marked on the scrubber (epoch ms)
    onTime={(offsetMs, epochMs) => setNow(epochMs)}
  />
</div>
```

No CSS import: the kit adds the players' styles (rrweb's few Replayer rules among them) to the page itself.

The player picks a stream (a picker when there are several), keeps the runs that start at a keyframe and stop at a gap (Muninn spec RDR-3), and chooses a renderer by `ouo.replay.format`:

| Format | Here |
|---|---|
| `rrweb/2` | Plays (`RrwebPlayer`): the chunks are read 8 at a time and play starts on the first full page snapshot while the rest loads |
| `ouo-video/1` | Plays (`VideoPlayer`): one mp4 segment per chunk, back to back, with the touches drawn over it |
| `ouo-frames/3` | Shown as stored, not playable yet: the seam for the frames player |
| `ouo-wireframe/1`, anything else | Stored, not playable (RPL-24) |

## Layout, controls and seeking

Both players fill the box they are given and scale the recording to fit it whole, width and height, so the page around them never scrolls: give the parent a height (the player is at least `--ouo-player-min-height`, 360 px by default). Under the recording is one control bar for both: play, 10 s back and forward, a scrubber you can click or drag with the `marks` on it (`error`, `tap`, `page`, `other`, each its own colour), the time, speeds 1x to 8x, skip idle (rrweb) and full screen. Keys, anywhere on the page but in a text field: Space or K plays and pauses, ← → move 5 s, J L 10 s, Shift with an arrow 30 s. The bar is exported as `Controls` for a player of your own.

The ref (`SeekHandle`) seeks to an epoch ms; the player keeps playing or stays paused. `onTime` gets the offset from the recording's start and the same moment in epoch ms; for `ouo-video/1` the offset is on the wall clock (a skipped gap counts), while the scrubber lays the segments end to end. `onEvents` gets an `rrweb/2` recording's events each time more are in: Sentry's SDK records its breadcrumbs and network calls in them as custom events (type 5), which is what a page beside the player reads its activity list from.

## Activity beside the player, and a chunk cache

`recordedActivity(events)` reads what Sentry's browser SDK records in an `rrweb/2` recording besides the page: its breadcrumbs and spans, as custom events (type 5). It answers the user's steps (clicks, navigation, page loads, other breadcrumbs; focus and the SDK's `replay.*` bookkeeping left out), the calls (page loads, fetch and XHR, with method, status, duration and `failed`: a 5xx or no answer) and the console lines, each sorted by time. `activityMarks` turns them into scrubber marks: every step, and an `error` for a failed call and for a console error. Bodies and headers the SDK may have captured are not read.

`chunkCache(maxBytes?)` keeps chunk bytes in memory for the page's life, the most recently used up to 64 MiB by default, so going back to a replay reads nothing again: inside Grafana a `Cache-Control` from your backend does not do this, since Grafana answers a plugin's resource calls with `no-store`. Two reads of one chunk at once share a load, a load still under way is never evicted, and a failed load is not kept.

```tsx
const cache = chunkCache(); // one per page, outside the component
const [activity, setActivity] = useState(recordedActivity([]));
const marks = useMemo(() => activityMarks(activity), [activity]);

<ReplayPlayer
  ref={player}
  manifest={manifest}
  fetchChunk={(stream, seq) => cache(`${manifest.replay_id}/${stream}/${seq}`, () => readChunk(stream, seq))}
  onEvents={(events) => setActivity(recordedActivity(events))}
  marks={marks}
/>
// activity.steps, activity.calls, activity.console: a list beside it; a row calls player.current.seek(row.time)
```

[`examples/kit-player`](../../examples/kit-player/README.md) is this page, runnable, on a made-up recording.

## Theming

Colours are CSS custom properties with fallbacks taken from the text colour around the player, so it reads in a light and a dark page as it is. Set them on the player's `className` or an ancestor to match your theme: `--ouo-player-text`, `--ouo-player-muted`, `--ouo-player-border`, `--ouo-player-bg`, `--ouo-player-bar-bg`, `--ouo-player-hover`, `--ouo-player-accent`, `--ouo-player-accent-weak`, `--ouo-player-error`, `--ouo-player-success`, `--ouo-player-tip-bg`, `--ouo-player-font-mono`, `--ouo-player-radius`, `--ouo-player-min-height`. A Grafana plugin sets them from its theme:

```ts
css({ '--ouo-player-accent': theme.colors.primary.main, '--ouo-player-bg': theme.colors.background.canvas /* , … */ })
```

## The recorded page

`rrweb/2` recordings are replayed in an iframe with sandbox="allow-same-origin" (no scripts) that takes no pointer events. On the way in (`loadRrweb`), every recorded form field becomes a read-only plain text field with autofill and password-manager opt-outs, so the viewer's browser never offers its own details over the replay. Their ids and names stay, so the recorded page's CSS still applies.

## `ouo-video/1`

`ouo-video/1` ([mobile replay spec](../../docs/specs/mobile-replay.md#ouo-video1-video-segments-over-otlp)) needs no new prop: the same `fetchChunk` returns a chunk's body as sent (encoding `identity`), and the video player fetches the segments as it plays, the one on screen and the next, instead of all of them up front. It splits each body at the first newline into the JSON header and the mp4, shows the mp4 in a paused `<video>` from an object URL (revoked when the segment is let go), seeking it frame by frame on the player's own clock (playing a 1 frame/s, one-keyframe segment shows only keyframes in Safari above 2x), plays the held segments in sequence order and goes straight on over a gap, and draws each touch at `(x * scale, y * scale)` for one frame from `t - header.t`. A chunk it cannot fetch, parse or decode is named under the video and skipped. Your page's Content Security Policy must allow `media-src blob:`: Grafana's `content_security_policy_template` has `media-src 'none'`, so a Grafana with `content_security_policy` on needs `blob:` added there (the player says so when the policy blocks it).

## Exports

Key the player by replay id (`<ReplayPlayer key={replayId} …/>`) when one instance shows several replays, so its state starts fresh. The pieces are exported too: `RrwebPlayer` (takes an `RrwebFeed`: `loadRrweb` fills one as chunks arrive, `RrwebFeed.of(events)` holds a whole recording), `loadRrweb` (with `LoadProgress`, `LoadRrwebOptions`), `defuseInputs`, `VideoPlayer`, `Controls` (with `SPEEDS`, `JUMP_MS`), `mmss`, `timelineOffset`, `recordedActivity`, `activityMarks` (with the `Recorded*` types), `chunkCache`, `playableRuns`, `primaryStream`, `parseNdjson`, `formatInfo`, `parseVideoChunk`, `videoTimeline`, `locateSegment`, `touchesAt`, and the manifest, mark, seek and video header types.

Released with release-please as component `kit` (tag `kit-v<semver>`) and published by `release-npm.yml` ([releasing](../../docs/releasing.md)). `npm run build -w libs/ouo-kit` (tsup), `npm test -w libs/ouo-kit` (Vitest), `npm run typecheck -w libs/ouo-kit`. Licence Apache-2.0.
