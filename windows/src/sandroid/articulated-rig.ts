/**
 * Pure-math 60fps Articulated Skeletal Rig for Sandroid on Windows/Linux
 * (1:1 port of macOS SandroidArticulatedRig.swift and Android SandroidArticulatedRig.kt).
 */

export interface SandroidRigPose {
  rx: number;
  ry: number;
  rot: number;
  sx: number;
  sy: number;
  torsoRot: number;
  headRot: number;
  antL: number;
  antR: number;
  armL: number;
  elbowL: number;
  armR: number;
  elbowR: number;
  legL: number;
  kneeL: number;
  footL: number;
  legR: number;
  kneeR: number;
  footR: number;
  coreScale: number;
  coreOpacity: number;
  jetActive: boolean;
  jetScale: number;
}

const DEG = Math.PI / 180;

export function usesArticulatedBody(isMini: boolean, R: number, morph: number): boolean {
  return !isMini && R >= 15 && morph < 0.35;
}

export function usesDroidRenderer(morph: number): boolean {
  return morph < 0.35;
}

export function articulatedHeadOffsetY(isMini: boolean, R: number, morph: number): number {
  if (usesArticulatedBody(isMini, R, morph)) return -R * (42 / 62);
  if (!isMini && R >= 7) return -R * 0.14;
  return 0;
}

export function articulatedHeadRadius(isMini: boolean, R: number, morph: number): number {
  if (usesArticulatedBody(isMini, R, morph)) return R * (40 / 62);
  if (!isMini && R >= 7) return R * 0.84;
  return R * 0.90;
}

export function usesNativeDroidHeadwear(outfit: string): boolean {
  return outfit === "santaHat" || outfit === "partyHat";
}

