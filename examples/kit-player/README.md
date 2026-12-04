# kit-player

A replay page built from [`@ouo11y/kit`](../../libs/ouo-kit/README.md) alone, with no backend: `ReplayPlayer` on a made-up 40 second `rrweb/2` recording of a small shop page, an activity list beside it from `recordedActivity` (clicks, page loads, fetch calls with status and duration, console lines), the same moments as `activityMarks` on the scrubber, a click on a row that seeks the player, and the chunks read through `chunkCache`. The recording is cut into three chunks and served from memory, the last one late, so you see play start on the first page while the rest loads.

```bash
npm ci
npx vite --config examples/kit-player/vite.config.ts
```

Then open http://localhost:5180. The example imports the kit's source (`vite.config.ts`, `tsconfig.json`), so no build of the kit comes first; a plugin of your own installs `@ouo11y/kit` from npm and swaps `serveChunk` for a read from its backend (for example a handler over `ouo-go`'s `Muninn.Chunk`).

Typecheck: `npx tsc -p examples/kit-player/tsconfig.json`.

| File | What |
|---|---|
| `recording.ts` | The made-up recording as Sentry's browser SDK writes one (the page, then breadcrumbs and spans as custom events), its three chunks and its Muninn manifest |
| `main.tsx` | The page: player, activity list, marks, seek, chunk cache |
| `index.html` | The layout, light or dark with the system |
