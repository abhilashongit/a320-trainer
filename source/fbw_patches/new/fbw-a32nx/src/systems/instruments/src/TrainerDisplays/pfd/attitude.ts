// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD attitude sphere, guidance symbols, radio height and the warnings in front of them (FCOM
// DSC-31-40 "Attitude", "Flight path vector", "Guidance", "Flags"). Which signal drives what follows FlyByWire's
// AttitudeIndicator*.tsx, FlightPath*.tsx and AttitudeIndicatorWarnings.tsx; the picture is new.

import { clamp, has } from '../glass';
import { C } from '../palette';
import { box, poly, ring } from '../pen';
import { Frame, pitchOffset, REF, rollRetreat, T, turnTo, Unsourced } from './shared';

/** Middle of the sphere. */
const X = 68.906;
const L = 32.14;
const R = 105.67;
const RADIUS = 42.06;
const SPHERE = `M${L} 60.39A${RADIUS} ${RADIUS} 0 0 1 ${R} 60.39L${R} 101.25A${RADIUS} ${RADIUS} 0 0 1 ${L} 101.25Z`;
/** Where the sky keeps its place whatever the pitch, and the ground its own. */
const UPPER = 49.25;
const LOWER = 112.39;

const polar = (degrees: number, radius: number): [number, number] => [
  X + radius * Math.sin((degrees * Math.PI) / 180),
  REF - radius * Math.cos((degrees * Math.PI) / 180),
];

/** Pitch scale: [pitch, half width, figure]. */
const LADDER: [number, number, string][] = [];
for (let p = 2.5; p < 30; p += 2.5) {
  // every 2.5 degrees from 10 down to 30 up
  const row: [number, string] = p % 10 === 0 ? [9.5, String(p)] : p % 5 === 0 ? [4.5, ''] : [2.5, ''];
  LADDER.push([p, ...row]);
  if (p <= 10) {
    LADDER.push([-p, ...row]);
  }
}
LADDER.push([-15, 4.5, ''], [-20, 9.5, '20']);
for (const sign of [1, -1]) {
  LADDER.push([sign * 30, 13, '30'], [sign * 50, 16, '50'], [sign * 80, 21, '80']);
}

const attitudeGood = (f: Frame) => f.s.word('pitchAr').isNormalOperation() && f.s.word('rollAr').isNormalOperation();

export function sphere(f: Frame): void {
  const { pen, s, t } = f;
  if (!attitudeGood(f)) {
    if (t.flash('ATT', true)) {
      pen.text('ATT', X, 83.4, T.largest, C.red, { align: 'm' });
    }
    return;
  }
  t.flash('ATT', false);
  const pitch = s.word('pitchAr').value;
  const roll = s.word('rollAr').value;
  const lift = pitchOffset(pitch);

  pen.clip(SPHERE).turn(-roll, X, REF);
  pen.fill(box(X - 48, REF - 60, 96, 120), lift > 0 ? C.sky : C.earth);
  const horizon = clamp(REF + lift, REF - 60, REF + 60);
  pen.fill(box(X - 48, REF - 60, 96, horizon - REF + 60), C.sky);
  pen.fill(box(X - 48, horizon, 96, REF + 60 - horizon), C.earth);
  ladder(f, lift);

  // sky above and ground below the pitch scale
  pen.fill(box(X - 48, REF - 60, 96, UPPER - REF + 60), C.sky);
  pen.line(poly([X - 28, UPPER, X + 28, UPPER]), C.white);
  const ra = s.word('chosenRa');
  // the ground line comes up from below 570 ft, meeting the horizon at touchdown
  const rise = has(ra) ? 0.1 * f.height : 200;
  const ground = LOWER + clamp(pitchOffset(pitch + rise) - 31.563, -63.09, 0);
  pen.fill(box(X - 48, ground, 96, REF + 60 - ground), C.earth);
  pen.line(poly([X - 48, ground, X + 48, ground]), C.white);

  horizonHeading(f, clamp(lift, -31.563, 31.563));
  rollIndex(f, roll);
  radioHeight(f, roll);
  pen.end();
}