export function solveArticulatedPose(params: {
  t: number;
  nowSec: number;
  state: string;
  waveStart: number;
  waveUntil: number;
  dancingLevel: number;
  oy: number;
  walkStride?: number;
  walkDir?: number;
}): SandroidRigPose {
  const { t, nowSec, state, waveStart, waveUntil, dancingLevel, oy, walkStride = 0, walkDir = 1 } = params;
  const coreScale = 0.94 + 0.12 * (0.5 + 0.5 * Math.sin(t * 2.9));
  const coreOpacity = 0.8 + 0.2 * (0.5 + 0.5 * Math.sin(t * 2.9));
  const base: SandroidRigPose = {
    rx: 0, ry: 0, rot: 0, sx: 1, sy: 1,
    torsoRot: 0, headRot: 0, antL: 0, antR: 0,
    armL: 16 * DEG, elbowL: -24 * DEG, armR: -16 * DEG, elbowR: 24 * DEG,
    legL: 5 * DEG, kneeL: -6 * DEG, footL: 0,
    legR: -5 * DEG, kneeR: 6 * DEG, footR: 0,
    coreScale, coreOpacity, jetActive: false, jetScale: 1,
  };

  const isWaving = waveStart > 0 && nowSec >= waveStart && nowSec < waveUntil;
  if (isWaving) {
    const wt = nowSec - waveStart;
    const hop = Math.max(0, Math.sin(wt * 5.6));
    const crouch = Math.max(0, -Math.sin(wt * 5.6));
    return {
      ...base,
      ry: -hop * 0.18 + crouch * 0.06,
      sx: 1 + crouch * 0.05 - hop * 0.04,
      sy: 1 - crouch * 0.05 + hop * 0.05,
      torsoRot: (-5 + Math.sin(wt * 5.6) * 3.5) * DEG,
      headRot: (-8 + Math.sin(wt * 5.6 - 0.4) * 5) * DEG,
      armR: (-132 + Math.sin(wt * 12) * 12) * DEG,
      elbowR: (10 + Math.sin(wt * 12 - 0.55) * 38) * DEG,
      armL: (30 + Math.sin(wt * 5.6) * 18) * DEG,
      elbowL: (-36 - hop * 18) * DEG,
      legL: (8 + crouch * 12 + hop * 12) * DEG,
      kneeL: (-10 - crouch * 24 - hop * 18) * DEG,
      footL: crouch * 12 * DEG,
      legR: (-8 - crouch * 12 - hop * 14) * DEG,
      kneeR: (10 + crouch * 24 + hop * 22) * DEG,
      footR: -crouch * 12 * DEG,
      antL: (-10 + Math.sin(wt * 12 - 0.8) * 11) * DEG,
      antR: (10 + Math.sin(wt * 12 - 0.8) * 11) * DEG,
    };
  }

  if (dancingLevel > 0.05) {
    const l = dancingLevel;
    const beat = (nowSec * 112) / 60 * Math.PI;
    const s = Math.sin(beat);
    const bounce = Math.abs(s);
    const dipL = Math.max(0, s);
    const dipR = Math.max(0, -s);
    return {
      ...base,
      rx: s * 0.14 * l,
      ry: (-bounce * 0.16 + 0.03) * l,
      rot: s * 7.5 * l * DEG,
      torsoRot: -s * 6 * l * DEG,
      headRot: (s * 9 + Math.sin(beat * 2) * 3) * l * DEG,
      armL: ((42 + s * 62) * l + 16 * (1 - l)) * DEG,
      elbowL: ((-46 - Math.cos(beat) * 36) * l - 22 * (1 - l)) * DEG,
      armR: ((-42 + s * 62) * l - 16 * (1 - l)) * DEG,
      elbowR: ((46 - Math.cos(beat) * 36) * l + 22 * (1 - l)) * DEG,
      legL: (10 + dipL * 18 - dipR * 12) * l * DEG,
      kneeL: (-12 - dipL * 34) * l * DEG,
      footL: dipL * 20 * l * DEG,
      legR: (-10 - dipR * 18 + dipL * 12) * l * DEG,
      kneeR: (12 + dipR * 34) * l * DEG,
      footR: -dipR * 20 * l * DEG,
      antL: (-s * 18 - 8) * l * DEG,
      antR: (-s * 18 + 8) * l * DEG,
      jetActive: l > 0.35,
      jetScale: 0.85 + Math.abs(Math.sin(t * 26)) * 0.4,
    };
  }

  if (oy < -0.08) {
    const hover = Math.sin(t * 6);
    return {
      ...base,
      armL: (48 + hover * 10) * DEG,
      elbowL: (-32 + Math.sin(t * 8) * 10) * DEG,
      armR: (-48 - hover * 10) * DEG,
      elbowR: (32 - Math.sin(t * 8) * 10) * DEG,
      legL: (16 + Math.sin(t * 6) * 8) * DEG,
      kneeL: (-32 + Math.sin(t * 6 - 0.6) * 10) * DEG,
      footL: 16 * DEG,
      legR: (-16 + Math.cos(t * 6) * 8) * DEG,
      kneeR: (32 + Math.cos(t * 6 - 0.6) * 10) * DEG,
      footR: -16 * DEG,
      antL: (-18 - hover * 8) * DEG,
      antR: (18 + hover * 8) * DEG,
      jetActive: true,
      jetScale: 0.85 + Math.abs(Math.sin(t * 28)) * 0.45,
    };
  }

  if (walkStride > 0.05) {
    const w = Math.min(1, walkStride);
    const cycle = t * 7.8;
    const s = Math.sin(cycle);
    const c = Math.cos(cycle);
    const dir = walkDir >= 0 ? 1 : -1;
    const bob = Math.abs(s);
    return {
      ...base,
      ry: -bob * 0.09 * w,
      rot: dir * 4.5 * w * DEG,
      torsoRot: (dir * 5.0 + s * 3.5) * w * DEG,
      headRot: (-dir * 3.0 + c * 3.0) * w * DEG,
      armL: ((14 - s * 32) * w + 16 * (1 - w)) * DEG,
      elbowL: ((-28 - Math.max(0, -s) * 26) * w - 24 * (1 - w)) * DEG,
      armR: ((-14 - s * 32) * w - 16 * (1 - w)) * DEG,
      elbowR: ((28 + Math.max(0, s) * 26) * w + 24 * (1 - w)) * DEG,
      legL: s * 28 * w * DEG,
      kneeL: (-Math.max(0, -c) * 40 - 6) * w * DEG,
      footL: (Math.max(0, -c) * 18 - s * 8) * w * DEG,
      legR: -s * 28 * w * DEG,
      kneeR: (Math.max(0, c) * 40 + 6) * w * DEG,
      footR: (-Math.max(0, c) * 18 + s * 8) * w * DEG,
      antL: (-10 - dir * 8 - s * 9) * w * DEG,
      antR: (10 - dir * 8 - s * 9) * w * DEG,
    };
  }

  switch (state) {
    case "working": {
      const alt = Math.sin(t * 11);
      const tap = Math.max(0, Math.sin(t * 7));
      return {
        ...base,
        ry: -Math.abs(Math.sin(t * 5.5)) * 0.07,
        torsoRot: Math.sin(t * 4.5) * 2.5 * DEG,
        headRot: (4 + Math.sin(t * 5.5) * 3) * DEG,
        armL: (-14 + alt * 15) * DEG, elbowL: (-64 - alt * 26) * DEG,
        armR: (14 + alt * 15) * DEG, elbowR: (64 - alt * 26) * DEG,
        legL: 5 * DEG, kneeL: -8 * DEG,
        legR: (-6 - tap * 10) * DEG, kneeR: (10 + tap * 18) * DEG, footR: -tap * 18 * DEG,
        antL: (-6 + alt * 6) * DEG, antR: (6 - alt * 6) * DEG,
      };
    }
    case "thinking":
    case "searching":
    case "question": {
      const sway = Math.sin(t * 2.2);
      return {
        ...base,
        rx: -0.05 + sway * 0.04, ry: sway * 0.03,
        torsoRot: (-4 + sway * 2.5) * DEG,
        headRot: (-10 + Math.sin(t * 1.9) * 6) * DEG,
        armR: (-52 + Math.sin(t * 3.2) * 5) * DEG, elbowR: (108 + Math.sin(t * 4.5) * 8) * DEG,
        armL: (28 + sway * 5) * DEG, elbowL: (-58 - sway * 6) * DEG,
        legL: 4 * DEG, kneeL: -6 * DEG,
        legR: (-12 + sway * 4) * DEG, kneeR: (18 - sway * 5) * DEG, footR: -6 * DEG,
        antL: (-8 + Math.sin(t * 2.5) * 9) * DEG, antR: (12 + Math.cos(t * 2.5) * 9) * DEG,
      };
    }
    case "approval": {
      const b = Math.max(0, Math.sin(t * 6.4));
      const c = Math.max(0, -Math.sin(t * 6.4));
      return {
        ...base,
        ry: -b * 0.18 + c * 0.06,
        sx: 1 + c * 0.07 - b * 0.05, sy: 1 - c * 0.07 + b * 0.06,
        headRot: Math.sin(t * 6.4) * 5 * DEG,
        armL: (76 + b * 48) * DEG, elbowL: (-24 + Math.sin(t * 12) * 24) * DEG,
        armR: (-76 - b * 48) * DEG, elbowR: (24 - Math.sin(t * 12) * 24) * DEG,
        legL: (8 + c * 14 + b * 12) * DEG, kneeL: (-10 - c * 24 - b * 18) * DEG,
        legR: (-8 - c * 14 - b * 12) * DEG, kneeR: (10 + c * 24 + b * 18) * DEG,
        antL: (-14 - b * 12) * DEG, antR: (14 + b * 12) * DEG,
      };
    }
    case "finished": {
      const s = Math.sin(t * 5.6);
      const hop = Math.max(0, s);
      const dip = Math.max(0, -s);
      return {
        ...base,
        ry: -hop * 0.17 + dip * 0.05,
        rot: Math.sin(t * 2.8) * 5 * DEG,
        headRot: Math.sin(t * 2.8 - 0.3) * 6 * DEG,
        armL: (95 + Math.sin(t * 8.4) * 24) * DEG, elbowL: (-26 - Math.cos(t * 8.4) * 22) * DEG,
        armR: (-95 - Math.sin(t * 8.4) * 24) * DEG, elbowR: (26 + Math.cos(t * 8.4) * 22) * DEG,
        legL: (8 + hop * 20) * DEG, kneeL: (-10 - hop * 28) * DEG,
        legR: (-8 - dip * 20) * DEG, kneeR: (10 + dip * 28) * DEG,
        antL: (-12 - hop * 12) * DEG, antR: (12 + hop * 12) * DEG,
      };
    }
    case "dizzy": {
      const w = t * 4.8;
      const s = Math.sin(w);
      return {
        ...base,
        rx: s * 0.13, rot: s * 12 * DEG, headRot: Math.cos(w) * 14 * DEG,
        armL: (55 + s * 42) * DEG, elbowL: (-30 + Math.cos(w) * 35) * DEG,
        armR: (-55 + s * 42) * DEG, elbowR: (30 + Math.cos(w) * 35) * DEG,
        legL: (12 - s * 18) * DEG, kneeL: (-16 - Math.abs(s) * 20) * DEG,
        legR: (-12 - s * 18) * DEG, kneeR: (16 + Math.abs(s) * 20) * DEG,
        antL: -s * 24 * DEG, antR: -s * 24 * DEG,
      };
    }
    case "error": {
      const sh = Math.sin(t * 16);
      const st = Math.sin(t * 6.5);
      return {
        ...base,
        rx: sh * 0.06, rot: sh * 3 * DEG, headRot: -sh * 4 * DEG,
        armL: (34 + sh * 14) * DEG, elbowL: (-68 - Math.abs(sh) * 18) * DEG,
        armR: (-34 + sh * 14) * DEG, elbowR: (68 + Math.abs(sh) * 18) * DEG,
        legL: (6 + Math.max(0, st) * 14) * DEG, kneeL: (-8 - Math.max(0, st) * 26) * DEG,
        legR: (-6 - Math.max(0, -st) * 14) * DEG, kneeR: (8 + Math.max(0, -st) * 26) * DEG,
        antL: (-16 + sh * 10) * DEG, antR: (16 + sh * 10) * DEG,
      };
    }
    case "sleeping":
    case "ratelimit": {
      const br = Math.sin(t * 1.8);
      return {
        ...base,
        ry: 0.06 + br * 0.04, sx: 1 + br * 0.03, sy: 1 - br * 0.03,
        torsoRot: (3 + br * 2) * DEG, headRot: (10 + br * 4.5) * DEG,
        armL: (8 + br * 4) * DEG, elbowL: (-16 - br * 5) * DEG,
        armR: (-8 - br * 4) * DEG, elbowR: (16 + br * 5) * DEG,
        legL: 8 * DEG, kneeL: -16 * DEG, footL: 8 * DEG,
        legR: -8 * DEG, kneeR: 16 * DEG, footR: -8 * DEG,
        antL: (-14 - br * 5) * DEG, antR: (14 + br * 5) * DEG,
      };
    }
    default: {
      const sw = Math.sin(t * 1.9);
      const br = Math.sin(t * 3.8);
      const shiftL = Math.max(0, sw);
      const shiftR = Math.max(0, -sw);
      return {
        ...base,
        rx: sw * 0.055,
        ry: -br * 0.045 + Math.abs(sw) * 0.02,
        torsoRot: sw * 2.8 * DEG,
        headRot: (-sw * 4.2 + Math.sin(t * 1.1) * 3.5) * DEG,
        armL: (16 + sw * 15 + br * 4) * DEG,
        elbowL: (-24 - shiftL * 18 - br * 6) * DEG,
        armR: (-16 + sw * 15 - br * 4) * DEG,
        elbowR: (24 + shiftR * 18 + br * 6) * DEG,
        legL: (5 + shiftL * 9 - shiftR * 4) * DEG,
        kneeL: (-6 - shiftL * 16) * DEG,
        footL: shiftL * 8 * DEG,
        legR: (-5 - shiftR * 9 + shiftL * 4) * DEG,
        kneeR: (6 + shiftR * 16) * DEG,
        footR: -shiftR * 8 * DEG,
        antL: (-6 - Math.sin(t * 1.9 - 0.55) * 11) * DEG,
        antR: (6 + Math.sin(t * 1.9 - 0.35) * 11) * DEG,
      };
    }
  }
}

