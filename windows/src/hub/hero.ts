// The coloured band on top of each page of the SAN window: a deep black
// with the page's colour breathing in a corner, particles that drift all the
// time and move away from the pointer, and the page's little SanBots walking on
// its floor — they hop, look around, wave, and react when poked. Also the
// glowing cards and the SanBots of empty pages. Port of FlowHubSanBots.swift.
//
// One animation loop draws every live canvas; it stops when none is left or
// the window is hidden, so a hidden window costs nothing, and skips the ones
// scrolled out of sight.

import { BotEngine, hexToRGB } from "../sandroid/engine";
import { frameDue, frameInterval, onScreen, shouldAnimate } from "./frames";
import type { BotEmoteName, BotStateName } from "../core/layout";
import type { Outfit } from "../sandroid/wardrobe";

interface Animated {
  el: HTMLCanvasElement;
  draw(dt: number, t: number): void;
  /** Pages are built before they are put in the window: dropped only once gone. */
  shown?: boolean;
  born?: number;
}

const live = new Set<Animated>();
let frame: number | null = null;
/** The stand-in timer while the webview gives no animation frames (see `ask`). */
let fallback: number | null = null;
/** No animation frame came after the last ask: the timer drives the loop. */
let starved = false;
let last = performance.now();
/** When the last frame was drawn: frames in between are skipped (`frameDue`). */
let lastDrawn = -Infinity;
const start = performance.now();
/** The SAN window is on screen, as Rust last said (`setWindowShown`). */
let windowShown = true;

function running(): boolean {
  // WebView2 can leave a window created hidden reporting "hidden" once shown:
  // focused, it is in front of the user whatever the page thinks.
  const visibility = document.hasFocus?.() ? "visible" : document.visibilityState;
  return shouldAnimate(live.size, visibility, windowShown);
}

function loop(now: number) {
  frame = null;
  if (fallback !== null) {
    window.clearTimeout(fallback);
    fallback = null;
  }
  if (!frameDue(now, lastDrawn, frameInterval(document.hasFocus?.() ?? true))) {
    if (running()) ask();
    return;
  }
  lastDrawn = now;
  // Up to 0.12 s, so the walks and the drift keep their speed at 10 frames a second.
  const dt = Math.min(0.12, (now - last) / 1000);
  last = now;
  const t = (now - start) / 1000;
  stepVoice(dt, now);
  for (const a of live) {
    if (!a.el.isConnected) {
      // Built but not shown yet: wait for it (a few seconds at most).
      if (a.shown || now - (a.born ??= now) > 5000) live.delete(a);
      continue;
    }
    a.shown = true;
    if (onScreen(a.el.getBoundingClientRect(), window.innerWidth, window.innerHeight)) a.draw(dt, t);
  }
  if (running()) ask();
}

/**
 * The next frame. WebView2 gives a window created hidden no animation frames
 * until something wakes its compositor, so a timer stands in when
 * none comes: the bands stay alive at 30 frames a second instead of frozen,
 * and the loop goes back to real frames the moment one arrives.
 */
function ask() {
  frame = requestAnimationFrame((now) => {
    starved = false;
    loop(now);
  });
  fallback = window.setTimeout(() => {
    fallback = null;
    if (frame === null) return;
    cancelAnimationFrame(frame);
    starved = true;
    loop(performance.now());
  }, starved ? 33 : 250);
}

function wake() {
  if (frame === null && fallback === null && running()) {
    last = performance.now();
    ask();
  }
}

document.addEventListener("visibilitychange", wake);
window.addEventListener("focus", wake);

/** The window was shown or hidden (the `hub-visible` event): hidden, the loop
 *  stops at once; shown, it starts again. */
export function setWindowShown(shown: boolean) {
  windowShown = shown;
  if (!shown) {
    if (frame !== null) cancelAnimationFrame(frame);
    if (fallback !== null) window.clearTimeout(fallback);
    frame = null;
    fallback = null;
  }
  wake();
}

// ── The voice ─────────────────────────────────────────────────────────────────

/** How loud the dictation is, 0…1, as the bands last said (`flow-bands`). */
let voiceGoal = 0;
let voiceAt = 0;
/** The level the bands draw with, eased towards the voice. */
let voice = 0;