function ladder(f: Frame, lift: number): void {
  const { pen, s, t } = f;
  const at = (p: number) => REF + lift - pitchOffset(p);
  const inView = (y: number) => y > UPPER - 4 && y < REF + 46;
  let bars = '';
  for (const [p, half, figure] of LADDER) {
    const y = at(p);
    if (!inView(y)) {
      continue;
    }
    bars += poly([X - half, y, X + half, y]);
    if (figure) {
      // the 30 degree figures leave room for the marks of the pitch protection
      const gap = p === 30 ? 5.6 : 2.2;
      pen.text(figure, X - half - gap, y + T.small / 2, T.small, C.white, { align: 'r' });
      pen.text(figure, X + half + gap, y + T.small / 2, T.small, C.white);
    }
  }
  if (bars) {
    pen.line(bars, C.white);
  }
  // chevrons pointing back to the horizon
  const chevron = (p: number, down: boolean, size: number) => {
    const y = at(p);
    if (!inView(y - size) && !inView(y + size)) {
      return;
    }
    const d = down ? 1 : -1;
    pen.line(poly([X - size, y - d * size * 0.87, X, y + d * size * 0.87, X + size, y - d * size * 0.87, X + size * 0.65, y - d * size * 0.87, X, y + d * size * 0.26, X - size * 0.65, y - d * size * 0.87], true), C.red, 0.7);
  };
  chevron(42, true, 8);
  chevron(63, true, 11.5);
  chevron(90, true, 15);
  chevron(-40, false, 8);
  chevron(-63, false, 11.5);
  chevron(-90, false, 15);

  // pitch limits of normal law at 30 up and 15 down: green bars, or amber crosses when the protection is lost
  const law = s.word('fcdcDiscreteWord1');
  const protectedPitch = law.bitValue(11) && !law.isFailureWarning();
  for (const [p, x] of [[30, 17.4], [-15, 9]] as const) {
    const y = at(p);
    if (!inView(y)) {
      continue;
    }
    for (const side of [-1, 1]) {
      const a = X + side * x;
      const b = X + side * (x - 4);
      if (protectedPitch) {
        pen.line(poly([a, y - 0.7, b, y - 0.7]) + poly([a, y + 0.7, b, y + 0.7]), C.green);
      } else {
        const m = (a + b) / 2;
        pen.line(poly([m - 0.75, y - 0.75, m + 0.75, y + 0.75]) + poly([m - 0.75, y + 0.75, m + 0.75, y - 0.75]), C.amber);
      }
    }
  }

  // tail strike limit on landing: below 400 ft, until the aircraft is slow
  const ra = s.word('chosenRa');
  if (t.now > 2 && has(ra) && ra.value <= 400 && s.word('speedAr').value >= 50 && s.num('tla1') < 35 && s.num('tla2') < 35) {
    const y = at(12.7) + 0.2;
    pen.line(poly([X + 3.8, y - 7.2, X + 6.7, y - 7.2, X, y + 0.8, X - 6.7, y - 7.2, X - 3.8, y - 7.2, X, y - 2.7], true), C.amber);
  }
  pen.line(poly([X - 48, REF + lift, X + 48, REF + lift]), C.white, 0.62, 0.35);
}

/** Heading marks every 10 degrees along the horizon, and the selected heading while the flight director is off. */
function horizonHeading(f: Frame, lift: number): void {
  const { pen, s } = f;
  const heading = s.word('heading');
  if (!heading.isNormalOperation()) {
    return;
  }
  const y = REF + lift;
  let marks = '';
  for (let h = Math.ceil((heading.value - 36) / 10) * 10; h <= heading.value + 36; h += 10) {
    marks += poly([X + (h - heading.value) * 1.5, y, X + (h - heading.value) * 1.5, y + 2]);
  }
  pen.line(marks, C.white);
  const trk = s.word('fcuDiscreteWord1').bitValueOr(25, false);
  const selected = s.word(trk ? 'fcuSelectedTrack' : 'fcuSelectedHeading');
  if (s.word('fcuEisDiscreteWord2').bitValueOr(23, false) && has(selected)) {
    const x = X + turnTo(selected.value, heading.value) * 1.5;
    if (Math.abs(x - X) <= 45) {
      pen.line(poly([x, y, x, y - 9]), C.cyan, 0.8, 0.3);
    }
  }
}

/** Roll index with the sideslip index under it: yellow, blue while it is a target after an engine failure. */
function rollIndex(f: Frame, roll: number): void {
  const { pen, s, t } = f;
  const beta = s.word('estimatedBeta');
  const goal = s.word('betaTarget');
  const lat = s.word('latAcc');
  const smooth = t.lag('lat', lat.valueOr(0), 0.5);
  const lost = f.onGround ? lat.isFailureWarning() : lat.isFailureWarning() && beta.isFailureWarning();
  let slip = (-clamp(smooth, -0.3, 0.3) * 15) / 0.3;
  let isTarget = false;
  if (!f.onGround && !beta.isFailureWarning()) {
    isTarget = has(goal);
    slip = clamp(beta.value - (isTarget ? goal.value : 0), -15, 15);
  }
  const y = rollRetreat(roll);
  pen.line(poly([X, 39.75 + y, X + 2.86, 44 + y, X - 2.86, 44 + y], true), C.yellow, 0.6, 0.25);
  if (lost) {
    // steady, unlike the other flags
    pen.text('SI', X, 48.7 + y, T.small, C.red, { align: 'm', rim: 0.25 });
  } else {
    pen.line(poly([X + slip - 3.55, 45 + y, X + slip + 3.55, 45 + y, X + slip + 5.05, 47.2 + y, X + slip - 5.05, 47.2 + y], true), isTarget ? C.cyan : C.yellow, 0.6, 0.25);
  }
}

