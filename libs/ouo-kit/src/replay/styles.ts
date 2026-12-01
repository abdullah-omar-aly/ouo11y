import { useEffect, useLayoutEffect, useState } from 'react';

// The players' look, as one stylesheet the kit adds to the page once: no CSS import for the
// caller's bundler and no theme library (rrweb's Replayer's own few rules are in it too). Every colour is a custom property with a fallback taken
// from the text colour around the player, so it reads in a light and a dark page as it is; a host
// sets the properties to match its own theme (a Grafana plugin from its theme, for example):
//
//   --ouo-player-text, --ouo-player-muted, --ouo-player-border, --ouo-player-bg,
//   --ouo-player-bar-bg, --ouo-player-hover, --ouo-player-accent, --ouo-player-accent-weak,
//   --ouo-player-error, --ouo-player-success, --ouo-player-tip-bg, --ouo-player-font-mono,
//   --ouo-player-radius, --ouo-player-min-height

const text = 'var(--ouo-player-text, currentColor)';
const muted = 'var(--ouo-player-muted, color-mix(in srgb, currentColor 65%, transparent))';
const faint = 'color-mix(in srgb, currentColor 30%, transparent)';
const border = 'var(--ouo-player-border, color-mix(in srgb, currentColor 18%, transparent))';
const accent = 'var(--ouo-player-accent, #3d71d9)';
const accentWeak = 'var(--ouo-player-accent-weak, color-mix(in srgb, #3d71d9 18%, transparent))';
const error = 'var(--ouo-player-error, #d10e5c)';
const success = 'var(--ouo-player-success, #1a7f4b)';
const mono = 'var(--ouo-player-font-mono, ui-monospace, SFMono-Regular, Menlo, monospace)';
const radius = 'var(--ouo-player-radius, 4px)';