/** While you dictate, the bands' light and particles follow your voice. */
export function setVoiceLevel(level: number) {
  voiceGoal = Math.max(0, Math.min(1, level));
  voiceAt = performance.now();
  wake();
}

/** One step of the eased level; the voice fades once the bands stop coming. */
function stepVoice(dt: number, now: number) {
  const goal = now - voiceAt > 250 ? 0 : voiceGoal;
  voice += (goal - voice) * Math.min(1, dt * (goal > voice ? 14 : 4));
  if (voice < 0.001) voice = 0;
}

/** Sandroid's springs (the mouth's ω₀ is 2π/0.25) need steps under 0.08 s: a
 *  frame drawn behind other windows (10 a second) is stepped in pieces. */
function stepEngine(engine: BotEngine, dt: number) {
  const MAX_STEP = 1 / 30;
  for (let left = dt; left > 1e-6; left -= MAX_STEP) engine.update(Math.min(left, MAX_STEP));
}

function add(a: Animated) {
  live.add(a);
  wake();
}

/** A canvas of a page's own (Sandroid's room), drawn by the same loop: only while
 *  the window shows, and not while it is scrolled out of sight. */
export function animate(el: HTMLCanvasElement, draw: (dt: number, t: number) => void) {
  add({ el, draw });
}

/** The SAN window is on screen, as Rust last said. */
export function windowIsShown(): boolean {
  return windowShown;
}

function fit(canvas: HTMLCanvasElement): { w: number; h: number; ctx: CanvasRenderingContext2D | null } {
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const w = canvas.clientWidth;
  const h = canvas.clientHeight;
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
    canvas.width = Math.round(w * dpr);
    canvas.height = Math.round(h * dpr);
  }
  const ctx = canvas.getContext("2d");
  ctx?.setTransform(dpr, 0, 0, dpr, 0, 0);
  return { w, h, ctx };
}

/** "r,g,b" of each colour, read once: the particles ask every frame. */
const channels = new Map<string, string>();

function rgba(hex: string, alpha: number): string {
  let rgb = channels.get(hex);
  if (rgb === undefined) {
    const [r, g, b] = hexToRGB(hex);
    rgb = `${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)}`;
    channels.set(hex, rgb);
  }
  return `rgba(${rgb},${Math.max(0, Math.min(1, alpha))})`;
}

// ── The backdrop ──────────────────────────────────────────────────────────────

interface DataPulse {
  x: number;
  row: number;
  speed: number;
  length: number;
  bright: boolean;
}

/** SAN Architectural Telemetry Backdrop: Obsidian Slate precision blueprint grid,
 *  magnetic cursor lens, live harmonic signal ribbons, gliding data-packet pulses,
 *  and an illuminated stage horizon line. */
