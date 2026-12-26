// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD airspeed scale, with every bug, strip and flag of FCOM DSC-31-40 "Airspeed".
// Which signal drives what follows FlyByWire's SpeedIndicator.tsx; the picture is new.

import { clamp, has } from '../glass';
import { C } from '../palette';
import { box, poly, ring } from '../pen';
import { Frame, normalLaw, REF, T, Unsourced } from './shared';

const LEFT = 1.9;
const EDGE = 19.03;
const TOP = 38.09;
const FOOT = 123.56;
/** Knots shown above and below the reference; one knot is one millimetre. */
const RANGE = 42;

export function speed(f: Frame): void {
  const { pen, s, t } = f;
  const cas = s.word('speedAr');
  const failed = cas.isFailureWarning() || (cas.isNoComputedData() && !f.onGround);
  if (failed) {
    pen.fill(box(LEFT, TOP, EDGE - LEFT, FOOT - TOP), C.tape);
    pen.line(poly([LEFT, TOP, 23.7, TOP]), C.red).line(poly([LEFT, FOOT, 23.7, FOOT]), C.red);
    pen.line(poly([EDGE, TOP, EDGE, FOOT]), C.red);
    if (t.flash('SPD', true)) {
      pen.text('SPD', 10.4, 83.3, T.largest, C.red, { align: 'm' });
    }
  } else {
    t.flash('SPD', false);
    scale(f, clamp(cas.isNoComputedData() ? 30 : cas.value, 30, 660), cas.isNoComputedData() ? 30 : cas.value);
  }

  if (t.flash('SPDLIM', s.get('facToUse') === 0)) {
    pen.text('SPD', 32.6, 116.6, T.mid, C.red, { align: 'r' }).text('LIM', 32.6, 122.2, T.mid, C.red, { align: 'r' });
  }
  mach(f);
}

function scale(f: Frame, shown: number, cas: number): void {
  const { pen, s, t } = f;
  const at = (kt: number) => REF + shown - kt;
  // the scale ends at 30 kt: at low speed the grey stops there
  const foot = Math.min(FOOT, at(30));
  pen.clip(box(0, TOP, 31, FOOT - TOP));
  pen.fill(box(LEFT, TOP, EDGE - LEFT, foot - TOP), C.tape);
  pen.line(poly([EDGE, TOP, EDGE, foot]), C.white);

  let ticks = '';
  for (let kt = Math.max(30, Math.ceil((shown - 49) / 10) * 10); kt <= Math.min(660, shown + 49); kt += 10) {
    ticks += `M${EDGE - 2.8} ${at(kt).toFixed(2)}H${EDGE}`;
    if (kt % 20 === 0) {
      pen.text(String(kt).padStart(3, '0'), 8.3, at(kt) + T.mid / 2, T.mid, C.white, { align: 'm' });
    }
  }
  pen.line(ticks, C.white);
  bugs(f, at);
  strips(f, at, shown);
  trend(f);
  pen.end();

  pen.line(poly([LEFT, TOP, 23.7, TOP]), C.white);
  if (shown > 72) {
    pen.line(poly([LEFT, FOOT, 23.7, FOOT]), C.white);
  }
  target(f, cas);

  // reference line and triangle
  pen.fill(poly([0.1, REF - 0.42, 2.1, REF - 0.42, 2.1, REF + 0.42, 0.1, REF + 0.42], true), C.yellow);
  pen.fill(poly([14, REF - 0.4, 19.2, REF - 0.4, 23.6, REF - 1.75, 23.6, REF + 1.75, 19.2, REF + 0.4, 14, REF + 0.4], true), C.yellow);

  if (s.on('autoBrakeDecel')) {
    pen.text('DECEL', 20.2, 129, T.mid, C.green, { align: 'r' });
  }
  const v1 = s.num('v1');
  if (s.num('fwcFlightPhase') <= 4 && v1 > 0 && v1 - cas > RANGE && !f.unsourced(Unsourced.V1Invalid)) {
    pen.text(String(Math.round(v1)), 21.3, 43.2, T.tiny, C.cyan);
  }
  if (f.unsourced(Unsourced.V1Invalid)) {
    pen.text('V1', 21.3, 40.8, T.tiny, C.red).text('INOP', 21.3, 44.4, T.tiny, C.red);
  }
}