function radioHeight(f: Frame, roll: number): void {
  const { pen, s, t } = f;
  if (f.unusual) {
    return;
  }
  const ra = s.word('chosenRa');
  const dh = s.raw('fmDhRaw');
  const dhSet = has(dh) && dh.value >= 0;
  const y = -rollRetreat(roll);
  const climbing = s.num('fmgcFlightPhase') <= 3;
  const limit = s.raw(climbing ? 'fmTransAltRaw' : 'fmTransLvlRaw');
  const alt = s.word('altitudeAr');
  const low = limit.isNormalOperation() && !alt.isNoComputedData() && alt.value < limit.value * (climbing ? 1 : 100);
  if (ra.isFailureWarning()) {
    // the flag flashes below the transition altitude only
    const blink = t.flash('RA', low);
    if (blink || !low) {
      pen.text('RA', X, 119.7 + y, T.large, C.red, { align: 'm', rim: 0.3 });
    }
  } else {
    t.flash('RA', false);
    if (!ra.isNoComputedData() && f.height < 2500) {
      const h = f.height;
      // every foot below 10, every 5 below 50, every 10 above
      const step = h < 10 ? 1 : h <= 50 ? 5 : 10;
      const green = dhSet ? h > dh.value + 100 : h > 400;
      pen.text(String(Math.round(h / step) * step + 0), X, 119.7 + y, h < 400 ? T.largest : T.large, green ? C.green : C.amber, { align: 'm', rim: 0.3 });
    }
  }
  if (t.flash('DH', has(ra) && dhSet && f.height <= dh.value, 3)) {
    pen.text('DH', X, 113.1 + y, T.largest, C.amber, { align: 'm', rim: 0.3 });
  }
}

/** The fixed roll scale, drawn on the edge of the sphere. */
export function rollScale(f: Frame): void {
  const { pen, s } = f;
  if (!attitudeGood(f)) {
    return;
  }
  let scale = '';
  const [ax, ay] = polar(-31.4, RADIUS);
  const [bx, by] = polar(31.4, RADIUS);
  scale += `M${ax} ${ay}A${RADIUS} ${RADIUS} 0 0 1 ${bx} ${by}`;
  for (const side of [-1, 1]) {
    // open boxes at 10, 20 and 30 degrees, a single stroke at 45
    for (const [a, half, length] of [[10, 1.35, 2.65], [20, 1.35, 2.65], [30, 1.35, 3.65]] as const) {
      const p1 = polar(side * a - half, RADIUS);
      const p2 = polar(side * a - half, RADIUS + length);
      const p3 = polar(side * a + half, RADIUS + length);
      const p4 = polar(side * a + half, RADIUS);
      scale += poly([...p1, ...p2, ...p3, ...p4]);
    }
    scale += poly([...polar(side * 45, RADIUS), ...polar(side * 45, RADIUS + 4)]);
  }
  pen.line(scale, C.white, 0.42);
  pen.line(poly([X, 38.6, X - 2.5, 34.9, X + 2.5, 34.9], true), C.yellow, 0.6);

  const law = s.word('fcdcDiscreteWord1');
  const protectedRoll = law.bitValue(11) && !law.isFailureWarning();
  for (const side of [-1, 1]) {
    const x = X + side * 36.75;
    if (protectedRoll) {
      pen.line(poly([x, 61.3, x + side * 1.57, 60.5]) + poly([x, 62.9, x + side * 1.57, 62.1]), C.green, 0.45);
    } else {
      const m = x + side * 1.25;
      pen.line(poly([m - 0.9, 60.7, m + 0.9, 62.5]) + poly([m - 0.9, 62.5, m + 0.9, 60.7]), C.amber);
    }
  }
}

