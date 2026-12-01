import { describe, expect, it } from 'vitest';
import type { StreamEntry } from '../manifest';
import { loadRrweb, RrwebFeed, type RrwebEvent } from './rrweb';

const enc = (s: string) => new TextEncoder().encode(s).buffer as ArrayBuffer;
const ev = (type: number, t: number, data: object = {}) => JSON.stringify({ type, timestamp: t, data });
const stream = (seqs: number[], keyframes: number[] = [seqs[0]]) =>
  ({
    stream_id: 's',
    chunks: seqs.map((sequence) => ({ sequence, keyframe: keyframes.includes(sequence), format: 'rrweb/2' })),
  }) as unknown as StreamEntry;

describe('loadRrweb', () => {
  it('feeds the recording chunk by chunk, in order, with a line split across chunks', async () => {
    const meta = ev(4, 1, { href: 'https://admin.example.com/helpers', width: 800, height: 600 });
    const full = ev(2, 2, { node: { tagName: 'img', attributes: { src: '/logo.png', srcset: '/a.png 1x, /b.png 2x' } } });
    const later = ev(3, 3, { source: 2 });
    const last = ev(3, 4, { source: 2 });
    // Chunk 0 ends in the middle of `later`.
    const bodies: Record<number, string> = {
      0: `${meta}\n${full}\n${later.slice(0, 10)}`,
      1: `${later.slice(10)}\n`,
      2: `${last}\n`,
    };
    // Chunk 0 answers last: nothing may reach the feed before it.
    const delay: Record<number, number> = { 0: 30, 1: 0, 2: 10 };
    const fetchChunk = (_: string, seq: number) =>
      new Promise<ArrayBuffer>((ok) => setTimeout(() => ok(enc(bodies[seq])), delay[seq]));
    const feed = new RrwebFeed();
    const batches: number[][] = [];
    feed.on((b) => batches.push(b.map((e) => e.timestamp)));
    const progress: number[] = [];
    const all = await loadRrweb(stream([0, 1, 2]), fetchChunk, { feed, onProgress: (p) => progress.push(p.done) });
    expect(all.map((e) => e.timestamp)).toEqual([1, 2, 3, 4]);
    expect(batches.flat()).toEqual([1, 2, 3, 4]);
    expect(progress).toEqual([0, 1, 2, 3]);
    expect(feed.ready).toBe(true);
    expect(feed.done).toBe(true);
    expect(all).toBe(feed.events);
  });

  it('defuses recorded form fields so autofill and password managers leave them alone', async () => {
    const form = {
      tagName: 'form',
      attributes: { id: 'login' },
      childNodes: [{ tagName: 'input', attributes: { type: 'password', name: 'pw', inputmode: 'text' } }],
    };
    const body = `${ev(4, 1, { href: 'https://x.example' })}\n${ev(2, 2, { node: form })}\n${ev(3, 3, {
      source: 0,
      attributes: [{ attributes: { type: 'password' } }],
    })}\n`;
    const all = await loadRrweb(stream([0]), async () => enc(body));
    const snap = all[1].data as { node: { attributes: Record<string, string>; childNodes: Array<{ attributes: Record<string, string> }> } };
    expect(snap.node.attributes).toMatchObject({ id: 'login', autocomplete: 'off' });
    expect(snap.node.attributes.readonly).toBeUndefined();
    const input = snap.node.childNodes[0].attributes;
    expect(input).toMatchObject({ type: 'text', name: 'pw', readonly: '', tabindex: '-1', 'data-1p-ignore': 'true' });
    expect(input.inputmode).toBeUndefined();
    expect((all[2].data as { attributes: Array<{ attributes: { type: string } }> }).attributes[0].attributes.type).toBe('text');
  });

  it('reads only the playable runs and inserts an event that goes back in time at its place', async () => {
    // Chunk 1 is missing: chunk 2 is not a keyframe, so play resumes at chunk 3.
    const bodies: Record<number, string> = {
      0: `${ev(4, 1)}\n${ev(2, 2)}\n${ev(3, 5)}\n`,
      2: `${ev(3, 6)}\n`,
      3: `${ev(2, 4)}\n${ev(3, 7)}\n`,
    };
    const asked: number[] = [];
    const feed = new RrwebFeed();
    const batches: number[][] = [];
    feed.on((b) => b.length && batches.push(b.map((e) => e.timestamp)));
    const all = await loadRrweb(stream([0, 2, 3], [0, 3]), async (_, seq) => (asked.push(seq), enc(bodies[seq])), { feed });
    expect(asked.sort()).toEqual([0, 3]);
    expect(all.map((e) => e.timestamp)).toEqual([1, 2, 4, 5, 7]);
    expect(batches).toEqual([[1, 2, 5], [4, 7]]);
  });

  it('finishes the feed and rejects when a chunk cannot be fetched', async () => {
    const feed = new RrwebFeed();
    await expect(loadRrweb(stream([0]), async () => Promise.reject(new Error('HTTP 502')), { feed })).rejects.toThrow('HTTP 502');
    expect(feed.done).toBe(true);
  });

  it('stops asking for chunks after one fails', async () => {
    const asked: number[] = [];
    const fetchChunk = async (_: string, seq: number) => {
      asked.push(seq);
      await new Promise((r) => setTimeout(r, seq === 0 ? 0 : 5));
      if (seq === 0) {
        throw new Error('HTTP 502');
      }
      return enc(`${ev(3, seq)}\n`);
    };
    await expect(loadRrweb(stream(Array.from({ length: 30 }, (_, i) => i)), fetchChunk)).rejects.toThrow('HTTP 502');
    await new Promise((r) => setTimeout(r, 50));
    expect(asked.length).toBe(8); // the first parallel read, nothing after the failure
  });

  it('stops reading once the caller is gone', async () => {
    let live = true;
    const asked: number[] = [];
    const fetchChunk = async (_: string, seq: number) => {
      asked.push(seq);
      live = false;
      return enc(`${ev(2, seq)}\n`);
    };
    const feed = new RrwebFeed();
    await loadRrweb(stream(Array.from({ length: 20 }, (_, i) => i)), fetchChunk, { feed, isLive: () => live });
    expect(asked.length).toBeLessThanOrEqual(8);
    expect(feed.events).toEqual([]);
    expect(feed.done).toBe(false); // a read let go of never finishes the feed
  });
});

describe('RrwebFeed', () => {
  it('holds a whole recording, sorted, and is ready with a full snapshot and one more event', () => {
    const events: RrwebEvent[] = [
      { type: 3, timestamp: 3 },
      { type: 4, timestamp: 1 },
    ];
    expect(RrwebFeed.of(events).ready).toBe(false);
    const f = RrwebFeed.of([...events, { type: 2, timestamp: 2 }]);
    expect(f.events.map((e) => e.timestamp)).toEqual([1, 2, 3]);
    expect(f.ready && f.done).toBe(true);
  });

  it('keeps its events sorted as batches arrive', () => {
    const f = new RrwebFeed();
    f.push([{ type: 2, timestamp: 5 }, { type: 4, timestamp: 2 }]);
    f.push([{ type: 3, timestamp: 9 }, { type: 3, timestamp: 1 }]);
    expect(f.events.map((e) => e.timestamp)).toEqual([1, 2, 5, 9]);
  });
});
