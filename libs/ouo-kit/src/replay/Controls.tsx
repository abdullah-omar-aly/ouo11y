import React, { useEffect, useRef, useState } from 'react';
import { useKitStyles } from './styles';

// The players' own controls: play, 10 seconds back and forward, a scrubber you can click or
// drag (with the session's activity marked on it), the time, speed, skip idle and full screen.
// Keys, anywhere on the page but in a text field: Space or K plays and pauses, ← → move 5 s,
// J L 10 s, Shift with an arrow 30 s. Colours: the custom properties in styles.ts.

/** How far the back and forward buttons (and J, L) move. */
export const JUMP_MS = 10_000;

/** The speeds both players offer. */
export const SPEEDS = [1, 2, 4, 8];

/** What a mark on the scrubber stands for; each kind has its own colour. */
export type MarkKind = 'error' | 'tap' | 'page' | 'other';

/** A moment of the session marked on the scrubber, as Sentry's player does. */
export interface ReplayMark {
  /** Epoch ms. */
  time: number;
  kind: MarkKind;
}

/** What a player's ref offers: the page beside it (a timeline, a list of errors) can move it. */
export interface SeekHandle {
  /** Moves the player to an epoch ms; it keeps playing or stays paused. */
  seek: (epochMs: number) => void;
}

/**
 * Where a player is: `offsetMs` from the recording's start (what its clock shows) and the same
 * moment as `epochMs`.
 */
export type OnTime = (offsetMs: number, epochMs: number) => void;

/** A mark placed on the scrubber, in ms from the recording's start. */
export interface ControlsMark {
  at: number;
  kind: MarkKind;
}

/** `m:ss` of a duration in ms. */
export const mmss = (ms: number) => {
  const s = Math.max(0, Math.floor(ms / 1000));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

// A circular arrow with "10" in it, as video players draw it; `back` turns it the other way.
function JumpIcon({ back }: { back?: boolean }) {
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true">
      <g transform={back ? undefined : 'translate(24 0) scale(-1 1)'} fill="none" stroke="currentColor" strokeWidth="1.8">
        <path d="M4.5 12a7.5 7.5 0 1 0 2.2-5.3" strokeLinecap="round" />
        <path d="M6.4 2.8v4.2h4.2" strokeLinecap="round" strokeLinejoin="round" />
      </g>
      <text x="12" y="15.6" textAnchor="middle" fontSize="7.5" fontWeight="600" fill="currentColor" fontFamily="sans-serif">
        10
      </text>
    </svg>
  );
}

function PlayIcon({ playing }: { playing: boolean }) {
  return (
    <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor">
      {playing ? <path d="M7 5h3.5v14H7zM13.5 5H17v14h-3.5z" /> : <path d="M8 5.5v13l10.5-6.5z" />}
    </svg>
  );
}

function ExpandIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8">
      <path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

// Keys go to the player unless the viewer is typing or the focus is on something of the page
// that uses the key itself: Space presses a focused link, button or other control, and arrows
// move inside a focused tab list, menu, list box or slider (the player's own scrubber included,
// which takes them the same way).
const typing = (el: EventTarget | null, key: string) =>
  typeof HTMLElement !== 'undefined' &&
  el instanceof HTMLElement &&
  (el.isContentEditable ||
    /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName) ||
    (key === ' ' && !!el.closest(PRESSABLE)) ||
    (/^Arrow/.test(key) && !!el.closest(ARROWED)));

const PRESSABLE = 'a[href],button,summary,[role=button],[role=link],[role=checkbox],[role=radio],[role=switch],[role=tab],[role=menuitem],[role=option]';
const ARROWED = '[role=tablist],[role=menu],[role=menubar],[role=listbox],[role=radiogroup],[role=tree],[role=grid],[role=slider]:not(.ouo-controls-track)';

export interface ControlsProps {
  playing: boolean;
  /** Where the player is, in ms from the recording's start. */
  offset: number;
  /** The recording's length in ms. */
  total: number;
  /** ms of the recording read so far while it still loads: the scrubber shows it, seeks stop there. */
  buffered?: number;
  speed: number;
  speeds?: number[];
  marks?: ControlsMark[];
  onPlay: (play: boolean) => void;
  /** `final` is false while the knob is dragged (a preview) and true on release. */
  onSeek: (ms: number, final: boolean) => void;
  onSpeed: (x: number) => void;
  /** Skip idle stretches: shown when given. */
  skip?: { on: boolean; set: (on: boolean) => void };
  /** Full screen: shown when given. */
  onFullscreen?: () => void;
}

