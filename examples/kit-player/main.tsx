import React, { useMemo, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import {
  ReplayPlayer,
  activityMarks,
  chunkCache,
  mmss,
  recordedActivity,
  type RecordedActivity,
  type RrwebEvent,
  type SeekHandle,
} from '@ouo11y/kit';
import { manifest, serveChunk, START } from './recording';

// A replay page built from the kit alone: the player, an activity list beside it read from the
// recording's own events, its moments marked on the scrubber, and a click on a row that seeks.
// The chunks go through chunkCache, so a second visit to the replay reads nothing again.

const cache = chunkCache();
const fetchChunk = (stream: string, seq: number) =>
  cache(`${manifest.replay_id}/${stream}/${seq}`, () => serveChunk(stream, seq));

type Row = { time: number; what: string; detail?: string; error?: boolean };

function rows(a: RecordedActivity): Row[] {
  return [
    ...a.steps.map((s) => ({ time: s.time, what: s.title, detail: s.detail })),
    ...a.calls
      .filter((c) => c.type !== 'navigate')
      .map((c) => ({
        time: c.time,
        what: `${c.method} ${c.status ?? '—'}`,
        detail: `${c.url} · ${c.durationMs} ms`,
        error: c.failed,
      })),
    ...a.console.map((c) => ({ time: c.time, what: `console.${c.level}`, detail: c.text, error: c.level === 'error' })),
  ].sort((x, y) => x.time - y.time);
}

function ReplayPage() {
  const player = useRef<SeekHandle>(null);
  const [activity, setActivity] = useState<RecordedActivity>({ steps: [], calls: [], console: [] });
  const [now, setNow] = useState(START);
  const marks = useMemo(() => activityMarks(activity), [activity]);
  const list = useMemo(() => rows(activity), [activity]);
  return (
    <div className="page">
      <div className="player">
        <ReplayPlayer
          ref={player}
          manifest={manifest}
          fetchChunk={fetchChunk}
          marks={marks}
          onEvents={(events: RrwebEvent[]) => setActivity(recordedActivity(events))}
          onTime={(_offset, epochMs) => setNow(epochMs)}
        />
      </div>
      <ol className="activity">
        {list.map((r, i) => (
          <li key={i} className={`${r.error ? 'error' : ''} ${r.time <= now ? 'past' : ''}`}>
            <button onClick={() => player.current?.seek(r.time)}>
              <span className="at">{mmss(r.time - manifest.start_time)}</span>
              <span className="what">{r.what}</span>
              {r.detail && <span className="detail">{r.detail}</span>}
            </button>
          </li>
        ))}
      </ol>
    </div>
  );
}

createRoot(document.getElementById('root')!).render(<ReplayPage />);