/** Aircraft symbol, flight director, flight path symbols and stick order, in front of the sphere. */
export function guidance(f: Frame): void {
  const { pen, s, t } = f;
  if (!attitudeGood(f)) {
    return;
  }
  stick(f);
  pen.fill(box(X - 1.26, REF - 1.26, 2.52, 2.52), C.black);
  const eis = s.word('fcuEisDiscreteWord2');
  const fdOff = eis.bitValueOr(23, false);
  const engaged = s.on('fdEngaged');
  const trk = s.word('fcuDiscreteWord1').bitValueOr(25, false);
  const roll = s.word('rollFdCommand');
  const pitch = s.word('pitchFdCommand');
  const yaw = s.word('yawFdCommand');
  const flashRoll = s.word('fmgcDiscreteWord2').bitValueOr(28, false);
  const flashPitch = s.word('fmgcDiscreteWord5').bitValueOr(24, false);
  const shown = engaged && !fdOff && !f.unusual;
  const flagged = !fdOff && !f.unusual && (!engaged || roll.isFailureWarning() || pitch.isFailureWarning() || (yaw.isFailureWarning() && f.onGround));

  if (shown && has(yaw)) {
    const x = X - clamp(yaw.value, -45, 45) * 0.44;
    pen.line(poly([x - 1, 82.5, x - 1, 95.9, x + 1, 95.9, x + 1, 82.5, x, 80.8], true), C.green, 0.56, 0.25);
  }
  if (shown && !trk) {
    const bars: [string, boolean][] = [];
    if (has(roll) && (!flashRoll || t.beat())) {
      const x = X + clamp(roll.value, -45, 45) * 0.44;
      bars.push([poly([x, 61.7, x, 100]), true]);
    }
    if (has(pitch) && (!flashPitch || t.beat())) {
      const y = REF + clamp(pitch.value, -22.5, 22.5) * 0.89;
      bars.push([poly([49.3, y, 88.5, y]), true]);
    }
    // both dark edges first, so that neither bar cuts the other
    for (const [bar] of bars) {
      pen.line(bar, C.black, 1.1);
    }
    for (const [bar] of bars) {
      pen.line(bar, C.green, 0.75);
    }
  }
  if (t.flash('FD', flagged)) {
    pen.text('FD', 47.5, 56.2, T.largest, C.red, { align: 'm', rim: 0.3 });
  }

  // with the flight path vector shown the aircraft symbol steps back, except in take-off and go-around
  const fma = s.word('fcuAtsFmaDiscreteWord');
  const back = trk && !(fma.bitValueOr(11, false) || fma.bitValueOr(13, false));
  const outline = back ? C.dimYellow : C.yellow;
  const right = poly([88.55, 86.1, 91.07, 86.1, 91.07, 82.08, 103.66, 82.08, 103.66, 79.56, 88.55, 79.56], true);
  const left = poly([49.26, 86.1, 46.74, 86.1, 46.74, 82.08, 34.15, 82.08, 34.15, 79.56, 49.26, 79.56], true);
  pen.fill(right, C.black).fill(left, C.black);
  pen.line(right, outline, 0.6, 0.25).line(left, outline, 0.6, 0.25).line(box(X - 1.26, REF - 1.26, 2.52, 2.52), outline, 0.6, 0.25);

  if (trk) {
    flightPath(f, shown && has(roll) && has(pitch) && ((!flashRoll && !flashPitch) || t.beat()));
  } else {
    t.flash('FPV', false);
  }
  warnings(f);
}

function flightPath(f: Frame, director: boolean): void {
  const { pen, s, t } = f;
  const fpa = s.word('fpa');
  const drift = s.word('da');
  const good = fpa.isNormalOperation() && drift.isNormalOperation();
  if (t.flash('FPV', !good)) {
    pen.text('FPV', 57, 90, T.largest, C.red, { align: 'm', rim: 0.3 });
  }
  if (!good) {
    return;
  }
  const bank = (s.word('rollAr').value * Math.PI) / 180;
  const across = clamp(drift.value, -21, 21) * 1.5;
  const down = pitchOffset(s.word('pitchAr').value) - pitchOffset(fpa.value);
  const cos = Math.cos(bank);
  const sin = -Math.sin(bank);
  const x = X + across * cos - down * sin;
  const y = REF + down * cos + across * sin;

  const bird = ring(x, y, 2.27) + poly([x + 2.27, y, x + 7.3, y]) + poly([x - 2.27, y, x - 7.3, y]) + poly([x, y - 2.27, x, y - 4.9]);
  pen.line(bird, C.green, 0.6, 0.25);

  if (director) {
    const order = clamp(s.word('pitchFdCommand').value, -22.5, 22.5) * 1.9;
    const cx = x - order * sin;
    const cy = y + order * cos;
    const tilt = clamp(s.word('rollFdCommand').value, -45, 45) * 0.77;
    pen.push().turn(tilt, cx, cy);
    pen.line(ring(cx, cy, 1) + poly([cx + 1, cy, cx + 8.55, cy, cx + 15.1, cy - 1.5, cx + 15.1, cy + 1.5, cx + 8.55, cy]) + poly([cx - 1, cy, cx - 8.55, cy, cx - 15.1, cy - 1.5, cx - 15.1, cy + 1.5, cx - 8.55, cy]), C.green, 0.6, 0.25);
    pen.end();
  }
}

