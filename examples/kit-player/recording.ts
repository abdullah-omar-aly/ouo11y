import type { Manifest } from '@ouo11y/kit';

// A made-up 40 second `rrweb/2` recording of a small shop page, as Sentry's browser SDK writes
// one: the page (full snapshot, mutations, mouse moves) and its breadcrumbs and spans as custom
// events. Cut into three chunks of NDJSON, described by a Muninn manifest.

export const START = Date.UTC(2026, 10, 30, 9, 0, 0);
const at = (s: number) => START + s * 1000;

const el = (id: number, tagName: string, childNodes: object[] = [], attributes: object = {}) => ({
  type: 2,
  id,
  tagName,
  attributes,
  childNodes,
});
const text = (id: number, textContent: string) => ({ type: 3, id, textContent });

const css = `body{font:16px system-ui;margin:24px;color:#222}button{font:inherit;padding:8px 16px;margin-right:8px}
#status{margin-top:16px;color:#555}input{font:inherit;padding:6px}`;

const page = {
  type: 0,
  id: 1,
  childNodes: [
    el(2, 'html', [
      el(3, 'head', [el(4, 'style', [{ type: 3, id: 5, textContent: css, isStyle: true }])]),
      el(6, 'body', [
        el(7, 'h1', [text(8, 'Your cart')]),
        el(9, 'p', [text(10, '2 items · 41.80')]),
        el(11, 'input', [], { type: 'email', name: 'email', value: 'someone@example.com' }),
        el(12, 'button', [text(13, 'Apply coupon')], { id: 'coupon' }),
        el(14, 'button', [text(15, 'Check out')], { id: 'checkout' }),
        el(16, 'p', [text(17, 'Ready.')], { id: 'status' }),
      ]),
    ]),
  ],
};

const status = (s: number, value: string) => ({
  type: 3,
  timestamp: at(s),
  data: { source: 0, texts: [{ id: 17, value }], attributes: [], removes: [], adds: [] },
});
const mouse = (s: number, x: number, y: number) => ({
  type: 3,
  timestamp: at(s),
  data: { source: 1, positions: [{ x, y, id: 6, timeOffset: 0 }] },
});
const click = (s: number, id: number, x: number, y: number) => ({
  type: 3,
  timestamp: at(s),
  data: { source: 2, type: 2, id, x, y },
});
const crumb = (s: number, payload: object) => ({
  type: 5,
  timestamp: at(s),
  data: { tag: 'breadcrumb', payload: { timestamp: at(s) / 1000, ...payload } },
});
const span = (s: number, ms: number, payload: object) => ({
  type: 5,
  timestamp: at(s),
  data: { tag: 'performanceSpan', payload: { startTimestamp: at(s) / 1000, endTimestamp: (at(s) + ms) / 1000, ...payload } },
});

const events = [
  { type: 4, timestamp: at(0), data: { href: 'https://shop.example.com/cart', width: 720, height: 420 } },
  { type: 2, timestamp: at(0), data: { node: page, initialOffset: { left: 0, top: 0 } } },
  span(0, 380, { op: 'navigation.navigate', description: 'https://shop.example.com/cart' }),
  mouse(3, 120, 200),
  mouse(6, 160, 230),
  click(8, 12, 170, 232),
  crumb(8, { category: 'ui.click', message: 'button#coupon' }),
  span(8.2, 140, { op: 'resource.fetch', description: '/api/coupons', data: { method: 'POST', statusCode: 200 } }),
  status(8.4, 'Coupon applied: 10% off.'),
  mouse(14, 260, 232),
  click(16, 14, 300, 232),
  crumb(16, { category: 'ui.click', message: 'button#checkout' }),
  span(16.1, 2100, { op: 'resource.fetch', description: '/api/orders', data: { method: 'POST', statusCode: 502 } }),
  crumb(18.3, { category: 'console', level: 'error', message: 'checkout failed: 502' }),
  status(18.3, 'Something went wrong. Try again.'),
  mouse(24, 290, 236),
  click(27, 14, 300, 232),
  crumb(27, { category: 'ui.click', message: 'button#checkout' }),
  span(27.1, 640, { op: 'resource.fetch', description: '/api/orders', data: { method: 'POST', statusCode: 201 } }),
  status(27.8, 'Order placed. Thank you!'),
  crumb(32, { category: 'navigation', data: { from: '/cart', to: '/orders/1042' } }),
  mouse(40, 200, 200),
];

// Three chunks: [0, 12), [12, 24), [24, 40].
const cuts = [at(12), at(24)];
const pieces = [0, 1, 2].map((i) =>
  events.filter((e) => (i === 0 || e.timestamp >= cuts[i - 1]) && (i === 2 || e.timestamp < cuts[i])),
);
const bodies = pieces.map((p) => new TextEncoder().encode(p.map((e) => JSON.stringify(e)).join('\n') + '\n'));

const REPLAY = '0123456789abcdef0123456789abcdef';
const STREAM = 'tab-1';

export const manifest: Manifest = {
  session_id: 'fedcba9876543210fedcba9876543210',
  replay_id: REPLAY,
  project: 'shop',
  state: 'complete',
  start_time: at(0),
  end_time: at(40),
  chunk_count: 3,
  byte_size: bodies.reduce((n, b) => n + b.byteLength, 0),
  streams: [
    {
      stream_id: STREAM,
      state: 'complete',
      start_time: at(0),
      end_time: at(40),
      end: null,
      missing: null,
      chunks: pieces.map((p, i) => ({
        sequence: i,
        segment_index: 0,
        keyframe: i === 0,
        start_time: p[0].timestamp,
        end_time: p[p.length - 1].timestamp,
        format: 'rrweb/2',
        encoding: 'identity',
        byte_size: bodies[i].byteLength,
        sha256: '',
        received_at: p[p.length - 1].timestamp,
        attributes: null,
      })),
    },
  ],
};

/** Stands in for a backend: answers a chunk after `delayMs`, the last one later still. */
export function serveChunk(stream: string, seq: number, delayMs = 300): Promise<ArrayBuffer> {
  const body = stream === STREAM ? bodies[seq] : undefined;
  return new Promise((resolve, reject) =>
    setTimeout(
      () => (body ? resolve(body.slice().buffer) : reject(new Error(`no chunk ${stream}/${seq}`))),
      seq === bodies.length - 1 ? delayMs * 6 : delayMs,
    ),
  );
}
