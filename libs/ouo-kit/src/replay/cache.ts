// Chunks kept in memory for the page's life. A stored chunk never changes, so going back to a
// replay, or away and back, needs no new read. A Cache-Control header from the backend does not
// do this inside Grafana: it answers a plugin's resource calls with `no-store` whatever the
// plugin sets.

/** Reads a chunk through the cache: `key` names it (replay, stream and sequence), `load` reads it. */
export type ChunkCache = (key: string, load: () => Promise<ArrayBuffer>) => Promise<ArrayBuffer>;

/**
 * A cache of chunk bytes, the most recently used kept up to `maxBytes` (64 MiB by default). Two
 * reads of one key at once share one load; a failed load is not kept, so the next read tries again.
 */
export function chunkCache(maxBytes = 64 * 1024 * 1024): ChunkCache {
  // A Map keeps insertion order: the least recently used is first.
  const held = new Map<string, Promise<ArrayBuffer>>();
  const sizes = new Map<string, number>();
  let bytes = 0;
  const drop = (key: string) => {
    held.delete(key);
    bytes -= sizes.get(key) ?? 0;
    sizes.delete(key);
  };
  return (key, load) => {
    const hit = held.get(key);
    if (hit) {
      held.delete(key);
      held.set(key, hit);
      return hit;
    }
    const body = load().then(
      (b) => {
        // Counted only while still held (a failed read of the same key may have replaced it).
        if (held.get(key) === body) {
          sizes.set(key, b.byteLength);
          bytes += b.byteLength;
          // Least recently used first; the one just loaded stays, and a load still under way
          // holds no bytes (dropping it would only lose its sharing).
          for (const k of held.keys()) {
            if (bytes <= maxBytes) {
              break;
            }
            if (k !== key && sizes.has(k)) {
              drop(k);
            }
          }
        }
        return b;
      },
      (e) => {
        if (held.get(key) === body) {
          drop(key);
        }
        throw e;
      }
    );
    held.set(key, body);
    return body;
  };
}
