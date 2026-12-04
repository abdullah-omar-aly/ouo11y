import { describe, expect, it, vi } from 'vitest';
import { chunkCache } from './cache';

const buf = (n: number) => new ArrayBuffer(n);

describe('chunkCache', () => {
  it('loads a chunk once and answers it again from memory', async () => {
    const cache = chunkCache();
    const load = vi.fn(() => Promise.resolve(buf(10)));
    const a = await cache('r/s/0', load);
    const b = await cache('r/s/0', load);
    expect(a).toBe(b);
    expect(load).toHaveBeenCalledTimes(1);
  });

  it('shares one load between two reads at once', async () => {
    const cache = chunkCache();
    let done!: (b: ArrayBuffer) => void;
    const load = vi.fn(() => new Promise<ArrayBuffer>((r) => (done = r)));
    const first = cache('k', load);
    const second = cache('k', load);
    done(buf(1));
    expect(await first).toBe(await second);
    expect(load).toHaveBeenCalledTimes(1);
  });

  it('keeps the most recently used up to the byte limit', async () => {
    const cache = chunkCache(25);
    const loaded: string[] = [];
    const read = (k: string) => cache(k, () => (loaded.push(k), Promise.resolve(buf(10))));
    await read('a');
    await read('b');
    await read('a'); // a is now the most recent
    await read('c'); // 30 bytes: b, the least recent, goes
    await read('a');
    await read('c');
    await read('b');
    expect(loaded).toEqual(['a', 'b', 'c', 'b']);
  });

  it('keeps a chunk larger than the limit until the next one comes', async () => {
    const cache = chunkCache(5);
    const big = vi.fn(() => Promise.resolve(buf(8)));
    await cache('big', big);
    await cache('big', big);
    expect(big).toHaveBeenCalledTimes(1);
    await cache('small', () => Promise.resolve(buf(1)));
    await cache('big', big);
    expect(big).toHaveBeenCalledTimes(2);
  });

  it('does not keep a failed load', async () => {
    const cache = chunkCache();
    await expect(cache('k', () => Promise.reject(new Error('502')))).rejects.toThrow('502');
    await expect(cache('k', () => Promise.resolve(buf(3)))).resolves.toHaveProperty('byteLength', 3);
  });

  it('keeps a load under way while it evicts, shares it, and counts it once it lands', async () => {
    const cache = chunkCache(10);
    let late!: (b: ArrayBuffer) => void;
    const slowLoad = vi.fn(() => new Promise<ArrayBuffer>((r) => (late = r)));
    const slow = cache('slow', slowLoad);
    await cache('x', () => Promise.resolve(buf(6)));
    await cache('y', () => Promise.resolve(buf(6))); // 12 bytes: x goes, slow (no bytes yet) stays
    const again = cache('slow', slowLoad);
    expect(slowLoad).toHaveBeenCalledTimes(1);
    late(buf(4));
    expect(await slow).toBe(await again);
    // slow (4) and y (6) are held, 10 bytes: both answer from memory.
    const y = vi.fn(() => Promise.resolve(buf(6)));
    await cache('y', y);
    await cache('slow', slowLoad);
    expect(y).not.toHaveBeenCalled();
    expect(slowLoad).toHaveBeenCalledTimes(1);
  });

  it('stays within the limit when an older load finishes last', async () => {
    const cache = chunkCache(10);
    let late!: (b: ArrayBuffer) => void;
    const k = cache('k', () => new Promise<ArrayBuffer>((r) => (late = r)));
    await cache('x', () => Promise.resolve(buf(8)));
    late(buf(8));
    await k;
    // 16 bytes: x, newer than k but not the one just loaded, goes.
    const x = vi.fn(() => Promise.resolve(buf(8)));
    await cache('x', x);
    expect(x).toHaveBeenCalledTimes(1);
  });
});