/** Sidestick order on the ground, from the first engine start. */
function stick(f: Frame): void {
  const { pen, s } = f;
  const orders = ['fcdcCaptPitchCommand', 'fcdcFoPitchCommand', 'fcdcCaptRollCommand', 'fcdcFoRollCommand'].map((k) => s.word(k));
  if (!s.on('noseGearCompressed') || !(s.on('engOneRunning') || s.on('engTwoRunning')) || orders.some((w) => w.isFailureWarning())) {
    return;
  }
  const off = (bit: number) => s.word('fcdc1DiscreteWord2').bitValueOr(bit, false) || s.word('fcdc2DiscreteWord2').bitValueOr(bit, false);
  const capt = off(28) ? 0 : 1;
  const fo = off(29) ? 0 : 1;
  const y = REF - clamp(capt * orders[0].value + fo * orders[1].value, -16, 16) * 1.43875;
  const x = X + clamp(capt * orders[2].value + fo * orders[3].value, -20, 20) * 1.478;
  let frame = '';
  let cross = '';
  for (const h of [-1, 1]) {
    for (const v of [-1, 1]) {
      frame += poly([X + h * 23.4, REF + v * 22.93, X + h * 29.47, REF + v * 22.93, X + h * 29.47, REF + v * 16.9]);
      cross += poly([x + h * 5.1, y + v * 0.76, x + h * 0.76, y + v * 0.76, x + h * 0.76, y + v * 5.1]);
    }
  }
  pen.line(frame + cross, C.white, 0.58, 0.2);
}

function warnings(f: Frame): void {
  const { pen, s, t } = f;
  const row = s.raw('rowRopWord1Raw');
  const braking = row.bitValueOr(11, false);
  const wet = row.bitValueOr(14, false);
  const short = row.bitValueOr(15, false);
  const fwc = s.raw('fwc_discrete_word_126_1');
  const stall = fwc.bitValueOr(17, false) && !fwc.bitValue(28);
  const reverse = braking && !wet && !short && !stall;
  const shear = f.windshear && !reverse;
  const ahead = f.unsourced(Unsourced.WindshearAheadWarning) ? C.red : f.unsourced(Unsourced.WindshearAheadCaution) ? C.amber : null;
  const say = (id: string, on: boolean, text: string, y: number, colour: string, size: number = T.large) => {
    if (t.flash(id, on)) {
      pen.text(text, X, y, size, colour, { align: 'm', rim: 0.35 });
    }
  };
  const HIGH = 70.3;
  const LOW = 78;
  say('MAXREV', reverse, 'MAX REVERSE', LOW, C.red);
  say('MAXBRK', reverse, 'MAX BRAKING', HIGH, C.red);
  say('IFWET', wet && !short && !stall, 'IF WET:RWY TOO SHORT', HIGH, C.amber, T.small);
  say('SHORT', short && !stall, 'RWY TOO SHORT', HIGH, C.red);
  say('STALL', stall, 'STALL   STALL', LOW, C.red);
  say('RUDDER', f.unsourced(Unsourced.StopRudderInput) && !stall, 'STOP RUDDER INPUT', HIGH, C.red, T.smaller);
  say('SHEAR', shear, 'WINDSHEAR', LOW, C.red);
  say('AHEAD', ahead !== null && !reverse && !shear && !stall, 'W/S AHEAD', LOW, ahead ?? C.amber);
  if (s.raw('oansWord1Raw').bitValueOr(11, false)) {
    pen.fill(box(49.9, 68.6, 38, 8.4), C.black).line(box(49.9, 68.6, 38, 8.4), C.yellow);
    if (t.beat()) {
      pen.text('RWY AHEAD', X, 75.3, T.large, C.yellow, { align: 'm' });
    }
  }
  // both pilots' attitudes compared: 5 degrees apart in pitch or roll
  if (t.flash('CHECKATT', f.checkAttitude)) {
    pen.text('CHECK ATT', X, 57.5, T.large, C.amber, { align: 'm', rim: 0.35 });
  }
}