function rrPath(x: number, y: number, w: number, h: number, r: number): Path2D {
  const rad = Math.max(0, Math.min(r, w / 2, h / 2));
  const p = new Path2D();
  p.roundRect(x, y, w, h, rad);
  return p;
}

export function drawArticulatedDroid(
  ctx: CanvasRenderingContext2D,
  opts: {
    R: number;
    cx: number;
    cy: number;
    tilt: number;
    sx: number;
    sy: number;
    yaw: number;
    pitch: number;
    oy: number;
    morph: number;
    outfit: string;
    state: string;
    ledColor: string;
    bodyColor: readonly [number, number, number] | null;
    agentLook?: boolean;
    pose: SandroidRigPose;
    drawFace: (visor: Path2D, headR: number, headRx: number, headRy: number) => void;
  },
) {
  const { R, cx, cy, tilt, sx, sy, yaw, pitch, oy, morph, outfit, ledColor, bodyColor, pose, drawFace } = opts;
  const alpha = Math.max(0, 1 - morph * 2.6);
  if (alpha <= 0.01) return;

  const u = R / 62;
  const isPumpkin = outfit === "pumpkin";
  const customBase = opts.agentLook ? bodyColor : null;
  const shellTop = isPumpkin ? "#FFA94D" : (customBase ? rgbCss(mixRgb(customBase, [1, 1, 1], 0.22)) : "#65D6A0");
  const shellMid = isPumpkin ? "#F76707" : (customBase ? rgbCss(customBase) : "#49C08A");
  const shellDeep = isPumpkin ? "#D9480F" : (customBase ? rgbCss(mixRgb(customBase, [0, 0, 0], 0.20)) : "#38AE78");

  const graphite = "#152E27";
  const strokeCol = "#153E30";
  const silver = "#B9E2CE";
  const lw = Math.max(1.0, 2.6 * u);

  ctx.save();
  ctx.globalAlpha *= alpha;
  ctx.lineJoin = "round";
  ctx.lineCap = "round";

  // 1. Dynamic ground shadow
  const floorY = cy + 92 * u;
  const lift = Math.max(0, -pose.ry * R - oy * R);
  const shScale = Math.max(0.5, 1 - lift / (R * 1.8));
  ctx.fillStyle = `rgba(0,0,0,${0.28 * shScale})`;
  ctx.beginPath();
  ctx.ellipse(cx + pose.rx * R, floorY, 42 * u * shScale, 6.5 * u * shScale, 0, 0, Math.PI * 2);
  ctx.fill();

  // 2. Root transform
  ctx.translate(cx + pose.rx * R, cy + pose.ry * R);
  if (tilt + pose.rot !== 0) ctx.rotate(tilt + pose.rot);
  ctx.scale(sx * pose.sx, sy * pose.sy);

  // 3. Jetpack flames
  if (pose.jetActive) {
    ctx.save();
    ctx.translate(0, 52 * u);
    ctx.scale(1, pose.jetScale);
    for (const sd of [-1, 1]) {
      ctx.fillStyle = "rgba(255,122,26,0.92)";
      ctx.beginPath();
      ctx.moveTo(sd * 22 * u, 0);
      ctx.lineTo(sd * 34 * u, 42 * u);
      ctx.lineTo(sd * 11 * u, 9 * u);
      ctx.closePath();
      ctx.fill();
      ctx.fillStyle = "rgba(255,243,196,0.96)";
      ctx.beginPath();
      ctx.moveTo(sd * 21 * u, 2 * u);
      ctx.lineTo(sd * 27 * u, 27 * u);
      ctx.lineTo(sd * 14 * u, 9 * u);
      ctx.closePath();
      ctx.fill();
    }
    ctx.restore();
  }

  // 4. Articulated 2-segment legs
  const drawLeg = (hipX: number, hipRot: number, kneeRot: number, footRot: number, isLeft: boolean) => {
    ctx.save();
    ctx.translate(hipX, 48 * u);
    ctx.rotate(hipRot);
    const thigh = rrPath(-8.5 * u, -5 * u, 17 * u, 24 * u, 8.5 * u);
    ctx.fillStyle = shellDeep; ctx.fill(thigh);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(thigh);

    ctx.translate(0, 17 * u);
    ctx.rotate(kneeRot);
    const shin = rrPath(-7.5 * u, -4 * u, 15 * u, 21 * u, 7.5 * u);
    ctx.fillStyle = shellDeep; ctx.fill(shin);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(shin);

    ctx.beginPath();
    ctx.arc(0, 0, 5 * u, 0, Math.PI * 2);
    ctx.fillStyle = silver; ctx.fill();
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw * 0.85; ctx.stroke();

    ctx.translate(0, 15 * u);
    ctx.rotate(footRot);
    const bx = isLeft ? -13.5 * u : -12.5 * u;
    const boot = rrPath(bx, -2 * u, 26 * u, 13.5 * u, 6.5 * u);
    ctx.fillStyle = graphite; ctx.fill(boot);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(boot);
    const sole = rrPath(bx + 1.5 * u, 8.8 * u, 23 * u, 3.2 * u, 1.6 * u);
    ctx.fillStyle = silver; ctx.fill(sole);
    ctx.restore();
  };
  drawLeg(-12 * u, pose.legL, pose.kneeL, pose.footL, true);
  drawLeg(12 * u, pose.legR, pose.kneeR, pose.footR, false);

  // 5. Torso + shoulders + head
  ctx.save();
  ctx.translate(0, 48 * u);
  ctx.rotate(pose.torsoRot);
  ctx.translate(0, -48 * u);

  const drawArm = (shX: number, shRot: number, elRot: number) => {
    ctx.save();
    ctx.translate(shX, 4 * u);
    ctx.rotate(shRot);
    const upper = rrPath(-8 * u, -6 * u, 16 * u, 27 * u, 8 * u);
    ctx.fillStyle = shellDeep; ctx.fill(upper);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(upper);
    ctx.beginPath(); ctx.arc(0, 0, 3.8 * u, 0, Math.PI * 2); ctx.fillStyle = silver; ctx.fill();

    ctx.translate(0, 19 * u);
    ctx.rotate(elRot);
    const forearm = rrPath(-7.2 * u, -4 * u, 14.4 * u, 23 * u, 7.2 * u);
    ctx.fillStyle = shellDeep; ctx.fill(forearm);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(forearm);
    ctx.beginPath(); ctx.arc(0, 0, 4.8 * u, 0, Math.PI * 2);
    ctx.fillStyle = silver; ctx.fill(); ctx.lineWidth = lw * 0.85; ctx.stroke();

    const hand = rrPath(-7.2 * u, 13 * u, 14.4 * u, 12.5 * u, 6.2 * u);
    ctx.fillStyle = graphite; ctx.fill(hand);
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(hand);
    const cuff = rrPath(-5.2 * u, 12.2 * u, 10.4 * u, 2.4 * u, 1.2 * u);
    ctx.fillStyle = silver; ctx.fill(cuff);
    ctx.restore();
  };
  drawArm(-36 * u, pose.armL, pose.elbowL);
  drawArm(36 * u, pose.armR, pose.elbowR);

  // Torso shell + outfit garment
  const torso = rrPath(-31 * u, -8 * u, 62 * u, 62 * u, 17 * u);
  const tg = ctx.createLinearGradient(0, -8 * u, 0, 54 * u);
  tg.addColorStop(0, shellTop); tg.addColorStop(0.45, shellMid); tg.addColorStop(1, shellDeep);
  ctx.fillStyle = tg; ctx.fill(torso);
  if (outfit === "santaHat") {
    ctx.fillStyle = "#B91C1C"; ctx.fill(rrPath(-30.5 * u, -6 * u, 61 * u, 57 * u, 16 * u));
    ctx.fillStyle = "#F8FAFC"; ctx.fill(rrPath(-29 * u, 34 * u, 58 * u, 6 * u, 2.5 * u));
  } else if (outfit === "partyHat") {
    ctx.fillStyle = "#1E293B"; ctx.fill(rrPath(-30.5 * u, -6 * u, 61 * u, 57 * u, 16 * u));
  } else if (outfit === "none") {
    ctx.fillStyle = "#0F5237"; ctx.fill(rrPath(-30.5 * u, -6 * u, 61 * u, 56 * u, 16 * u));
    ctx.fillStyle = "#F2ECD9";
    ctx.fill(rrPath(-29 * u, 32 * u, 58 * u, 5.5 * u, 1.5 * u));
    ctx.fill(rrPath(-29 * u, 40.5 * u, 58 * u, 2.8 * u, 1 * u));
  }
  ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(torso);

  // Core LED + 3 silver bars
  ctx.beginPath(); ctx.arc(0, 18 * u, 11.5 * u, 0, Math.PI * 2);
  ctx.fillStyle = silver; ctx.fill(); ctx.lineWidth = lw * 0.8; ctx.stroke();
  ctx.save(); ctx.globalAlpha *= pose.coreOpacity;
  ctx.beginPath(); ctx.arc(0, 18 * u, 7.4 * u * pose.coreScale, 0, Math.PI * 2);
  ctx.fillStyle = ledColor; ctx.fill(); ctx.restore();
  ctx.fillStyle = silver;
  for (const bx of [-13, -3, 7]) ctx.fill(rrPath(bx * u, 36 * u, 6 * u, 2.4 * u, 1.2 * u));

  // Neck
  const neck = rrPath(-10 * u, -15 * u, 20 * u, 11 * u, 4 * u);
  ctx.fillStyle = graphite; ctx.fill(neck); ctx.stroke(neck);

  // 6. Articulated Head
  ctx.save();
  ctx.translate(0, -12 * u);
  ctx.rotate(pose.headRot);
  ctx.translate(0, 12 * u + articulatedHeadOffsetY(false, R, morph));
  const headRx = 47 * u;
  const headRy = 34 * u;

  // Dual trailing antennae
  const antSway = Math.sin(yaw) * headRx * 0.12;
  for (const [sd, antRot] of [[-1, pose.antL], [1, pose.antR]] as [number, number][]) {
    ctx.save();
    ctx.translate(sd * 25 * u + antSway * 0.4, -33 * u);
    ctx.rotate(antRot);
    ctx.strokeStyle = graphite; ctx.lineWidth = Math.max(1.4, 4.4 * u);
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(sd * 9 * u, -22 * u); ctx.stroke();
    const orbR = Math.max(1.8, 5.2 * u);
    ctx.beginPath(); ctx.arc(sd * 9 * u, -24 * u, orbR, 0, Math.PI * 2);
    ctx.fillStyle = ledColor; ctx.fill();
    ctx.strokeStyle = graphite; ctx.lineWidth = Math.max(0.8, 1.8 * u); ctx.stroke();
    ctx.restore();
  }

  // Ear pods
  const podW = 10 * u;
  const podH = 28 * u;
  for (const sd of [-1, 1]) {
    const px = sd * headRx - (sd > 0 ? 2 * u : podW - 2 * u);
    const pod = rrPath(px, -podH * 0.5 + 1 * u, podW, podH, 5 * u);
    ctx.fillStyle = graphite; ctx.fill(pod); ctx.lineWidth = lw * 0.85; ctx.stroke(pod);
    ctx.fillStyle = silver;
    ctx.fill(rrPath(px + (sd > 0 ? 4.5 * u : 1.5 * u), -podH * 0.28 + 1 * u, 3.6 * u, podH * 0.56, 1.8 * u));
  }

  // Head shell
  const headPath = rrPath(-headRx, -headRy, headRx * 2, headRy * 2, 25 * u);
  const hg = ctx.createLinearGradient(0, -headRy, 0, headRy);
  hg.addColorStop(0, shellTop); hg.addColorStop(0.45, shellMid); hg.addColorStop(1, shellDeep);
  ctx.fillStyle = hg; ctx.fill(headPath);
  ctx.strokeStyle = "rgba(255,255,255,0.38)"; ctx.lineWidth = Math.max(1.1, 2.8 * u);
  ctx.beginPath();
  ctx.moveTo(-29 * u, -28 * u);
  ctx.quadraticCurveTo(0, -32 * u, 29 * u, -28 * u);
  ctx.stroke();
  ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(headPath);

  // Pine visor + glass sheen
  const px = Math.sin(yaw) * headRx * 0.24;
  const py = -Math.sin(pitch) * headRy * 0.14;
  ctx.fillStyle = graphite; ctx.fill(rrPath(-41 * u + px, -18 * u + py, 82 * u, 41 * u, 16 * u));
  const vx = -38 * u + px;
  const vy = -15 * u + py;
  const visor = rrPath(vx, vy, 76 * u, 35 * u, 14 * u);
  const vg = ctx.createLinearGradient(vx, vy, vx, vy + 35 * u);
  vg.addColorStop(0, "#0A241E"); vg.addColorStop(1, "#102E26");
  ctx.fillStyle = vg; ctx.fill(visor);
  ctx.fillStyle = "rgba(255,255,255,0.11)";
  ctx.fill(rrPath(vx + 10 * u, vy + 4 * u, 26 * u, 5 * u, 2.5 * u));

  drawFace(visor, articulatedHeadRadius(false, R, morph), 38 * u, 22 * u);

  if (outfit === "santaHat") {
    ctx.fillStyle = "#DC2626"; ctx.strokeStyle = "#7F1D1D"; ctx.lineWidth = lw * 0.85;
    ctx.beginPath();
    ctx.moveTo(-41 * u, -28 * u);
    ctx.quadraticCurveTo(-3 * u, -72 * u, 45 * u, -35 * u);
    ctx.lineTo(35 * u, -25 * u);
    ctx.quadraticCurveTo(1 * u, -46 * u, -37 * u, -25 * u);
    ctx.closePath(); ctx.fill(); ctx.stroke();
    ctx.fillStyle = "#F8FAFC";
    ctx.fill(rrPath(-45 * u, -34 * u, 88 * u, 11.5 * u, 5.8 * u));
    ctx.beginPath(); ctx.arc(44.5 * u, -35.5 * u, 8.5 * u, 0, Math.PI * 2); ctx.fill();
  } else if (outfit === "partyHat") {
    ctx.fillStyle = "#0F766E"; ctx.strokeStyle = "#F59E0B"; ctx.lineWidth = lw;
    ctx.beginPath(); ctx.moveTo(0, -68 * u); ctx.lineTo(-23 * u, -30 * u); ctx.lineTo(23 * u, -30 * u); ctx.closePath();
    ctx.fill(); ctx.stroke();
    ctx.fillStyle = "#FBBF24"; ctx.beginPath(); ctx.arc(0, -68 * u, 5.5 * u, 0, Math.PI * 2); ctx.fill();
  }

  ctx.restore(); // head
  ctx.restore(); // torso
  ctx.restore(); // root
}

