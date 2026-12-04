import { describe, expect, it } from 'vitest';
import { activityMarks, recordedActivity } from './activity';
import type { RrwebEvent } from './rrweb';

const T = 1_764_000_000_000; // epoch ms of the recording's start
const crumb = (at: number, payload: object): RrwebEvent => ({
  type: 5,
  timestamp: T + at,
  data: { tag: 'breadcrumb', payload: { timestamp: (T + at) / 1000, ...payload } },
});
const span = (at: number, ms: number, payload: object): RrwebEvent => ({
  type: 5,
  timestamp: T + at,
  data: { tag: 'performanceSpan', payload: { startTimestamp: (T + at) / 1000, endTimestamp: (T + at + ms) / 1000, ...payload } },
});

// What Sentry's browser SDK writes into a recording, as seen in a pilot's recordings: the page's
// own events (types 2 to 4) and custom events (type 5) for its breadcrumbs and spans.
const recording: RrwebEvent[] = [
  { type: 4, timestamp: T, data: { href: 'https://shop.example.com/', width: 800, height: 600 } },
  { type: 2, timestamp: T + 1, data: { node: {} } },
  span(0, 420, { op: 'navigation.navigate', description: 'https://shop.example.com/cart?step=2' }),
  crumb(5000, { category: 'ui.click', message: 'button.checkout' }),
  span(5100, 230, { op: 'resource.fetch', description: 'https://api.example.com/orders', data: { method: 'POST', statusCode: 502 } }),
  span(5200, 80, { op: 'resource.xhr', description: '/api/me', data: { statusCode: 200 } }),
  crumb(6000, { category: 'console', level: 'error', message: 'order failed' }),
  crumb(6500, { category: 'ui.blur' }),
  crumb(6600, { category: 'replay.mutations', message: 'many' }),
  crumb(7000, { category: 'navigation', data: { from: '/cart', to: '/help' } }),
  crumb(4000, { category: 'custom.step', message: 'coupon applied' }), // out of order
  { type: 5, timestamp: T + 8000, data: { tag: 'options', payload: { sessionSampleRate: 1 } } },
  { type: 5, timestamp: T + 9000, data: { tag: 'breadcrumb' } }, // no payload
  { type: 3, timestamp: T + 9500, data: { source: 2 } },
];

describe('recordedActivity', () => {
  const a = recordedActivity(recording);

  it('reads steps from clicks, navigation, page loads and other breadcrumbs, sorted', () => {
    expect(a.steps).toEqual([
      { time: T, kind: 'page', title: 'Page load', detail: '/cart?step=2' },
      { time: T + 4000, kind: 'other', title: 'custom.step', detail: 'coupon applied' },
      { time: T + 5000, kind: 'tap', title: 'Clicked', detail: 'button.checkout' },
      { time: T + 7000, kind: 'page', title: 'Navigation', detail: '/help' },
    ]);
  });

  it('reads page loads and fetch / XHR calls with method, status and duration', () => {
    expect(a.calls).toEqual([
      { time: T, method: 'GET', url: 'https://shop.example.com/cart?step=2', failed: false, durationMs: 420, type: 'navigate' },
      { time: T + 5100, method: 'POST', url: 'https://api.example.com/orders', status: 502, failed: true, durationMs: 230, type: 'fetch' },
      { time: T + 5200, method: 'GET', url: '/api/me', status: 200, failed: false, durationMs: 80, type: 'xhr' },
    ]);
  });

  it('reads console lines and leaves focus and replay bookkeeping out', () => {
    expect(a.console).toEqual([{ time: T + 6000, level: 'error', text: 'order failed' }]);
    expect(a.steps.some((s) => s.title.startsWith('replay.') || s.title.startsWith('ui.'))).toBe(false);
  });

  it('answers empty lists for a recording without custom events', () => {
    expect(recordedActivity(recording.filter((e) => e.type !== 5))).toEqual({ steps: [], calls: [], console: [] });
  });

  it('takes the time from the payload (epoch seconds), not the event', () => {
    const late = (e: RrwebEvent): RrwebEvent => ({ ...e, timestamp: e.timestamp + 900 });
    const a2 = recordedActivity([
      late(crumb(1000, { category: 'ui.click', message: 'a' })),
      late(span(2000, 50, { op: 'resource.fetch', description: '/x', data: { statusCode: 200 } })),
    ]);
    expect(a2.steps[0].time).toBe(T + 1000);
    expect(a2.calls[0].time).toBe(T + 2000);
  });

  it('falls back to the event time when a span has no start', () => {
    const e: RrwebEvent = {
      type: 5,
      timestamp: T + 300,
      data: { tag: 'performanceSpan', payload: { op: 'resource.xhr', description: '/y', endTimestamp: (T + 350) / 1000 } },
    };
    expect(recordedActivity([e]).calls).toEqual([
      { time: T + 300, method: 'GET', url: '/y', status: undefined, failed: false, durationMs: 50, type: 'xhr' },
    ]);
  });

  it('falls back to the event time when a breadcrumb has none', () => {
    const e: RrwebEvent = { type: 5, timestamp: T + 42, data: { tag: 'breadcrumb', payload: { category: 'ui.tap' } } };
    expect(recordedActivity([e]).steps).toEqual([{ time: T + 42, kind: 'tap', title: 'Clicked', detail: undefined }]);
  });
});

describe('activityMarks', () => {
  it('marks every step, failed and 5xx calls and console errors, by time', () => {
    expect(activityMarks(recordedActivity(recording))).toEqual([
      { time: T, kind: 'page' },
      { time: T + 4000, kind: 'other' },
      { time: T + 5000, kind: 'tap' },
      { time: T + 5100, kind: 'error' },
      { time: T + 6000, kind: 'error' },
      { time: T + 7000, kind: 'page' },
    ]);
  });

  it('marks a failed call but not a 4xx', () => {
    const marks = activityMarks({
      steps: [],
      console: [],
      calls: [
        { time: 1, method: 'GET', url: '/a', status: 0, failed: true, durationMs: 0, type: 'fetch' },
        { time: 2, method: 'GET', url: '/b', status: 404, failed: false, durationMs: 0, type: 'fetch' },
      ],
    });
    expect(marks).toEqual([{ time: 1, kind: 'error' }]);
  });
});
