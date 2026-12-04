# Plugin / ouo-kit

Using `@ouo11y/kit` ([libs/ouo-kit](../../../../libs/ouo-kit/README.md)) in a browser.

| File | What it covers |
|---|---|
| [video-at-1-fps.md](video-at-1-fps.md) | Why the `ouo-video/1` player seeks a paused `<video>` on its own clock instead of playing it: what Chrome and WebKit do with 1 frame/s, one-keyframe mp4 segments |
| [pilot-player.md](pilot-player.md) | What a pilot client's own plugin on kit 0.2.0 proved: the ADR-0025 split works; the seekable player, activity from the recording's Sentry events, a chunk cache (Grafana sends `no-store`) and gzip'd chunks were needed; what moved into the kit |