function rgbCss(c: readonly [number, number, number]): string {
  return `rgb(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)})`;
}

function mixRgb(a: readonly [number, number, number], b: readonly [number, number, number], t: number): [number, number, number] {
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
}

/**
 * LOD 2 (Compact Wing / Hub Sidebar) & LOD 3 (Mini bots / Tray):
 * Renders the authentic jade-green `bot-sandroid` head + glowing antennae + pine visor +
 * (for LOD 2) upper emerald bust with pulsing chest core LED & crisp native headwear.
 */
export function drawCompactOrMicroDroid(
  ctx: CanvasRenderingContext2D,
  opts: {
    R: number;
    cx: number;
    cy: number;
    tilt: number;
    sx: number;
    sy: number;
    yaw: number;
    pitch: number;
    morph: number;
    isMini: boolean;
    outfit: string;
    ledColor: string;
    bodyColor: readonly [number, number, number] | null;
    agentLook?: boolean;
    pose: SandroidRigPose;
    drawFace: (visor: Path2D, headR: number, headRx: number, headRy: number, withSmile: boolean) => void;
  },
) {
  const { R, cx, cy, tilt, sx, sy, yaw, pitch, morph, isMini, outfit, ledColor, bodyColor, pose, drawFace } = opts;
  const alpha = Math.max(0, 1 - morph * 2.6);
  if (alpha <= 0.01) return;

  const isBust = !isMini && R >= 7;
  const isPumpkin = outfit === "pumpkin" && !isMini;
  const customBase = isMini ? bodyColor : null;
  const shellTop = isPumpkin ? "#FFA94D" : (customBase ? rgbCss(mixRgb(customBase, [1, 1, 1], 0.22)) : "#65D6A0");
  const shellMid = isPumpkin ? "#F76707" : (customBase ? rgbCss(customBase) : "#49C08A");
  const shellDeep = isPumpkin ? "#D9480F" : (customBase ? rgbCss(mixRgb(customBase, [0, 0, 0], 0.20)) : "#38AE78");

  const graphite = "#152E27";
  const strokeCol = "#153E30";
  const silver = "#B9E2CE";
  const u = R / (isBust ? 46 : 44);
  const lw = Math.max(0.9, 2.4 * u);

  ctx.save();
  ctx.globalAlpha *= alpha;
  ctx.lineJoin = "round";
  ctx.lineCap = "round";

  ctx.translate(cx + pose.rx * R * 0.45, cy + pose.ry * R * 0.45);
  const rot = tilt + pose.rot * 0.5 + pose.headRot * 0.45;
  if (rot !== 0) ctx.rotate(rot);
  ctx.scale(sx * pose.sx, sy * pose.sy);

  if (isBust) {
    for (const [sd, shRot] of [[-1, pose.armL * 0.55], [1, pose.armR * 0.55]] as [number, number][]) {
      ctx.save();
      ctx.translate(sd * 30 * u, 27 * u);
      ctx.rotate(shRot);
      const sleeve = rrPath(-6 * u, -4 * u, 12 * u, 18 * u, 6 * u);
      ctx.fillStyle = shellDeep; ctx.fill(sleeve);
      ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(sleeve);
      ctx.restore();
    }
    const bust = rrPath(-26 * u, 20 * u, 52 * u, 28 * u, 12 * u);
    const bg = ctx.createLinearGradient(0, 20 * u, 0, 48 * u);
    bg.addColorStop(0, shellMid); bg.addColorStop(1, shellDeep);
    ctx.fillStyle = bg; ctx.fill(bust);
    if (outfit === "santaHat") {
      ctx.fillStyle = "#B91C1C"; ctx.fill(rrPath(-25 * u, 21 * u, 50 * u, 25 * u, 11 * u));
    } else if (outfit === "none") {
      ctx.fillStyle = "#0F5237"; ctx.fill(rrPath(-25 * u, 21 * u, 50 * u, 25 * u, 11 * u));
    }
    ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(bust);

    const coreY = 33 * u;
    ctx.beginPath(); ctx.arc(0, coreY, 7.5 * u, 0, Math.PI * 2);
    ctx.fillStyle = silver; ctx.fill();
    ctx.save(); ctx.globalAlpha *= pose.coreOpacity;
    ctx.beginPath(); ctx.arc(0, coreY, 4.8 * u * pose.coreScale, 0, Math.PI * 2);
    ctx.fillStyle = ledColor; ctx.fill();
    ctx.restore();

    ctx.fillStyle = graphite;
    ctx.fill(rrPath(-8 * u, 15 * u, 16 * u, 7 * u, 3 * u));
  }

  ctx.save();
  ctx.translate(0, isBust ? -7 * u : 2 * u);
  const headRx = (isBust ? 44 : 46) * u;
  const headRy = (isBust ? 31 : 33) * u;

  const antSway = Math.sin(yaw) * headRx * 0.12;
  for (const [sd, antRot] of [[-1, pose.antL], [1, pose.antR]] as [number, number][]) {
    ctx.save();
    ctx.translate(sd * 23 * u + antSway * 0.4, -headRy * 0.92);
    ctx.rotate(antRot);
    ctx.strokeStyle = isMini ? shellMid : graphite;
    ctx.lineWidth = Math.max(1.2, (isMini ? 5.2 : 4.2) * u);
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(sd * 8 * u, -19 * u); ctx.stroke();
    const orbR = Math.max(1.5, (isMini ? 5.4 : 4.8) * u);
    ctx.beginPath(); ctx.arc(sd * 8 * u, -20.5 * u, orbR, 0, Math.PI * 2);
    ctx.fillStyle = ledColor; ctx.fill();
    if (!isMini) {
      ctx.strokeStyle = graphite; ctx.lineWidth = Math.max(0.7, 1.4 * u); ctx.stroke();
    }
    ctx.restore();
  }

  if (isBust) {
    const podW = 8.5 * u;
    const podH = 24 * u;
    ctx.fillStyle = graphite;
    for (const sd of [-1, 1]) {
      const px = sd * headRx - (sd > 0 ? 1.5 * u : podW - 1.5 * u);
      ctx.fill(rrPath(px, -podH * 0.5 + 1 * u, podW, podH, 4 * u));
    }
  }

  const headPath = rrPath(-headRx, -headRy, headRx * 2, headRy * 2, (isBust ? 22 : 24) * u);
  const hg = ctx.createLinearGradient(0, -headRy, 0, headRy);
  hg.addColorStop(0, shellTop); hg.addColorStop(0.45, shellMid); hg.addColorStop(1, shellDeep);
  ctx.fillStyle = hg; ctx.fill(headPath);
  ctx.strokeStyle = strokeCol; ctx.lineWidth = lw; ctx.stroke(headPath);

  const px = Math.sin(yaw) * headRx * 0.22;
  const py = -Math.sin(pitch) * headRy * 0.14;
  const vw = headRx * 1.62;
  const vh = headRy * 1.16;
  const vx = -vw * 0.5 + px;
  const vy = -vh * 0.5 + 2 * u + py;
  const visor = rrPath(vx, vy, vw, vh, vh * 0.38);
  const vg = ctx.createLinearGradient(vx, vy, vx, vy + vh);
  vg.addColorStop(0, "#0A241E"); vg.addColorStop(1, "#102E26");
  ctx.fillStyle = vg; ctx.fill(visor);

  drawFace(visor, articulatedHeadRadius(isMini, R, morph), vw * 0.48, vh * 0.54, isBust);

  if (isBust && outfit === "santaHat") {
    ctx.fillStyle = "#DC2626";
    ctx.beginPath();
    ctx.moveTo(-36 * u, -24 * u);
    ctx.quadraticCurveTo(-2 * u, -62 * u, 38 * u, -30 * u);
    ctx.lineTo(30 * u, -21 * u);
    ctx.quadraticCurveTo(0, -38 * u, -32 * u, -21 * u);
    ctx.closePath(); ctx.fill();
    ctx.fillStyle = "#F8FAFC";
    ctx.fill(rrPath(-39 * u, -29 * u, 76 * u, 9.5 * u, 4.8 * u));
    ctx.beginPath(); ctx.arc(39 * u, -30 * u, 7 * u, 0, Math.PI * 2); ctx.fill();
  } else if (isBust && outfit === "partyHat") {
    ctx.fillStyle = "#0F766E"; ctx.strokeStyle = "#F59E0B"; ctx.lineWidth = lw;
    ctx.beginPath(); ctx.moveTo(0, -58 * u); ctx.lineTo(-19 * u, -25 * u); ctx.lineTo(19 * u, -25 * u); ctx.closePath();
    ctx.fill(); ctx.stroke();
    ctx.fillStyle = "#FBBF24"; ctx.beginPath(); ctx.arc(0, -58 * u, 4.5 * u, 0, Math.PI * 2); ctx.fill();
  }

  ctx.restore(); // head
  ctx.restore(); // root
}
