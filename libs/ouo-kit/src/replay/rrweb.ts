import type { StreamEntry } from '../manifest';
import { playableRuns } from './assemble';

// An `rrweb/2` stream read piece by piece: every playable run, a few chunks at a time, handed to
// the player in order as they arrive. The player starts on the first full snapshot instead of
// waiting for the last chunk (a 12-chunk session used to wait for all 12 before the first frame).
// On the way, the recorded forms are defused.

/** One rrweb event: `type` 2 is a full snapshot, 3 incremental, 4 meta, 5 custom. */
export interface RrwebEvent {
  type: number;
  timestamp: number;
  data?: unknown;
}

/** How far the read has come. */
export interface LoadProgress {
  done: number;
  total: number;
  bytes: number;
}

/** The chunks read at once. Over HTTP/2 the browser's 6-per-host limit is gone. */
const PARALLEL = 8;

/** A recording's events as they arrive, kept sorted by time. The player listens for more. */
export class RrwebFeed {
  /** Sorted by timestamp. */
  events: RrwebEvent[] = [];
  /** Every chunk is in (or failed). */
  done = false;
  private fns = new Set<(added: RrwebEvent[]) => void>();

  /** A feed that already holds every event of a recording. */
  static of(events: RrwebEvent[]): RrwebFeed {
    const f = new RrwebFeed();
    f.events = [...events].sort((a, b) => a.timestamp - b.timestamp);
    f.done = true;
    return f;
  }

  /** Calls fn with each later batch (and once more, empty, when the feed is done); returns the unsubscribe. */
  on(fn: (added: RrwebEvent[]) => void): () => void {
    this.fns.add(fn);
    return () => {
      this.fns.delete(fn);
    };
  }

  /** Adds a batch; an event earlier than the newest held is inserted at its place. */
  push(batch: RrwebEvent[]) {
    const sorted = [...batch].sort((a, b) => a.timestamp - b.timestamp);
    for (const e of sorted) {
      let i = this.events.length;
      while (i > 0 && this.events[i - 1].timestamp > e.timestamp) {
        i--;
      }
      this.events.splice(i, 0, e);
    }
    this.fns.forEach((f) => f(sorted));
  }

  finish() {
    this.done = true;
    this.fns.forEach((f) => f([]));
  }

  /** Playable: a full snapshot (type 2) and something besides it. */
  get ready(): boolean {
    return this.events.length >= 2 && this.events.some((e) => e.type === 2);
  }
}

// One run's bytes become lines; a line can cross a chunk's end, so the rest is carried over.
class LineReader {
  private carry = '';
  private dec = new TextDecoder();
  read(body: ArrayBuffer, last: boolean): RrwebEvent[] {
    const text = this.carry + this.dec.decode(new Uint8Array(body), { stream: !last });
    const lines = text.split('\n');
    this.carry = last ? '' : (lines.pop() ?? '');
    const out: RrwebEvent[] = [];
    for (const line of lines) {
      if (!line.trim()) {
        continue;
      }
      try {
        out.push(JSON.parse(line) as RrwebEvent);
      } catch {
        // a torn line: skipped, as parseNdjson does
      }
    }
    return out;
  }
}

export interface LoadRrwebOptions {
  /** Called after each chunk. */
  onProgress?: (p: LoadProgress) => void;
  /** Receives the events; a new one when not given. */
  feed?: RrwebFeed;
  /** False once the caller no longer wants the events (an unmounted player): the read stops and the feed is left as it is. */
  isLive?: () => boolean;
}

/**
 * Reads an `rrweb/2` stream's playable runs into a feed, in order, a few chunks at a time, and
 * resolves with every event once the last chunk is in. `fetchChunk` returns a chunk's bytes,
 * decompressed. A chunk that cannot be fetched rejects the promise; what was fed stays fed.
 */
