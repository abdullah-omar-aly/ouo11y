import React, { forwardRef, useEffect, useImperativeHandle, useRef, useState } from 'react';
import { Replayer } from '@rrweb/replay';
import { Controls, type OnTime, type ReplayMark, type SeekHandle } from './Controls';
import type { RrwebFeed } from './rrweb';
import { fitScale, useBox, useKitStyles } from './styles';

type Ev = ConstructorParameters<typeof Replayer>[0][number];

export interface RrwebPlayerProps {
  /** The recording's events, as they arrive (`loadRrweb`), or all at once (`RrwebFeed.of`). */
  feed: RrwebFeed;
  /** The recording's end (epoch ms), e.g. from the manifest: the scrubber's length while it loads. */
  expectedEnd?: number;
  /** Called with the position, about 7 times a second while playing and on every seek. */
  onTime?: OnTime;
  /** Moments of the session marked on the scrubber. */
  marks?: ReplayMark[];
  className?: string;
}

const cls = (...c: Array<string | undefined>) => c.filter(Boolean).join(' ');

/**
 * Plays an `rrweb/2` recording in rrweb's Replayer with the kit's own controls, scaled to fit the
 * box it is given (width and height), so the page around it never scrolls: give it a height (it
 * fills its parent, at least `--ouo-player-min-height`). It starts on what the feed holds (the
 * first full snapshot on) and adds the rest as it arrives. The recorded page renders in an
 * iframe with sandbox="allow-same-origin" (no scripts) and takes no pointer events.
 */
