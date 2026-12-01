import React, { forwardRef, useEffect, useMemo, useRef, useState } from 'react';
import type { ChunkEntry, ChunkFetcher, Manifest, StreamEntry } from '../manifest';
import { playableRuns, primaryStream } from './assemble';
import type { OnTime, ReplayMark, SeekHandle } from './Controls';
import { formatInfo } from './formats';
import { loadRrweb, RrwebFeed, type LoadProgress, type RrwebEvent } from './rrweb';
import { RrwebPlayer } from './RrwebPlayer';
import { useKitStyles } from './styles';
import { VideoPlayer } from './VideoPlayer';

export interface ReplayPlayerProps {
  manifest: Manifest;
  /** Returns one chunk's decompressed bytes. */
  fetchChunk: ChunkFetcher;
  /** Called with the position: offset from the recording's start and the same moment in epoch ms. */
  onTime?: OnTime;
  /** Moments of the session (errors, taps, page views) marked on the scrubber. */
  marks?: ReplayMark[];
  /**
   * An `rrweb/2` recording's events, sorted, each time more of them are in: what a page beside the
   * player reads its breadcrumbs and network calls from (Sentry's SDK records them as custom events).
   */
  onEvents?: (events: RrwebEvent[]) => void;
  className?: string;
}

type Loaded =
  | { state: 'unplayable'; message: string }
  | { state: 'rrweb'; stream: StreamEntry }
  | { state: 'video'; streamId: string; chunks: ChunkEntry[] };

/**
 * Plays one replay from its manifest: picks a stream, finds its playable runs, and hands them to
 * the renderer chosen by the chunks' format id: `rrweb/2` chunks are read a few at a time and
 * play starts on the first page, `ouo-video/1` segments are fetched by the video player as it
 * plays. Several streams (two tabs) get a stream picker. The ref seeks to an epoch ms. Key it by
 * replay id when one instance shows several replays.
 */
export const ReplayPlayer = forwardRef<SeekHandle, ReplayPlayerProps>(function ReplayPlayer(
  { manifest, fetchChunk, onTime, marks, onEvents, className },
  ref,
) {
  useKitStyles();
  const streams = useMemo(() => manifest.streams ?? [], [manifest]);
  // The picked stream, or the primary one: a new manifest without the picked stream falls back.
  const [streamId, setStreamId] = useState<string>();
  const stream = streams.find((s) => s.stream_id === streamId) ?? primaryStream(streams);
  // A ref, so a new fetcher identity (an inline arrow in a parent that re-renders, e.g. on
  // onTime) does not reload the replay; the stream alone decides what is loaded.
  const fetchRef = useRef(fetchChunk);
  fetchRef.current = fetchChunk;

  const loaded = useMemo<Loaded>(() => {
    if (!stream) {
      return { state: 'unplayable', message: 'This replay has no chunk to start from (no keyframe held).' };
    }
    const runs = playableRuns(stream);
    const format = runs[0]?.[0]?.format ?? stream.chunks?.[0]?.format ?? '';
    const info = formatInfo(format);
    if (!info.renderer) {
      return { state: 'unplayable', message: `Stored, not playable here: ${info.reason}.` };
    }
    if (info.renderer === 'video') {
      // One chunk is one segment (RPL-25): the video player fetches them as it plays.
      return { state: 'video', streamId: stream.stream_id, chunks: runs.flat().filter((c) => c.format === format) };
    }
    return { state: 'rrweb', stream };
  }, [stream]);

  const video = loaded.state === 'video' ? loaded : undefined;
  const fetchVideo = useMemo(
    () => (video ? (seq: number) => fetchRef.current(video.streamId, seq) : undefined),
    [video],
  );

  return (
    <div className={className} data-testid="ouo-replay" style={{ display: 'flex', flexDirection: 'column', height: '100%' }}>
      {streams.length > 1 && (
        <label className="ouo-player-picker">
          Stream{' '}
          <select value={stream?.stream_id} onChange={(e) => setStreamId(e.target.value)}>
            {streams.map((s, i) => (
              <option key={s.stream_id} value={s.stream_id}>
                {i + 1}: {new Date(s.start_time).toLocaleTimeString()} ({s.state}, {s.chunks?.length ?? 0} chunks)
              </option>
            ))}
          </select>
        </label>
      )}
      {loaded.state === 'unplayable' && <div className="ouo-player-empty">{loaded.message}</div>}
      {loaded.state === 'rrweb' && (
        <RrwebStream
          key={loaded.stream.stream_id}
          ref={ref}
          stream={loaded.stream}
          fetchChunk={(id, seq) => fetchRef.current(id, seq)}
          onTime={onTime}
          marks={marks}
          onEvents={onEvents}
        />
      )}
      {video && fetchVideo && (
        <VideoPlayer key={video.streamId} ref={ref} chunks={video.chunks} fetchChunk={fetchVideo} onTime={onTime} marks={marks} />
      )}
    </div>
  );
});