function bugs(f: Frame, at: (kt: number) => number): void {
  const { pen, s } = f;
  if (s.num('fwcFlightPhase') <= 4) {
    const v1 = s.num('v1');
    const vr = s.num('vr');
    if (v1 > 0 && !f.unsourced(Unsourced.V1Invalid)) {
      pen.line(poly([16.6, at(v1), 22.1, at(v1)]), C.cyan).text('1', 26.2, at(v1) + T.large / 2, T.large, C.cyan, { align: 'm' });
    }
    if (vr > 0) {
      pen.line(ring(20.3, at(vr), 1.26), C.cyan);
    }
  }
  const greenDot = s.word('vMan');
  if (greenDot.isNormalOperation()) {
    pen.line(ring(EDGE, at(greenDot.value), 1.25), C.green, 0.75, 0.3);
  }
  for (const [topic, letter] of [['v3', 'F'], ['v4', 'S']] as const) {
    const v = s.word(topic);
    if (v.isNormalOperation()) {
      pen.line(poly([EDGE, at(v.value), 22.9, at(v.value)]), C.green);
      pen.text(letter, 27.4, at(v.value) + T.large / 2, T.large, C.green, { align: 'm' });
    }
  }
  const next = s.word('vFeNext');
  if (next.isNormalOperation()) {
    const y = at(next.value);
    pen.line(poly([16.2, y - 0.5, EDGE, y - 0.5]) + poly([16.2, y + 0.5, EDGE, y + 0.5]), C.amber);
  }
  // overspeed protection: VMO + 6
  const vmax = s.word('vMax');
  const law = s.word('fcdcDiscreteWord1');
  if (vmax.isNormalOperation() && vmax.value > 240 && law.bitValue(11) && !law.isFailureWarning()) {
    const y = at(vmax.value + 6);
    pen.line(poly([14, y - 0.5, 17, y - 0.5]) + poly([14, y + 0.5, 17, y + 0.5]), C.green, 0.56, 0.25);
  }
}

/** A black strip with coloured squares, starting with a square at its end nearest the current speed. */
function strip(f: Frame, y: number, up: boolean, width: number, square: number, period: number, colour: string): void {
  const far = up ? TOP - 6 : FOOT + 6;
  const near = up ? Math.min(y, FOOT + 6) : Math.max(y, TOP - 6);
  if (up ? near <= far : near >= far) {
    return;
  }
  f.pen.fill(box(EDGE, Math.min(near, far), width, Math.abs(far - near)), C.black);
  let blocks = '';
  const dir = up ? -1 : 1;
  const skip = Math.floor(Math.abs(near - y) / period);
  for (let i = skip; Math.abs(i * period) < Math.abs(far - y); i++) {
    const a = y + dir * i * period;
    blocks += box(EDGE, Math.min(a, a + dir * square), width, square);
  }
  f.pen.fill(blocks, colour);
  f.pen.line(poly([EDGE + width, near, EDGE + width, far]), colour, 0.18);
}

function strips(f: Frame, at: (kt: number) => number, shown: number): void {
  const { pen, s, t } = f;
  const normal = normalLaw(s);
  const airborne = t.since('airborne', !f.onGround);
  const vmax = s.word('vMax');
  const prot = s.word('vAlphaProt');
  const max = s.word('vAlphaMax');
  const stall = s.word('vStallWarn');
  const vls = s.word('vLs');

  if (vmax.isNormalOperation() && vmax.value - shown < RANGE + 1) {
    strip(f, at(vmax.value), true, 3, 2.42, 5.04, C.red);
  }
  if (normal && has(prot) && shown - prot.value < RANGE + 1) {
    strip(f, at(prot.value), false, 2.9, 1.42, 2.92, C.amber);
  }
  // FCOM: stall warning speed from 5 s after lift-off, VLS from 10 s
  if (!normal && has(stall) && airborne >= 5 && shown - stall.value < RANGE + 1) {
    strip(f, at(stall.value), false, 3, 2.42, 5.04, C.red);
  }
  if (airborne >= 10) {
    if (vls.isNormalOperation()) {
      const end = normal ? prot.valueOr(0) : stall.valueOr(0);
      pen.line(poly([EDGE, at(vls.value), 21, at(vls.value), 21, clamp(at(end), TOP - 9, FOOT + 9)]), C.amber);
    }
    if (normal && has(max) && shown - max.value < RANGE + 1) {
      pen.fill(box(EDGE, at(max.value), 3.4, Math.max(0, FOOT + 1 - at(max.value))), C.red);
    }
  }
}