export const RrwebPlayer = forwardRef<SeekHandle, RrwebPlayerProps>(function RrwebPlayer(
  { feed, expectedEnd, onTime, marks, className },
  ref,
) {
  useKitStyles();
  const root = useRef<HTMLDivElement>(null);
  const mount = useRef<HTMLDivElement>(null);
  const replayer = useRef<Replayer | null>(null);
  const onTimeRef = useRef(onTime);
  onTimeRef.current = onTime;
  const [stage, box] = useBox();
  const [error, setError] = useState<string>();
  const [page, setPage] = useState<{ w: number; h: number }>();
  const [playing, setPlaying] = useState(false);
  const [offset, setOffset] = useState(0);
  const [total, setTotal] = useState(0);
  const [speed, setSpeed] = useState(1);
  const [skip, setSkip] = useState(true);
  const [, setTick] = useState(0);
  const wasPlaying = useRef<boolean | undefined>(undefined);
  const start = feed.events[0]?.timestamp ?? 0;
  const ready = feed.ready;
  const done = feed.done;

  const report = (ms: number) => {
    setOffset(ms);
    onTimeRef.current?.(ms, start + ms);
  };
  const reportRef = useRef(report);
  reportRef.current = report;

  // Re-render as the feed grows and when it is done: it decides when the Replayer can start and
  // when loading ends.
  useEffect(() => feed.on(() => setTick((t) => t + 1)), [feed]);

  // One Replayer per feed, started once the feed is playable; later events are added to it.
  useEffect(() => {
    const el = mount.current;
    if (!el || !ready) {
      return;
    }
    el.innerHTML = '';
    let r: Replayer;
    try {
      r = new Replayer([...feed.events] as unknown as Ev[], {
        root: el,
        skipInactive: true,
        speed: 1,
        triggerFocus: false,
        // The pointer's trail, as Sentry's player draws it.
        mouseTail: { duration: 800, lineCap: 'round', lineWidth: 3, strokeStyle: 'rgba(110, 159, 255, 0.8)' },
      });
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
      return;
    }
    setError(undefined);
    replayer.current = r;
    const meta = feed.events.find((e) => e.type === 4) as { data?: { width?: number; height?: number } } | undefined;
    if (meta?.data?.width && meta.data.height) {
      setPage({ w: meta.data.width, h: meta.data.height });
    }
    r.on('resize', (d) => {
      const x = d as { width: number; height: number };
      setPage({ w: x.width, h: x.height });
    });
    // At the end of what is loaded rrweb stops; it does not go on by itself when more arrives
    // (Play goes on from there).
    r.on('finish', () => setPlaying(false));
    setTotal(r.getMetaData().totalTime);
    r.pause(0);
    reportRef.current(0);
    const off = feed.on((added) => {
      for (const e of added) {
        r.addEvent(e as unknown as Ev);
      }
      setTotal(r.getMetaData().totalTime);
    });
    return () => {
      off();
      try {
        r.destroy();
      } catch {
        // teardown errors are not the viewer's concern
      }
      replayer.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- one Replayer per feed; events grow inside it
  }, [feed, ready]);

  // The clock while playing.
  useEffect(() => {
    if (!playing) {
      return;
    }
    const id = window.setInterval(() => {
      const r = replayer.current;
      if (r) {
        reportRef.current(Math.min(r.getCurrentTime(), r.getMetaData().totalTime));
      }
    }, 150);
    return () => window.clearInterval(id);
  }, [playing]);

  const go = (ms: number, play: boolean) => {
    const r = replayer.current;
    if (!r) {
      return;
    }
    const to = Math.max(0, Math.min(total, ms));
    if (play) {
      r.play(to);
    } else {
      r.pause(to);
    }
    setPlaying(play);
    report(to);
  };
  const goRef = useRef(go);
  goRef.current = go;
  const playingRef = useRef(playing);
  playingRef.current = playing;

  useImperativeHandle(ref, () => ({ seek: (epochMs: number) => goRef.current(epochMs - start, playingRef.current) }), [start]);

  if (!ready) {
    return (
      <div className={cls('ouo-player', className)} data-testid="ouo-replay-rrweb">
        <div className="ouo-player-empty">{done ? 'The recording has nothing to show yet.' : 'Waiting for the first page…'}</div>
      </div>
    );
  }
  // While the rest loads, the scrubber is the recording's full length and shows what is in.
  const loading = !done && expectedEnd !== undefined && expectedEnd - start > total;
  const length = loading ? expectedEnd - start : total;
  const scale = page ? fitScale(page.w, page.h, box) : 0;
  return (
    <div ref={root} className={cls('ouo-player', className)} data-testid="ouo-replay-rrweb">
      {error && (
        <div role="alert" className="ouo-player-error">
          The replay could not start: {error}
        </div>
      )}
      <div ref={stage} className="ouo-player-stage ouo-player-hatch">
        <div
          className="ouo-player-frame"
          style={page && scale ? { width: page.w * scale, height: page.h * scale } : { visibility: 'hidden', width: 0, height: 0 }}
        >
          <div
            ref={mount}
            className="ouo-player-mount"
            style={page && scale ? { width: page.w, height: page.h, transform: `scale(${scale})` } : undefined}
          />
        </div>
      </div>
      <Controls
        playing={playing}
        offset={offset}
        total={length}
        buffered={loading ? total : undefined}
        speed={speed}
        marks={(marks ?? []).map((m) => ({ at: m.time - start, kind: m.kind })).filter((m) => m.at >= 0 && m.at <= length)}
        onPlay={(p) => go(p && !loading && offset >= total ? 0 : offset, p)}
        onSeek={(ms, final) => {
          if (!final) {
            if (wasPlaying.current === undefined) {
              wasPlaying.current = playing;
            }
            go(ms, false);
            return;
          }
          go(ms, wasPlaying.current ?? playing);
          wasPlaying.current = undefined;
        }}
        onSpeed={(x) => {
          setSpeed(x);
          replayer.current?.setConfig({ speed: x });
        }}
        skip={{
          on: skip,
          set: (on) => {
            setSkip(on);
            replayer.current?.setConfig({ skipInactive: on });
          },
        }}
        onFullscreen={() => void root.current?.requestFullscreen?.()}
      />
    </div>
  );
});