/** The transport bar both players use; usable on its own under a player of the caller's. */
export function Controls(props: ControlsProps) {
  const { playing, offset, total, buffered, speed, speeds = SPEEDS, marks, onPlay, onSeek, onSpeed, skip, onFullscreen } = props;
  useKitStyles();
  const bar = useRef<HTMLDivElement>(null);
  const [drag, setDrag] = useState<number>();
  const [hover, setHover] = useState<number>();
  const limit = buffered ?? total;
  const at = (clientX: number) => {
    const r = bar.current!.getBoundingClientRect();
    const f = r.width > 0 ? (clientX - r.left) / r.width : 0;
    return Math.min(limit, Math.round(Math.min(1, Math.max(0, f)) * total));
  };
  const jump = (ms: number) => onSeek(Math.max(0, Math.min(limit, offset + ms)), true);

  // The keys, read from the window so they work wherever the focus is (not while typing).
  const keys = useRef({ jump, onPlay, playing });
  useEffect(() => {
    keys.current = { jump, onPlay, playing };
  });
  useEffect(() => {
    const down = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey || typing(e.target, e.key)) {
        return;
      }
      const k = keys.current;
      const step = e.shiftKey ? 30_000 : 5_000;
      const act: Record<string, () => void> = {
        ArrowLeft: () => k.jump(-step),
        ArrowRight: () => k.jump(step),
        j: () => k.jump(-JUMP_MS),
        J: () => k.jump(-JUMP_MS),
        l: () => k.jump(JUMP_MS),
        L: () => k.jump(JUMP_MS),
        ' ': () => k.onPlay(!k.playing),
        k: () => k.onPlay(!k.playing),
        K: () => k.onPlay(!k.playing),
      };
      const f = act[e.key];
      if (f) {
        e.preventDefault();
        f();
      }
    };
    window.addEventListener('keydown', down);
    return () => window.removeEventListener('keydown', down);
  }, []);

  const shown = drag ?? offset;
  const pct = (ms: number) => `${total > 0 ? (100 * Math.min(ms, total)) / total : 0}%`;
  const loading = buffered !== undefined && buffered < total;
  return (
    <div className="ouo-controls">
      <div
        ref={bar}
        className="ouo-controls-track"
        role="slider"
        aria-label="Position in the recording"
        aria-valuemin={0}
        aria-valuemax={total}
        aria-valuenow={Math.round(shown)}
        aria-valuetext={`${mmss(shown)} of ${mmss(total)}`}
        tabIndex={0}
        onPointerDown={(e) => {
          if (e.button !== 0) {
            return; // a right or middle click does not seek
          }
          e.currentTarget.setPointerCapture?.(e.pointerId);
          const ms = at(e.clientX);
          setDrag(ms);
          onSeek(ms, false);
        }}
        onPointerMove={(e) => {
          const ms = at(e.clientX);
          setHover(ms);
          if (drag !== undefined) {
            setDrag(ms);
            onSeek(ms, false);
          }
        }}
        onPointerUp={(e) => {
          if (drag !== undefined) {
            onSeek(at(e.clientX), true);
            setDrag(undefined);
          }
        }}
        onPointerCancel={() => {
          // The browser took the pointer (a touch scroll, a system gesture): the drag ends where it is.
          if (drag !== undefined) {
            onSeek(drag, true);
            setDrag(undefined);
          }
        }}
        onPointerLeave={() => setHover(undefined)}
      >
        <div className="ouo-controls-rail">
          {loading && <div className="ouo-controls-buffered" style={{ width: pct(buffered!) }} />}
          <div className="ouo-controls-done" style={{ width: pct(shown) }} />
        </div>
        {(marks ?? []).map((m, i) => (
          <span key={i} data-kind={m.kind} className={`ouo-controls-mark ouo-mark-${m.kind}`} style={{ left: pct(m.at) }} />
        ))}
        <span className="ouo-controls-knob" style={{ left: pct(shown) }} />
        {hover !== undefined && (
          <span className="ouo-controls-tip" style={{ left: pct(hover) }}>
            {mmss(hover)}
          </span>
        )}
      </div>
      <div className="ouo-controls-row">
        <button type="button" className="ouo-controls-icon" onClick={() => jump(-JUMP_MS)} title="Back 10 s (J; ← 5 s, Shift+← 30 s)" aria-label="Back 10 seconds">
          <JumpIcon back />
        </button>
        <button
          type="button"
          className="ouo-controls-icon"
          onClick={() => onPlay(!playing)}
          title={playing ? 'Pause (Space or K)' : 'Play (Space or K)'}
          aria-label={playing ? 'Pause' : 'Play'}
        >
          <PlayIcon playing={playing} />
        </button>
        <button type="button" className="ouo-controls-icon" onClick={() => jump(JUMP_MS)} title="Forward 10 s (L; → 5 s, Shift+→ 30 s)" aria-label="Forward 10 seconds">
          <JumpIcon />
        </button>
        <span className="ouo-controls-time">
          {mmss(shown)} / {mmss(total)}
        </span>
        {loading && (
          <span className="ouo-player-note" title="The rest of the recording is still loading; you can watch what is in">
            loading {Math.round((100 * buffered!) / Math.max(1, total))} %
          </span>
        )}
        <span className="ouo-controls-grow" />
        {skip && (
          <button type="button" className="ouo-controls-btn" aria-pressed={skip.on} onClick={() => skip.set(!skip.on)} title="Jump over stretches where nothing happens">
            skip idle
          </button>
        )}
        {speeds.map((x) => (
          <button type="button" key={x} className="ouo-controls-btn" aria-pressed={speed === x} aria-label={`Speed ${x}x`} onClick={() => onSpeed(x)}>
            {x}×
          </button>
        ))}
        {onFullscreen && (
          <button type="button" className="ouo-controls-icon" onClick={onFullscreen} title="Full screen" aria-label="Full screen">
            <ExpandIcon />
          </button>
        )}
      </div>
    </div>
  );
}
