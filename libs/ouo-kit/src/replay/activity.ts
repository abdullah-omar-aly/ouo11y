import type { MarkKind, ReplayMark } from './Controls';
import type { RrwebEvent } from './rrweb';

// What Sentry's browser SDK writes into an `rrweb/2` recording besides the page itself: rrweb
// custom events (type 5) tagged `breadcrumb` (clicks, navigation, console) and `performanceSpan`
// (page loads, fetch and XHR calls). Sentry's own replay viewer builds its Activity, Console and
// Network tabs from the same events; `recordedActivity` reads them for a list beside the player
// and `activityMarks` puts them on its scrubber. Request and response bodies and headers, when
// the SDK captures them, are left unread.

/** A step of the user: a click, a page, anything else the SDK left a breadcrumb for. */
export interface RecordedStep {
  /** Epoch ms. */
  time: number;
  kind: Exclude<MarkKind, 'error'>;
  title: string;
  detail?: string;
}

/** A page load or a fetch / XHR call. */
export interface RecordedCall {
  /** Epoch ms. */
  time: number;
  method: string;
  url: string;
  status?: number;
  /** It answered 5xx or never answered (status 0). */
  failed: boolean;
  /** Whole ms. */
  durationMs: number;
  type: 'fetch' | 'xhr' | 'navigate';
}

/** A console line. */
export interface RecordedConsole {
  /** Epoch ms. */
  time: number;
  level: string;
  text: string;
}

/** The activity in a recording, each list sorted by time. */
export interface RecordedActivity {
  steps: RecordedStep[];
  calls: RecordedCall[];
  console: RecordedConsole[];
}

interface Crumb {
  timestamp?: number;
  category?: string;
  message?: string;
  level?: string;
  data?: { to?: string };
}

interface Span {
  op?: string;
  description?: string;
  startTimestamp?: number;
  endTimestamp?: number;
  data?: { method?: string; statusCode?: number };
}

/** The path and query of a URL, or the text as it is when it is not one. */
const pathOf = (url = '') => {
  try {
    const u = new URL(url, 'http://localhost');
    return u.pathname + u.search;
  } catch {
    return url;
  }
};

/** Reads the steps, calls and console lines Sentry's SDK recorded in an `rrweb/2` recording. */
export function recordedActivity(events: readonly RrwebEvent[]): RecordedActivity {
  const out: RecordedActivity = { steps: [], calls: [], console: [] };
  for (const e of events) {
    if (e.type !== 5) {
      continue;
    }
    const { tag, payload } = (e.data ?? {}) as { tag?: string; payload?: unknown };
    if (tag === 'breadcrumb' && payload) {
      const c = payload as Crumb;
      // Breadcrumbs are in epoch seconds.
      const time = typeof c.timestamp === 'number' ? c.timestamp * 1000 : e.timestamp;
      switch (c.category) {
        case 'ui.click':
        case 'ui.tap':
          out.steps.push({ time, kind: 'tap', title: 'Clicked', detail: c.message });
          break;
        case 'navigation':
          out.steps.push({ time, kind: 'page', title: 'Navigation', detail: c.data?.to });
          break;
        case 'console':
          out.console.push({ time, level: c.level ?? 'log', text: c.message ?? '' });
          break;
        case 'ui.focus':
        case 'ui.blur':
          // The browser tab gaining or losing focus: Sentry's viewer leaves these out too.
          break;
        default:
          // `replay.*` crumbs are the SDK's own bookkeeping (mutation counts, hydration).
          if (c.category && !c.category.startsWith('replay.')) {
            out.steps.push({ time, kind: 'other', title: c.category, detail: c.message });
          }
      }
    } else if (tag === 'performanceSpan' && payload) {
      const s = payload as Span;
      const start = s.startTimestamp ?? e.timestamp / 1000;
      const time = start * 1000;
      // Spans are in epoch seconds; the duration is rounded to whole ms.
      const durationMs = Math.max(0, Math.round(((s.endTimestamp ?? start) - start) * 1000));
      if (s.op === 'navigation.navigate' || s.op === 'navigation.reload') {
        out.steps.push({ time, kind: 'page', title: 'Page load', detail: pathOf(s.description) });
        out.calls.push({ time, method: 'GET', url: s.description ?? '', failed: false, durationMs, type: 'navigate' });
      } else if (s.op === 'resource.fetch' || s.op === 'resource.xhr') {
        out.calls.push({
          time,
          method: s.data?.method ?? 'GET',
          url: s.description ?? '',
          status: s.data?.statusCode,
          failed: s.data?.statusCode !== undefined && (s.data.statusCode === 0 || s.data.statusCode >= 500),
          durationMs,
          type: s.op === 'resource.fetch' ? 'fetch' : 'xhr',
        });
      }
    }
  }
  const byTime = (a: { time: number }, b: { time: number }) => a.time - b.time;
  out.steps.sort(byTime);
  out.calls.sort(byTime);
  out.console.sort(byTime);
  return out;
}

/**
 * The scrubber marks of a recording's activity: every step, plus an `error` for each call that
 * answered 5xx or failed outright (status 0) and each console error.
 */
export function activityMarks(a: RecordedActivity): ReplayMark[] {
  const marks: ReplayMark[] = a.steps.map((s) => ({ time: s.time, kind: s.kind }));
  for (const c of a.calls) {
    if (c.failed) {
      marks.push({ time: c.time, kind: 'error' });
    }
  }
  for (const c of a.console) {
    if (c.level === 'error') {
      marks.push({ time: c.time, kind: 'error' });
    }
  }
  return marks.sort((x, y) => x.time - y.time);
}