export const CSS = `
.ouo-player{display:flex;flex-direction:column;height:100%;min-height:var(--ouo-player-min-height,360px);box-sizing:border-box;color:var(--ouo-player-text,inherit);background:var(--ouo-player-bg,transparent);border-radius:${radius};overflow:hidden}
.ouo-player-stage{flex:1;min-height:0;position:relative;overflow:hidden;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:8px}
.ouo-player-hatch{background-image:repeating-linear-gradient(135deg,transparent 0 8px,color-mix(in srgb,currentColor 7%,transparent) 8px 9px)}
.ouo-player-frame{position:relative;overflow:hidden;flex:none;box-shadow:0 1px 6px rgba(0,0,0,.3)}
.ouo-player-mount{transform-origin:0 0;position:absolute;left:0;top:0}
.ouo-player-mount .replayer-wrapper{position:absolute;left:0;top:0;transform:none;margin:0}
.ouo-player-mount .replayer-wrapper iframe{pointer-events:none;border:0;background:#fff}
.ouo-player-mount .replayer-mouse{position:absolute;width:20px;height:20px;transition:left .05s linear,top .05s linear;background:no-repeat center/contain url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 20 20'%3E%3Cpath d='M3 2l13 7-6 1.5L7.5 17z' fill='%23fff' stroke='%23000' stroke-width='1.2' stroke-linejoin='round'/%3E%3C/svg%3E");border-color:transparent}
.ouo-player-mount .replayer-mouse::after{content:'';display:inline-block;width:20px;height:20px;border-radius:50%;background:${accent};transform:translate(-50%,-50%);opacity:.3}
.ouo-player-mount .replayer-mouse.active::after{animation:ouo-click .2s ease-in-out 1}
.ouo-player-mount .replayer-mouse.touch-device{background-image:none;width:70px;height:70px;margin:-37px 0 0 -37px;border:4px solid transparent;border-radius:50%;transition:left 0s linear,top 0s linear,border-color .2s ease-in-out}
.ouo-player-mount .replayer-mouse.touch-device.touch-active{border-color:${accent};transition:left .25s linear,top .25s linear,border-color .2s ease-in-out}
.ouo-player-mount .replayer-mouse.touch-device::after{opacity:0}
.ouo-player-mount .replayer-mouse.touch-device.active::after{animation:ouo-click .2s ease-in-out 1}
.ouo-player-mount .replayer-mouse-tail{position:absolute;pointer-events:none}
@keyframes ouo-click{0%{opacity:.3;width:20px;height:20px}50%{opacity:.5;width:10px;height:10px}}
.ouo-player-note{color:${muted};font-size:12px;padding:2px 8px}
.ouo-player-error{color:${error};padding:4px 8px}
.ouo-player-empty{color:${muted};padding:24px;text-align:center}
.ouo-player-loading{display:flex;flex-direction:column;gap:8px;padding:48px 16px;color:${muted};font-size:12px}
.ouo-player-progress{height:4px;border-radius:2px;background:${border};overflow:hidden}
.ouo-player-progress>div{height:100%;background:${accent};transition:width 200ms ease}
.ouo-player-picker{font-size:12px;padding:4px 8px;color:${muted}}
.ouo-controls{border-top:1px solid ${border};background:var(--ouo-player-bar-bg,color-mix(in srgb,currentColor 4%,transparent));padding:4px 12px;user-select:none;-webkit-user-select:none}
.ouo-controls-track{position:relative;height:20px;cursor:pointer;touch-action:none;outline:none}
.ouo-controls-track:focus-visible{box-shadow:0 0 0 2px ${accent}}
.ouo-controls-rail{position:absolute;left:0;right:0;top:8px;height:4px;border-radius:2px;background:${border};overflow:hidden}
.ouo-controls-done{position:relative;height:100%;background:${accent}}
.ouo-controls-buffered{position:absolute;left:0;top:0;height:100%;background:${faint}}
.ouo-controls-knob{position:absolute;top:4px;width:12px;height:12px;margin-left:-6px;box-sizing:border-box;border-radius:50%;background:${accent};border:2px solid var(--ouo-player-bg,#fff);pointer-events:none}
.ouo-controls-mark{position:absolute;top:1px;width:3px;height:6px;margin-left:-1px;border-radius:1px;pointer-events:none;opacity:.9}
.ouo-mark-error{background:${error};height:8px}
.ouo-mark-tap{background:${accent}}
.ouo-mark-page{background:${success}}
.ouo-mark-other{background:${faint}}
.ouo-controls-tip{position:absolute;bottom:20px;transform:translateX(-50%);background:var(--ouo-player-tip-bg,Canvas);color:${text};border:1px solid ${border};border-radius:${radius};padding:0 4px;font-family:${mono};font-size:12px;pointer-events:none;white-space:nowrap}
.ouo-controls-row{display:flex;align-items:center;gap:8px;flex-wrap:wrap}
.ouo-controls-grow{flex:1}
.ouo-controls-time{font-family:${mono};font-size:12px;font-variant-numeric:tabular-nums;white-space:nowrap}
.ouo-controls-icon{display:inline-flex;align-items:center;justify-content:center;border:0;background:transparent;color:${muted};border-radius:${radius};padding:2px;cursor:pointer}
.ouo-controls-icon:hover{color:${text};background:var(--ouo-player-hover,color-mix(in srgb,currentColor 10%,transparent))}
.ouo-controls-btn{border:1px solid ${border};background:transparent;color:${muted};border-radius:${radius};padding:0 6px;font:inherit;font-size:12px;line-height:20px;cursor:pointer}
.ouo-controls-btn[aria-pressed="true"]{background:${accentWeak};color:${text};border-color:${accent}}
`;

const STYLE_ID = 'ouo-kit-player';

/** Adds the players' stylesheet to the page once. */
export function useKitStyles() {
  useLayoutEffect(() => {
    if (typeof document === 'undefined' || document.getElementById(STYLE_ID)) {
      return;
    }
    const el = document.createElement('style');
    el.id = STYLE_ID;
    el.textContent = CSS;
    document.head.appendChild(el);
  }, []);
}

/**
 * The inner size of an element, kept current with a ResizeObserver. Returns a callback ref, so the
 * element may appear after the first render (a player that waits for its data).
 */
export function useBox(): [(el: HTMLElement | null) => void, { w: number; h: number } | undefined] {
  const [el, setEl] = useState<HTMLElement | null>(null);
  const [box, setBox] = useState<{ w: number; h: number }>();
  useEffect(() => {
    if (!el || typeof ResizeObserver === 'undefined') {
      return;
    }
    const measure = () =>
      setBox((b) => (b && b.w === el.clientWidth && b.h === el.clientHeight ? b : { w: el.clientWidth, h: el.clientHeight }));
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(el);
    return () => ro.disconnect();
  }, [el]);
  return [setEl, box];
}

/** The scale that fits a w x h picture into a box, whole, without scrolling. */
export function fitScale(w: number, h: number, box: { w: number; h: number } | undefined): number {
  if (!box || w <= 0 || h <= 0 || box.w <= 0 || box.h <= 0) {
    return 0;
  }
  return Math.min(box.w / w, box.h / h);
}
