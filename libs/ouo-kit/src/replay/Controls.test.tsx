// @vitest-environment jsdom
import React from 'react';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { Controls, mmss, type ControlsProps } from './Controls';

afterEach(cleanup);

const setup = (over: Partial<ControlsProps> = {}) => {
  const props: ControlsProps = { playing: false, offset: 20_000, total: 100_000, speed: 1, onPlay: vi.fn(), onSeek: vi.fn(), onSpeed: vi.fn(), ...over };
  render(<Controls {...props} />);
  const track = screen.getByRole('slider');
  // 1 px per second of the recording.
  track.getBoundingClientRect = () => ({ left: 0, width: 100, top: 0, height: 20, right: 100, bottom: 20, x: 0, y: 0, toJSON: () => ({}) });
  return { props, track };
};

describe('Controls', () => {
  it('previews while the knob is dragged and seeks on release', () => {
    const { props, track } = setup();
    fireEvent.pointerDown(track, { clientX: 30, pointerId: 1 });
    fireEvent.pointerMove(track, { clientX: 45, pointerId: 1 });
    expect(track.getAttribute('aria-valuenow')).toBe('45000');
    fireEvent.pointerUp(track, { clientX: 50, pointerId: 1 });
    expect(vi.mocked(props.onSeek).mock.calls).toEqual([
      [30_000, false],
      [45_000, false],
      [50_000, true],
    ]);
  });

  it('stops a seek at what has loaded, and says how much', () => {
    const { props, track } = setup({ buffered: 40_000 });
    fireEvent.pointerDown(track, { clientX: 90, pointerId: 1 });
    expect(props.onSeek).toHaveBeenLastCalledWith(40_000, false);
    expect(screen.getByText('loading 40 %')).toBeTruthy();
  });

  it('answers the keys, but not while the viewer types in a field', () => {
    const { props } = setup();
    fireEvent.keyDown(window, { key: 'ArrowRight' });
    fireEvent.keyDown(window, { key: 'ArrowLeft', shiftKey: true });
    fireEvent.keyDown(window, { key: 'K' });
    expect(vi.mocked(props.onSeek).mock.calls).toEqual([
      [25_000, true],
      [0, true],
    ]);
    expect(props.onPlay).toHaveBeenCalledWith(true);
    const input = document.body.appendChild(document.createElement('input'));
    fireEvent.keyDown(input, { key: 'l' });
    expect(props.onSeek).toHaveBeenCalledTimes(2);
    input.remove();
    // Space on a focused link stays the link's; arrows in a list box stay the list box's; a
    // role on a page-wide ancestor takes nothing away.
    const link = document.body.appendChild(document.createElement('a'));
    link.href = '#x';
    fireEvent.keyDown(link, { key: ' ' });
    const list = document.body.appendChild(document.createElement('div'));
    list.setAttribute('role', 'listbox');
    const option = list.appendChild(document.createElement('div'));
    fireEvent.keyDown(option, { key: 'ArrowRight' });
    expect(props.onPlay).toHaveBeenCalledTimes(1);
    expect(props.onSeek).toHaveBeenCalledTimes(2);
    const main = document.body.appendChild(document.createElement('div'));
    main.setAttribute('role', 'main');
    const inner = main.appendChild(document.createElement('div'));
    fireEvent.keyDown(inner, { key: ' ' });
    expect(props.onPlay).toHaveBeenCalledTimes(2);
    [link, list, main].forEach((el) => el.remove());
  });

  it('ends a drag the browser cancels and ignores a right click', () => {
    const { props, track } = setup();
    fireEvent.pointerDown(track, { clientX: 70, pointerId: 1, button: 2 });
    expect(props.onSeek).not.toHaveBeenCalled();
    fireEvent.pointerDown(track, { clientX: 30, pointerId: 1 });
    fireEvent.pointerCancel(track, { pointerId: 1 });
    expect(vi.mocked(props.onSeek).mock.calls).toEqual([
      [30_000, false],
      [30_000, true],
    ]);
    fireEvent.pointerMove(track, { clientX: 60, pointerId: 1 });
    expect(props.onSeek).toHaveBeenCalledTimes(2);
  });

  it('shows the time, the picked speed and the optional buttons', () => {
    const skip = { on: true, set: vi.fn() };
    const onFullscreen = vi.fn();
    const { props } = setup({ speed: 2, skip, onFullscreen, marks: [{ at: 50_000, kind: 'error' }] });
    expect(screen.getByText('0:20 / 1:40')).toBeTruthy();
    expect(screen.getByLabelText('Speed 2x').getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(screen.getByLabelText('Speed 4x'));
    expect(props.onSpeed).toHaveBeenCalledWith(4);
    fireEvent.click(screen.getByText('skip idle'));
    expect(skip.set).toHaveBeenCalledWith(false);
    fireEvent.click(screen.getByLabelText('Full screen'));
    expect(onFullscreen).toHaveBeenCalled();
    expect(document.querySelector<HTMLElement>('.ouo-mark-error')!.style.left).toBe('50%');
    // The stylesheet is on the page once.
    expect(document.querySelectorAll('#ouo-kit-player')).toHaveLength(1);
  });

  it('writes durations as m:ss', () => {
    expect([mmss(0), mmss(59_999), mmss(61_000), mmss(-5)]).toEqual(['0:00', '0:59', '1:01', '0:00']);
  });
});