/** An `rrweb/2` stream: read into a feed with a progress bar until the first page is in, then played. */
const RrwebStream = forwardRef<
  SeekHandle,
  {
    stream: StreamEntry;
    fetchChunk: ChunkFetcher;
    onTime?: OnTime;
    marks?: ReplayMark[];
    onEvents?: (events: RrwebEvent[]) => void;
  }
>(function RrwebStream({ stream, fetchChunk, onTime, marks, onEvents }, ref) {
  // One feed per load, read once per stream: a new manifest object for the same stream (a parent
  // that refetches it) does not read it again, and a StrictMode remount starts a fresh feed
  // instead of feeding the same events twice. A recording that grew since is read again when the
  // player is keyed anew (by replay id) or the stream changes.
  const [feed, setFeed] = useState<RrwebFeed>();
  const [ready, setReady] = useState(false);
  const [done, setDone] = useState(false);
  const [progress, setProgress] = useState<LoadProgress>();
  const [error, setError] = useState<string>();
  const onEventsRef = useRef(onEvents);
  onEventsRef.current = onEvents;
  const fetchRef = useRef(fetchChunk);
  fetchRef.current = fetchChunk;
  const streamRef = useRef(stream);
  streamRef.current = stream;
  // The recording's end from the manifest: the scrubber's length before the last chunk is in.
  const expectedEnd = useMemo(() => Math.max(0, ...(stream.chunks ?? []).map((c) => c.end_time ?? 0)) || undefined, [stream]);

  useEffect(() => {
    let live = true;
    const f = new RrwebFeed();
    setFeed(f);
    setReady(false);
    setDone(false);
    setProgress(undefined);
    setError(undefined);
    const off = f.on(() => {
      if (live) {
        setReady(f.ready);
        setDone(f.done);
        onEventsRef.current?.(f.events.slice()); // a new array, so a setState consumer re-renders
      }
    });
    loadRrweb(streamRef.current, (id, seq) => fetchRef.current(id, seq), { feed: f, onProgress: (p) => live && setProgress(p), isLive: () => live }).catch(
      (e: unknown) => live && setError(e instanceof Error ? e.message : String(e)),
    );
    return () => {
      live = false;
      off();
    };
  }, [stream.stream_id]);

  if (error && !ready) {
    return (
      <div role="alert" className="ouo-player-error">
        Replay failed to load: {error}
      </div>
    );
  }
  if (!ready || !feed) {
    if (done) {
      return <div className="ouo-player-empty">The recording has nothing to show yet.</div>;
    }
    const pct = progress?.total ? Math.round((100 * progress.done) / progress.total) : 0;
    return (
      <div className="ouo-player-loading">
        <div className="ouo-player-progress">
          <div style={{ width: `${pct}%` }} />
        </div>
        <span>
          {progress
            ? `Loading the recording · ${progress.done} of ${progress.total} chunks · ${(progress.bytes / 1048576).toFixed(1)} MB · it starts on the first page`
            : 'Loading replay…'}
        </span>
      </div>
    );
  }
  return (
    <>
      {error && (
        <div role="alert" className="ouo-player-error">
          Part of the recording could not be read: {error}
        </div>
      )}
      <RrwebPlayer ref={ref} feed={feed} expectedEnd={expectedEnd} onTime={onTime} marks={marks} />
    </>
  );
});