export async function loadRrweb(
  stream: StreamEntry,
  fetchChunk: (streamId: string, sequence: number) => Promise<ArrayBuffer>,
  { onProgress, feed = new RrwebFeed(), isLive = () => true }: LoadRrwebOptions = {},
): Promise<RrwebEvent[]> {
  const runs = playableRuns(stream);
  // Each chunk with its run and whether it ends the run, in play order.
  const jobs = runs.flatMap((run, r) => run.map((c, i) => ({ seq: c.sequence, run: r, last: i === run.length - 1 })));
  const bodies = new Map<number, ArrayBuffer>();
  const progress: LoadProgress = { done: 0, total: jobs.length, bytes: 0 };
  onProgress?.({ ...progress });
  const readers = runs.map(() => new LineReader());
  let emitted = 0;
  let failed = false;

  // Hands the chunks that are in, in order, to the feed.
  const emit = () => {
    const batch: RrwebEvent[] = [];
    while (emitted < jobs.length && bodies.has(jobs[emitted].seq)) {
      const j = jobs[emitted++];
      const events = readers[j.run].read(bodies.get(j.seq)!, j.last);
      bodies.delete(j.seq);
      for (const e of events) {
        defuseInputs(e);
        batch.push(e);
      }
    }
    if (batch.length && isLive()) {
      feed.push(batch);
    }
  };

  let next = 0;
  const worker = async () => {
    while (next < jobs.length && isLive() && !failed) {
      const j = jobs[next++];
      let body: ArrayBuffer;
      try {
        body = await fetchChunk(stream.stream_id, j.seq);
      } catch (e) {
        failed = true; // the chunks after it cannot be fed past the gap: stop reading
        throw e;
      }
      bodies.set(j.seq, body);
      progress.done++;
      progress.bytes += body.byteLength;
      onProgress?.({ ...progress });
      emit();
    }
  };
  try {
    await Promise.all(Array.from({ length: Math.min(PARALLEL, jobs.length) }, worker));
  } finally {
    // A read the caller let go of (an unmounted player) leaves the feed alone.
    if (isLive()) {
      feed.finish();
    }
  }
  return feed.events;
}

// The rrweb-snapshot serialized node and the event shapes this file touches.
interface SNode {
  tagName?: string;
  attributes?: Record<string, unknown>;
  childNodes?: SNode[];
}
type Touched =
  | {
      node?: SNode; // full snapshot
      source?: number;
      adds?: Array<{ node?: SNode }>; // incremental mutation
      attributes?: Array<{ attributes?: Record<string, unknown> }>;
    }
  | undefined;

/**
 * The replay rebuilds the recorded page's forms inside the viewer's own page, so the browser's
 * password manager and autofill treat them as real fields and pop up over the host page. Values
 * are masked at recording time; here every recorded field also becomes a read-only plain text
 * field that password managers and autofill leave alone.
 */
function defuseNode(n: SNode | undefined) {
  if (!n) {
    return;
  }
  const tag = (n.tagName || '').toLowerCase();
  if (tag === 'input' || tag === 'textarea' || tag === 'select' || tag === 'form') {
    const a = (n.attributes ??= {});
    if (tag === 'input' && /^(password|email|tel|search|number|url)$/i.test(String(a.type || ''))) {
      a.type = 'text';
    }
    // Chrome ignores autocomplete=off for addresses and guesses from names and types, but it
    // never fills a read-only field; ids and names stay, so the recorded page's CSS still applies.
    if (tag !== 'form') {
      a.readonly = '';
      a.tabindex = '-1';
    }
    delete a.inputmode;
    a.autocomplete = 'off';
    a['data-1p-ignore'] = 'true';
    a['data-lpignore'] = 'true';
    a['data-bwignore'] = 'true';
    a['data-form-type'] = 'other';
  }
  n.childNodes?.forEach(defuseNode);
}

/** Defuses the recorded form fields of one event, in place. */
export function defuseInputs(e: RrwebEvent) {
  const d = e.data as Touched;
  if (!d) {
    return;
  }
  if (e.type === 2) {
    defuseNode(d.node);
  } else if (e.type === 3 && d.source === 0) {
    d.adds?.forEach((x) => defuseNode(x.node));
    // An attribute change back to type=password (a "show password" toggle).
    d.attributes?.forEach((x) => {
      if (x.attributes && /^(password|email|tel)$/i.test(String(x.attributes.type || ''))) {
        x.attributes.type = 'text';
      }
    });
  }
}
