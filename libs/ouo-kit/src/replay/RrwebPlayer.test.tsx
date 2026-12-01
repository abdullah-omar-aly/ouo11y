// @vitest-environment jsdom
import React from 'react';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { SeekHandle } from './Controls';
import { RrwebFeed, type RrwebEvent } from './rrweb';
import { RrwebPlayer } from './RrwebPlayer';

// rrweb's Replayer needs a laid-out iframe; the stand-in keeps the events it is given and the
// calls the player makes, which is what is under test.
const { made, FakeReplayer } = vi.hoisted(() => {
  const made: FakeReplayer[] = [];
  class FakeReplayer {
  events: RrwebEvent[];
  calls: string[] = [];
  config: Record<string, unknown> = {};
  constructor(events: RrwebEvent[]) {
    this.events = [...events];
    made.push(this);
  }
  on() {}
  getMetaData() {
    return { totalTime: this.events[this.events.length - 1].timestamp - this.events[0].timestamp };
  }
  getCurrentTime() {
    return 0;
  }
  addEvent(e: RrwebEvent) {
    this.events.push(e);
  }
  play(ms: number) {
    this.calls.push(`play ${ms}`);
  }
  pause(ms: number) {
    this.calls.push(`pause ${ms}`);
  }
  setConfig(c: Record<string, unknown>) {
    Object.assign(this.config, c);
  }
  destroy() {
    this.calls.push('destroy');
  }
}
  return { made, FakeReplayer };
});
type FakeReplayer = InstanceType<typeof FakeReplayer>;
vi.mock('@rrweb/replay', () => ({ Replayer: FakeReplayer }));

beforeEach(() => {
  made.length = 0;
});
afterEach(cleanup);

const meta: RrwebEvent = { type: 4, timestamp: 1000, data: { width: 1280, height: 720 } };
const snap: RrwebEvent = { type: 2, timestamp: 1000 };

describe('RrwebPlayer', () => {
  it('waits for the first full snapshot, then adds what arrives to the same Replayer', async () => {
    const feed = new RrwebFeed();
    render(<RrwebPlayer feed={feed} expectedEnd={61_000} />);
    expect(screen.getByText('Waiting for the first page…')).toBeTruthy();
    act(() => feed.push([meta]));
    expect(made).toHaveLength(0);
    act(() => feed.push([snap, { type: 3, timestamp: 11_000 }]));
    expect(made).toHaveLength(1);
    // The scrubber is the manifest's length while the rest loads, and says how much is in.
    expect(screen.getByText('0:00 / 1:00')).toBeTruthy();
    expect(screen.getByText('loading 17 %')).toBeTruthy();
    act(() => feed.push([{ type: 3, timestamp: 61_000 }]));
    act(() => feed.finish());
    expect(made).toHaveLength(1);
    expect(made[0].events).toHaveLength(4);
    expect(screen.queryByText(/loading/)).toBeNull();
  });

  it('seeks to an epoch ms through its ref and reports the time', () => {
    const ref = React.createRef<SeekHandle>();
    const onTime = vi.fn();
    render(<RrwebPlayer ref={ref} feed={RrwebFeed.of([meta, snap, { type: 3, timestamp: 31_000 }])} onTime={onTime} />);
    act(() => ref.current!.seek(11_000));
    expect(made[0].calls).toContain('pause 10000');
    expect(onTime).toHaveBeenLastCalledWith(10_000, 11_000);
    fireEvent.click(screen.getByLabelText('Play'));
    expect(made[0].calls[made[0].calls.length - 1]).toBe('play 10000');
    fireEvent.click(screen.getByLabelText('Speed 4x'));
    fireEvent.click(screen.getByText('skip idle'));
    expect(made[0].config).toEqual({ speed: 4, skipInactive: false });
  });

  it('places the marks that fall inside the recording', () => {
    const marks = [
      { time: 500, kind: 'page' as const },
      { time: 11_000, kind: 'tap' as const },
    ];
    render(<RrwebPlayer feed={RrwebFeed.of([meta, snap, { type: 3, timestamp: 21_000 }])} marks={marks} />);
    const placed = document.querySelectorAll<HTMLElement>('.ouo-controls-mark');
    expect([...placed].map((m) => [m.dataset.kind, m.style.left])).toEqual([['tap', '50%']]);
  });

  it('destroys its Replayer when it unmounts', () => {
    const { unmount } = render(<RrwebPlayer feed={RrwebFeed.of([meta, snap, { type: 3, timestamp: 2000 }])} />);
    unmount();
    expect(made[0].calls).toContain('destroy');
  });
});