export function backdrop(canvas: HTMLCanvasElement, color: string, pointerFrom: HTMLElement, radius = 18) {
  let pulses: DataPulse[] = [];
  let pointer: { x: number; y: number } | null = null;
  let strength = 0;
  const step = 24;
  pointerFrom.addEventListener("pointermove", (e) => {
    const r = canvas.getBoundingClientRect();
    pointer = { x: e.clientX - r.left, y: e.clientY - r.top };
  });
  pointerFrom.addEventListener("pointerleave", () => (pointer = null));

  const seed = (w: number, h: number) => {
    const rows = Math.max(2, Math.floor(h / step));
    const count = Math.round(Math.min(18, Math.max(5, w / 58)));
    pulses = Array.from({ length: count }, () => ({
      x: Math.random() * w,
      row: 1 + Math.floor(Math.random() * Math.max(1, rows - 1)),
      speed: 28 + Math.random() * 46,
      length: 18 + Math.random() * 28,
      bright: Math.random() < 0.34,
    }));
  };

  add({
    el: canvas,
    draw(dt, t) {
      const { w, h, ctx } = fit(canvas);
      if (!ctx || w === 0) return;
      if (pulses.length === 0) seed(w, h);
      strength += ((pointer ? 1 : 0) - strength) * Math.min(1, dt * 4);
      ctx.clearRect(0, 0, w, h);
      ctx.save();
      ctx.beginPath();
      ctx.roundRect(0, 0, w, h, radius);
      ctx.clip();

      // 1. Obsidian Slate directional base
      const base = ctx.createLinearGradient(0, 0, w, h);
      base.addColorStop(0, "#101720");
      base.addColorStop(0.55, "#0C1219");
      base.addColorStop(1, "#0A1314");
      ctx.fillStyle = base;
      ctx.fillRect(0, 0, w, h);

      // 2. Subtle structured SAN accent wash
      const wash = ctx.createLinearGradient(w, 0, w * 0.25, h * 0.9);
      wash.addColorStop(0, rgba(color, 0.14 + voice * 0.12));
      wash.addColorStop(0.55, rgba(color, 0.03));
      wash.addColorStop(1, "rgba(0,0,0,0)");
      ctx.fillStyle = wash;
      ctx.fillRect(0, 0, w, h);

      // 3. Precision 24px blueprint grid
      ctx.strokeStyle = "rgba(255,255,255,0.032)";
      ctx.lineWidth = 0.75;
      ctx.beginPath();
      for (let gx = step; gx < w; gx += step) {
        ctx.moveTo(gx, 0); ctx.lineTo(gx, h);
      }
      for (let gy = step; gy < h; gy += step) {
        ctx.moveTo(0, gy); ctx.lineTo(w, gy);
      }
      ctx.stroke();

      // 4. Interactive magnetic telemetry lens + sonar rings
      if (pointer && strength > 0.01) {
        const rad = ctx.createRadialGradient(pointer.x, pointer.y, 0, pointer.x, pointer.y, 170);
        rad.addColorStop(0, rgba(color, 0.18 * strength));
        rad.addColorStop(0.5, rgba(color, 0.04 * strength));
        rad.addColorStop(1, "rgba(0,0,0,0)");
        ctx.fillStyle = rad;
        ctx.fillRect(0, 0, w, h);
        ctx.strokeStyle = rgba(color, 0.16 * strength);
        ctx.lineWidth = 0.8;
        for (const r0 of [34, 68]) {
          ctx.beginPath();
          ctx.arc(pointer.x, pointer.y, r0 + Math.sin(t * 2.4) * 3, 0, Math.PI * 2);
          ctx.stroke();
        }
      }

      // Crosshair intersections
      for (let gx = step; gx < w; gx += step) {
        for (let gy = step; gy < h; gy += step) {
          const major = (Math.round(gx / step) % 2 === 0) && (Math.round(gy / step) % 2 === 0);
          let boost = 0;
          if (pointer && strength > 0.01) {
            const d = Math.hypot(gx - pointer.x, gy - pointer.y);
            if (d < 150) boost = (1 - d / 150) * strength;
          }
          if (!major && boost <= 0.08) continue;
          const arm = major ? 2.4 : 1.8;
          ctx.strokeStyle = boost > 0.12 ? rgba(color, 0.18 + 0.55 * boost) : "rgba(255,255,255,0.075)";
          ctx.lineWidth = 0.9;
          ctx.beginPath();
          ctx.moveTo(gx - arm, gy); ctx.lineTo(gx + arm, gy);
          ctx.moveTo(gx, gy - arm); ctx.lineTo(gx, gy + arm);
          ctx.stroke();
        }
      }

      // 5. Dual live harmonic signal ribbons (react to voice level too!)
      const horizonY = h - 12;
      for (let waveIdx = 0; waveIdx < 2; waveIdx++) {
        const isFront = waveIdx === 1;
        const amp = (isFront ? 10 : 15) * (1 + voice * 0.9);
        const freq = isFront ? 0.014 : 0.0095;
        const speed = isFront ? 1.35 : -0.85;
        const baseY = h * (isFront ? 0.72 : 0.62);
        const samples = Math.max(24, Math.floor(w / 10));
        ctx.beginPath();
        for (let i = 0; i <= samples; i++) {
          const px = (i / samples) * w;
          const fadeRight = Math.min(1, Math.max(0, (px / Math.max(1, w) - 0.12) / 0.45));
          const wave = Math.sin(px * freq + t * speed) * amp + Math.cos(px * freq * 1.9 - t * speed * 0.7) * (amp * 0.35);
          const py = baseY + wave * (0.35 + 0.65 * fadeRight);
          if (i === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
        }
        const strokeGrad = ctx.createLinearGradient(0, baseY, w, baseY);
        strokeGrad.addColorStop(0, "rgba(0,0,0,0)");
        strokeGrad.addColorStop(0.45, rgba(color, isFront ? 0.34 : 0.18));
        strokeGrad.addColorStop(1, rgba(color, isFront ? 0.46 : 0.24));
        ctx.strokeStyle = strokeGrad;
        ctx.lineWidth = isFront ? 1.25 : 0.9;
        ctx.stroke();

        ctx.lineTo(w, h);
        ctx.lineTo(0, h);
        ctx.closePath();
        const fillGrad = ctx.createLinearGradient(0, baseY - amp, 0, h);
        fillGrad.addColorStop(0, rgba(color, isFront ? 0.11 : 0.06));
        fillGrad.addColorStop(1, "rgba(0,0,0,0)");
        ctx.fillStyle = fillGrad;
        ctx.fill();
      }

      // 6. Gliding data-packet pulses along horizontal grid tracks
      const rows = Math.max(2, Math.floor(h / step));
      for (const p of pulses) {
        const py = p.row * step;
        let boost = 1 + voice * 2.2;
        if (pointer && strength > 0.01) {
          const d = Math.hypot(p.x - pointer.x, py - pointer.y);
          if (d < 140) boost += (1 - d / 140) * 1.4 * strength;
        }
        p.x += p.speed * boost * dt;
        if (p.x - p.length > w + 24) {
          p.x = -20 - Math.random() * 120;
          p.row = 1 + Math.floor(Math.random() * Math.max(1, rows - 1));
          p.speed = 28 + Math.random() * 46;
          p.length = 18 + Math.random() * 28;
          p.bright = Math.random() < 0.34;
        }
        if (py <= 4 || py >= h - 6) continue;
        const tint = p.bright ? "#A7F3D0" : color;
        const g = ctx.createLinearGradient(p.x - p.length, py, p.x, py);
        g.addColorStop(0, "rgba(0,0,0,0)");
        g.addColorStop(1, rgba(tint, p.bright ? 0.48 : 0.32));
        ctx.fillStyle = g;
        ctx.beginPath();
        ctx.roundRect(p.x - p.length, py - 0.75, p.length, 1.5, 0.75);
        ctx.fill();
        ctx.fillStyle = rgba(tint, p.bright ? 0.85 : 0.6);
        ctx.beginPath();
        ctx.arc(p.x, py, 1.5, 0, Math.PI * 2);
        ctx.fill();
      }

      // 7. Illuminated stage horizon line + top sheen
      const baseLine = ctx.createLinearGradient(16, horizonY, w - 16, horizonY);
      baseLine.addColorStop(0, "rgba(0,0,0,0)");
      baseLine.addColorStop(0.35, rgba(color, 0.28));
      baseLine.addColorStop(0.75, rgba(color, 0.45));
      baseLine.addColorStop(1, "rgba(0,0,0,0)");
      ctx.strokeStyle = baseLine;
      ctx.lineWidth = 1;
      ctx.beginPath(); ctx.moveTo(16, horizonY); ctx.lineTo(w - 16, horizonY); ctx.stroke();

      ctx.restore();
    },
  });
}

// ── The SanBots ────────────────────────────────────────────────────────────────

export interface SandroidSpec {
  color: string;
  /** Body width in CSS pixels. */
  size: number;
  /** Where he starts along the floor, 0…1. */
  start: number;
  outfit?: Outfit;
  state?: BotStateName;
  /** False: he stays where he is (working, thinking, asleep). */
  roams?: boolean;
}

const EMOTES: BotEmoteName[] = ["love", "happy", "wink", "proud", "surprised"];

class Walker {
  engine = new BotEngine();
  x = 0;
  target = 0;
  dir = 1;
  hop = 0;
  hopV = 0;
  pause = 1 + Math.random() * 2;
  nextEvent = 2 + Math.random() * 4;
  waving = 0;

  constructor(public spec: SandroidSpec) {
    const upper = spec.color.toUpperCase();
    const isSignatureJade = upper === "#34D399" || upper === "#10B981" || upper === "#F5F6F8";
    this.engine.agentLook = !isSignatureJade;
    this.engine.bodyColor = isSignatureJade ? null : hexToRGB(spec.color);
    this.engine.setState(spec.state ?? "idle", true);
    if (spec.outfit && spec.outfit !== "none") this.engine.setOutfit(spec.outfit, false);
  }
}

/** The page's SanBots on the band's floor, in the right part of `canvas`. */
export function troupe(canvas: HTMLCanvasElement, cast: SandroidSpec[], width: number) {
  const walkers = cast.map((spec) => new Walker(spec));
  let pointer: { x: number; y: number } | null = null;
  let placed = false;
  canvas.addEventListener("pointermove", (e) => {
    const r = canvas.getBoundingClientRect();
    pointer = { x: e.clientX - r.left, y: e.clientY - r.top };
  });
  canvas.addEventListener("pointerleave", () => (pointer = null));
  canvas.addEventListener("click", (e) => {
    const r = canvas.getBoundingClientRect();
    const px = e.clientX - r.left;
    for (const w of walkers) {
      if (Math.abs(px - w.x) < w.spec.size * 0.4) {
        w.engine.slap();
        w.hopV = 260;
      }
    }
  });

  add({
    el: canvas,
    draw(dt, t) {
      const { w: cw, h: ch, ctx } = fit(canvas);
      if (!ctx || cw === 0) return;
      const left = Math.max(0, cw - width - 18);
      const right = cw - 18;
      if (!placed) {
        placed = true;
        for (const w of walkers) {
          w.x = left + w.spec.size / 2 + (right - left - w.spec.size) * w.spec.start;
          w.target = w.x;
        }
      }
      ctx.clearRect(0, 0, cw, ch);
      for (const w of walkers) {
        const s = w.spec.size;
        const lo = left + s / 2;
        const hi = right - s / 2;
        if (w.spec.roams !== false) {
          if (Math.abs(w.target - w.x) < 1) {
            w.engine.walkStride = Math.max(0, w.engine.walkStride - dt * 6);
            w.pause -= dt;
            if (w.pause <= 0) {
              w.target = lo + Math.random() * Math.max(1, hi - lo);
              w.pause = 1.5 + Math.random() * 3.5;
            }
          } else {
            const step = Math.sign(w.target - w.x) * Math.min(Math.abs(w.target - w.x), 34 * dt);
            w.x += step;
            w.dir = Math.sign(step) || w.dir;
            w.engine.walkDir = w.dir;
            w.engine.walkStride = Math.min(1, w.engine.walkStride + dt * 5.5);
          }
        } else {
          w.engine.walkStride = Math.max(0, w.engine.walkStride - dt * 6);
        }
        w.nextEvent -= dt;
        if (w.nextEvent <= 0) {
          w.nextEvent = 4 + Math.random() * 6;
          const roll = Math.random();
          if (roll < 0.35) w.hopV = 200;
          else if (roll < 0.6) w.engine.triggerEmote(EMOTES[Math.floor(Math.random() * EMOTES.length)]);
          else if (roll < 0.75) w.engine.greet();
        }
        // Hops: a simple ballistic jump.
        if (w.hopV !== 0 || w.hop > 0) {
          w.hopV -= 900 * dt;
          w.hop = Math.max(0, w.hop + w.hopV * dt);
          if (w.hop === 0 && w.hopV < 0) {
            w.hopV = 0;
            w.engine.squash();
          }
        }
        // Eyes: the pointer when it is over the band, else where they walk.
        if (pointer) {
          w.engine.lookX = Math.max(-1, Math.min(1, (pointer.x - w.x) / 160));
          w.engine.lookY = Math.max(-1, Math.min(1, (pointer.y - (ch - s * 0.6)) / 120));
        } else {
          w.engine.lookX = w.dir * 0.5;
          w.engine.lookY = 0.1 + 0.1 * Math.sin(t + w.spec.start * 7);
        }
        stepEngine(w.engine, dt);
        // `size` is the drawing's square, as on the Mac; the body is about 0.68 of it.
        const box = s;
        const floor = ch - 8;
        ctx.save();
        ctx.translate(w.x - box / 2, floor - box * 0.78 - w.hop);
        // A soft shadow on the floor.
        ctx.fillStyle = `rgba(0,0,0,${0.35 * (1 - Math.min(1, w.hop / 60))})`;
        ctx.beginPath();
        ctx.ellipse(box / 2, box * 0.78 + w.hop - 1, s * 0.3, s * 0.05, 0, 0, Math.PI * 2);
        ctx.fill();
        w.engine.draw(ctx, box, box);
        ctx.restore();
      }
    },
  });
}

/** One Sandroid alone (the sidebar's logo, an empty page). */
export function liveSandroid(canvas: HTMLCanvasElement, color = "#34D399", state: BotStateName = "idle") {
  const engine = new BotEngine();
  const upper = color.toUpperCase();
  const isSignatureJade = upper === "#34D399" || upper === "#10B981" || upper === "#F5F6F8";
  engine.agentLook = !isSignatureJade;
  engine.bodyColor = isSignatureJade ? null : hexToRGB(color);
  engine.setState(state, true);
  canvas.addEventListener("click", () => engine.slap());
  let mouse: { x: number; y: number } | null = null;
  window.addEventListener("pointermove", (e) => {
    const r = canvas.getBoundingClientRect();
    mouse = { x: e.clientX - (r.left + r.width / 2), y: e.clientY - (r.top + r.height / 2) };
  });
  add({
    el: canvas,
    draw(dt) {
      const { w, h, ctx } = fit(canvas);
      if (!ctx || w === 0) return;
      if (mouse) {
        engine.lookX = Math.max(-1, Math.min(1, mouse.x / 300));
        engine.lookY = Math.max(-1, Math.min(1, mouse.y / 300));
      }
      stepEngine(engine, dt);
      ctx.clearRect(0, 0, w, h);
      engine.draw(ctx, w, h);
    },
  });
  return engine;
}

// ── Page themes ───────────────────────────────────────────────────────────────

export interface Theme {
  color: string;
  cast: SandroidSpec[];
}

const m = (color: string, size: number, start: number, extra: Partial<SandroidSpec> = {}): SandroidSpec => ({
  color, size, start, ...extra,
});

export const THEMES: Record<string, Theme> = {
  dictation: { color: "#10B981", cast: [m("#34D399", 74, 0.22), m("#22D3EE", 58, 0.64), m("#3B9EFF", 52, 0.92)] },
  notes: { color: "#38BDF8", cast: [m("#34D399", 70, 0.16), m("#38BDF8", 58, 0.56, { outfit: "roundGlasses" }), m("#818CF8", 52, 0.9)] },
  insights: { color: "#10B981", cast: [m("#34D399", 72, 0.28), m("#F59E0B", 56, 0.72, { outfit: "crown" }), m("#22D3EE", 50, 0.96)] },
  dictionary: { color: "#14B8A6", cast: [m("#34D399", 70, 0.22), m("#14B8A6", 56, 0.78, { outfit: "roundGlasses" })] },
  snippets: { color: "#F59E0B", cast: [m("#34D399", 70, 0.18, { state: "working" }), m("#F59E0B", 54, 0.62), m("#22D3EE", 50, 0.94)] },
  styles: { color: "#14B8A6", cast: [m("#34D399", 70, 0.25), m("#22D3EE", 56, 0.7), m("#818CF8", 50, 0.96, { outfit: "partyHat" })] },
  flowsettings: { color: "#10B981", cast: [m("#34D399", 70, 0.3), m("#64748B", 54, 0.9, { state: "sleeping", roams: false })] },
  room: { color: "#10B981", cast: [m("#34D399", 70, 0.32, { state: "sleeping", roams: false }), m("#22D3EE", 54, 0.88)] },
  general: { color: "#10B981", cast: [m("#34D399", 72, 0.36), m("#22D3EE", 54, 0.84)] },
  pills: {
    color: "#10B981",
    cast: [m("#34D399", 62, 0.14), m("#38BDF8", 52, 0.45), m("#F59E0B", 50, 0.74), m("#818CF8", 48, 0.96)],
  },
  agents: {
    color: "#38BDF8",
    cast: [m("#34D399", 68, 0.15, { state: "working", roams: false }), m("#38BDF8", 56, 0.54, { state: "thinking", roams: false }), m("#14B8A6", 52, 0.9)],
  },
  chat: { color: "#10B981", cast: [m("#34D399", 72, 0.3, { state: "thinking", roams: false }), m("#22D3EE", 56, 0.84)] },
  integrations: { color: "#14B8A6", cast: [m("#34D399", 68, 0.18), m("#22D3EE", 56, 0.56), m("#F59E0B", 50, 0.94)] },
  phone: { color: "#10B981", cast: [m("#34D399", 70, 0.25), m("#22D3EE", 54, 0.82)] },
  voice: { color: "#10B981", cast: [m("#34D399", 72, 0.3), m("#22D3EE", 56, 0.84)] },
  shortcuts: { color: "#38BDF8", cast: [m("#34D399", 68, 0.22), m("#818CF8", 56, 0.8)] },
  mailOverview: { color: "#38BDF8", cast: [m("#34D399", 70, 0.2, { state: "working" }), m("#38BDF8", 56, 0.68), m("#F59E0B", 50, 0.96)] },
  mailRules: { color: "#10B981", cast: [m("#34D399", 68, 0.3), m("#14B8A6", 54, 0.84)] },
  mailBanned: { color: "#F87171", cast: [m("#F87171", 66, 0.26), m("#34D399", 54, 0.8, { state: "sleeping", roams: false })] },
  mailVIP: { color: "#F59E0B", cast: [m("#34D399", 70, 0.28), m("#F59E0B", 56, 0.82)] },
};

/** The band itself: title, line, actions, and the SanBots. */
export function hero(page: string, title: string, subtitle: string | null, actions: HTMLElement[] = [], compact = false): HTMLElement {
  const theme = THEMES[page] ?? THEMES.general;
  const el = document.createElement("div");
  el.className = compact ? "hub-hero compact" : "hub-hero";
  el.style.setProperty("--hero-line", rgba(theme.color, 0.16));
  el.style.setProperty("--hero-glow", rgba(theme.color, 0.3));
  el.style.setProperty("--hero-tint", rgba(theme.color, 0.1));
  const back = document.createElement("canvas");
  back.className = "backdrop";
  const sanbots = document.createElement("canvas");
  sanbots.className = "troupe";
  const copy = document.createElement("div");
  copy.className = "copy";
  const h1 = document.createElement("h1");
  h1.textContent = title;
  copy.append(h1);
  if (subtitle) {
    const p = document.createElement("p");
    p.textContent = subtitle;
    copy.append(p);
  }
  if (actions.length) {
    const row = document.createElement("div");
    row.className = "actions";
    row.append(...actions);
    copy.append(row);
  }
  el.append(back, sanbots, copy);
  backdrop(back, theme.color, el);
  troupe(sanbots, theme.cast, compact ? 280 : 340);
  return el;
}

/** A card in a colour: the band's black and particles behind `content`. */
export function glowCard(color: string, ...content: (HTMLElement | string)[]): HTMLElement {
  const el = document.createElement("div");
  el.className = "hub-glow";
  el.style.setProperty("--glow-line", rgba(color, 0.18));
  el.style.setProperty("--hero-glow", rgba(color, 0.3));
  el.style.setProperty("--hero-tint", rgba(color, 0.1));
  const canvas = document.createElement("canvas");
  const inner = document.createElement("div");
  inner.className = "inner";
  inner.append(...content);
  el.append(canvas, inner);
  backdrop(canvas, color, el, 14);
  return el;
}

/** An empty page: a Sandroid asleep, and a line. */
export function emptyState(text: string, state: BotStateName = "sleeping", color = "#34D399"): HTMLElement {
  const el = document.createElement("div");
  el.className = "hub-empty";
  const canvas = document.createElement("canvas");
  const p = document.createElement("div");
  p.textContent = text;
  el.append(canvas, p);
  liveSandroid(canvas, color, state);
  return el;
}
