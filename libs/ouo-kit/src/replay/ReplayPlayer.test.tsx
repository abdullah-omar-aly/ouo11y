// @vitest-environment jsdom
import React from 'react';
import { act, cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { ChunkEntry, Manifest } from '../manifest';
import type { SeekHandle } from './Controls';
import { ReplayPlayer } from './ReplayPlayer';
import type { RrwebFeed } from './rrweb';

// rrweb's Replayer renders into an iframe, which jsdom does not lay out; the player's own logic is
// what is under test here. The stand-in shows what the feed holds and takes the seek ref.
vi.mock('./RrwebPlayer', () => ({
  RrwebPlayer: React.forwardRef<SeekHandle, { feed: RrwebFeed }>(({ feed }, ref) => {
    React.useImperativeHandle(ref, () => ({ seek: (ms: number) => void (seeks.push(ms)) }));
    return <div data-testid="rrweb">{feed.events.length} events</div>;
  }),
}));
const seeks: number[] = [];
// The video player has its own tests; here it shows what it was handed and fetches the first chunk.
vi.mock('./VideoPlayer', () => ({
  VideoPlayer: ({ chunks, fetchChunk }: { chunks: ChunkEntry[]; fetchChunk: (seq: number) => Promise<ArrayBuffer> }) => {
    React.useEffect(() => void fetchChunk(chunks[0].sequence), [chunks, fetchChunk]);
    return <div data-testid="video">{chunks.map((c) => c.sequence).join(',')}</div>;
  },
}));

const chunk = (sequence: number, keyframe: boolean): ChunkEntry => ({
  sequence, keyframe, segment_index: 0, start_time: sequence, end_time: sequence, format: 'rrweb/2',
  encoding: 'gzip', byte_size: 1, sha256: '', received_at: 0, attributes: null,
});
const manifest: Manifest = {
  session_id: 's', replay_id: 'r', project: 'p', state: 'complete', start_time: 0, end_time: 1,
  chunk_count: 2, byte_size: 2,
  streams: [{ stream_id: 'st', state: 'complete', start_time: 0, end_time: 1, end: null, missing: null,
    chunks: [chunk(0, true), chunk(1, false)] }],
};
const bodies = ['{"type":4,"timestamp":1}\n{"type":2,', '"timestamp":2}\n'];
const fetcher = () =>
  vi.fn(async (_stream: string, seq: number) => new TextEncoder().encode(bodies[seq]).buffer as ArrayBuffer);

afterEach(cleanup);

describe('ReplayPlayer', () => {
  it('assembles the runs and plays them', async () => {
    const f = fetcher();
    render(<ReplayPlayer manifest={manifest} fetchChunk={f} />);
    expect(await screen.findByTestId('rrweb')).toHaveProperty('textContent', '2 events');
    expect(f.mock.calls.map((c) => c[1]).sort()).toEqual([0, 1]);
  });

  it('does not reload when the parent passes a new fetcher identity', async () => {
    const first = fetcher();
    const { rerender } = render(<ReplayPlayer manifest={manifest} fetchChunk={first} />);
    await screen.findByTestId('rrweb');
    const second = fetcher();
    await act(async () => rerender(<ReplayPlayer manifest={manifest} fetchChunk={second} />));
    expect(screen.getByTestId('rrweb').textContent).toBe('2 events');
    expect(first).toHaveBeenCalledTimes(2);
    expect(second).not.toHaveBeenCalled();
  });

  it('hands ouo-video/1 segments to the video player, in order and over a gap, without fetching them first', async () => {
    const video = (seq: number) => ({ ...chunk(seq, true), format: 'ouo-video/1', encoding: 'identity' });
    const m: Manifest = { ...manifest, streams: [{ ...manifest.streams![0], chunks: [video(4), video(0), video(1)] }] };
    const f = fetcher();
    render(<ReplayPlayer manifest={m} fetchChunk={f} />);
    expect((await screen.findByTestId('video')).textContent).toBe('0,1,4');
    expect(f.mock.calls).toEqual([['st', 0]]);
    expect(screen.queryByTestId('rrweb')).toBeNull();
  });

  it('says why a format cannot be played', async () => {
    const pixel: Manifest = { ...manifest, streams: [{ ...manifest.streams![0], chunks: [{ ...chunk(0, true), format: 'ouo-frames/3' }] }] };
    render(<ReplayPlayer manifest={pixel} fetchChunk={fetcher()} />);
    expect((await screen.findByText(/Stored, not playable here/)).textContent).toMatch(/ouo-frames\/3/);
  });

  it('hands the events to onEvents and forwards the seek ref to the player', async () => {
    const ref = React.createRef<SeekHandle>();
    const onEvents = vi.fn();
    render(<ReplayPlayer ref={ref} manifest={manifest} fetchChunk={fetcher()} onEvents={onEvents} />);
    await screen.findByTestId('rrweb');
    expect(onEvents.mock.lastCall?.[0].map((e: { timestamp: number }) => e.timestamp)).toEqual([1, 2]);
    ref.current!.seek(42);
    expect(seeks).toEqual([42]);
  });

  it('reads a stream once when the parent passes an equal manifest again, and once more under StrictMode', async () => {
    const f = fetcher();
    const onEvents = vi.fn();
    const { rerender } = render(<ReplayPlayer manifest={manifest} fetchChunk={f} onEvents={onEvents} />);
    await screen.findByTestId('rrweb');
    await act(async () => rerender(<ReplayPlayer manifest={structuredClone(manifest)} fetchChunk={f} onEvents={onEvents} />));
    expect(f).toHaveBeenCalledTimes(2);
    expect(screen.getByTestId('rrweb').textContent).toBe('2 events');
    expect(onEvents.mock.calls.map((c) => c[0].length)).toEqual([1, 2, 2]);
    cleanup();

    // StrictMode mounts, unmounts and mounts again: the first read is let go of, and its late
    // finish must not end the second read's feed.
    const g = fetcher();
    const strictEvents = vi.fn();
    render(
      <React.StrictMode>
        <ReplayPlayer manifest={manifest} fetchChunk={g} onEvents={strictEvents} />
      </React.StrictMode>,
    );
    expect((await screen.findByTestId('rrweb')).textContent).toBe('2 events');
    expect(strictEvents.mock.calls.map((c) => c[0].length)).not.toContain(0);
    expect(strictEvents.mock.lastCall?.[0]).toHaveLength(2);
  });

  it('says why the recording failed when the first chunk cannot be fetched', async () => {
    render(<ReplayPlayer manifest={manifest} fetchChunk={async () => Promise.reject(new Error('HTTP 403'))} />);
    expect((await screen.findByRole('alert')).textContent).toMatch(/HTTP 403/);
  });
});