/** Where the speed will be in 10 s: appears above 2 kt, goes below 1. */
function trend(f: Frame): void {
  const { pen, s, t } = f;
  const word = s.raw('vCTrend');
  const value = t.follow('trend', word.value, 12);
  const shows = t.hold('trend', Math.abs(word.value) > 2, Math.abs(word.value) < 1);
  if (!shows || !has(word) || Math.abs(value) < 0.05) {
    return;
  }
  const y = REF - value;
  const d = value > 0 ? 2.45 : -2.45;
  pen.line(poly([15.45, REF, 15.45, y]) + poly([14.2, y + d, 15.45, y, 16.7, y + d]), C.yellow);
}

function target(f: Frame, cas: number): void {
  const { pen, s, t } = f;
  const fg = s.word('pfdSelectedSpeed');
  const word5 = s.word('fmgcDiscreteWord5');
  const managed = has(fg) && word5.bitValueOr(19, false) && !word5.bitValueOr(20, false);
  const chosen = has(fg) ? fg : s.word('fcuSelectedAirspeed');
  const colour = managed ? C.magenta : C.cyan;
  if (t.flash('SPDSEL', chosen.isFailureWarning())) {
    pen.text('SPD SEL', 24, 36.4, T.small, C.red, { align: 'r' });
  }
  const high = s.word('fmgcSpeedMarginHigh');
  const low = s.word('fmgcSpeedMarginLow');
  if (has(chosen)) {
    const d = cas - chosen.value;
    if (d < -RANGE) {
      pen.text(String(Math.round(chosen.value)).padStart(3, '0'), 24.1, 36.4, T.smallest, colour, { align: 'r' });
    } else if (d > RANGE) {
      if (!s.on('autoBrakeDecel')) {
        pen.text(String(Math.round(chosen.value)).padStart(3, '0'), 24.1, 128.3, T.smallest, colour, { align: 'r' });
      }
    } else if (has(high) || has(low)) {
      // with the ECON speed range the target becomes an equals sign
      const y = REF + d;
      pen.line(poly([19.7, y - 0.55, 24.7, y - 0.55]) + poly([19.7, y + 0.55, 24.7, y + 0.55]), C.magenta, 0.56, 0.25);
    } else {
      const y = REF + d;
      pen.line(poly([19.5, y, 24.7, y - 2.9, 24.7, y + 2.9], true), colour, 0.6, 0.25);
    }
  }
  if (has(high) && Math.abs(cas - high.value) < RANGE) {
    const y = REF + cas - high.value;
    pen.line(poly([19.6, y, 24.7, y - 2.9, 24.7, y]), C.magenta, 0.6, 0.25);
  }
  if (has(low) && Math.abs(cas - low.value) < RANGE) {
    const y = REF + cas - low.value;
    pen.line(poly([19.6, y, 24.7, y + 2.9, 24.7, y]), C.magenta, 0.6, 0.25);
  }
}

/** Above Mach 0.5, until it falls below 0.45. */
function mach(f: Frame): void {
  const { pen, s, t } = f;
  const m = s.raw('mach');
  const failed = m.isFailureWarning();
  if (t.flash('MACH', failed)) {
    pen.text('MACH', 5.6, 137, T.largest, C.red);
  }
  if (t.hold('mach', m.value > 0.5, m.value < 0.45) && !failed) {
    const usable = m.isNormalOperation() || m.isFunctionalTest();
    pen.text(`.${String(usable ? Math.round(m.value * 1000) : 0).padStart(3, '0')}`, 5.7, 137, T.largest, C.green);
  }
}
