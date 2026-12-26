// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD vertical speed, with the TCAS advisory sectors (FCOM DSC-31-40 "Vertical speed" and
// DSC-34-SURV-60). Which signal drives what follows FlyByWire's VerticalSpeedIndicator.tsx; the picture is new.

import { Arinc429Word } from '@flybywiresim/fbw-sdk';

import { has } from '../glass';
import { C } from '../palette';
import { box, poly } from '../pen';
import { Frame, REF, T } from './shared';

/** Where the needle turns about, and where it ends. */
const PIVOT = 162.74;
const TIP = 12;
const PLATE = `M151.84 131.72L155.97 116.1V45.54L151.84 29.92H146.3V131.72Z`;

/** The scale opens up near zero and closes towards 6000 ft/min. */
const rise = (vs: number): number => {
  const v = Math.abs(vs);
  const mm = v < 1000 ? v * 0.02722 : v < 2000 ? 27.22 + (v - 1000) * 0.0101 : v < 6000 ? 37.32 + (v - 2000) * 0.002525 : 47.37;
  return -Math.sign(vs) * mm;
};

const bits = (w: Arinc429Word, from: number, to: number) => (w.value >> (from - 1)) & ((1 << (to - from + 1)) - 1);

const limitOf = (code: number, rate: number, sign: number): number =>
  code === 1 ? rate : sign * ([0, 0, 250, 500, 1000, 2000][code] ?? 32767);

export function verticalSpeed(f: Frame): void {
  const { pen, s, t } = f;
  const vs = s.word('vs');
  pen.fill(PLATE, C.tape);

  const advice = s.raw('a32nx_tcas_vertical_resolution_advisory_word');
  const mode = s.raw('a32nx_tcas_mode_word');
  const fault = s.raw('a32nx_tcas_fault_summary_word');
  const broken = advice.isFailureWarning() || fault.isFailureWarning() || fault.bitValue(20);
  const standby = mode.bitValue(25) && !(mode.bitValue(23) || mode.bitValue(24) || mode.isFailureWarning());
  if (t.flash('TCAS', broken && !standby)) {
    'TCAS'.split('').forEach((c, i) => pen.text(c, 142.6, 101 + i * 5.2, T.mid, C.amber, { align: 'm' }));
  }
  if (t.flash('VS', vs.isFailureWarning())) {
    ['V', '/', 'S'].forEach((c, i) => pen.text(c, 151, 77.6 + i * 5.8, T.largest, C.red, { align: 'm' }));
  }
  if (vs.isFailureWarning()) {
    return;
  }
  const now = Math.round(t.lag('vs', vs.value, 2) * 10) / 10;

  // advisories: which rates are forbidden, and which one to fly to
  const down = bits(advice, 27, 29);
  const up = bits(advice, 24, 26);
  const downActive = !broken && down > 0 && down < 6;
  const upActive = !broken && up > 0 && up < 6;
  const rate = (advice.bitValue(17) ? -1 : 1) * Math.min(bits(advice, 11, 16), 6000) * 100;
  const upper = limitOf(down, rate, 1);
  const lower = limitOf(up, rate, -1);
  if (upActive || downActive) {
    sectors(f, upActive, downActive, upper, lower, bits(advice, 18, 20));
  }

  let heavy = '';
  let fine = '';
  for (const side of [-1, 1]) {
    for (const v of [1000, 2000, 6000]) {
      const y = REF + rise(side * v);
      heavy += poly([149.9, y, 151.8, y]);
      pen.text(String(v / 1000), 148.1, y + T.smallest / 2, T.smallest, C.white, { align: 'm' });
    }
    for (const v of [500, 1500, 4000]) {
      const y = REF + rise(side * v);
      fine += poly([149.9, y, 151.7, y]);
    }
  }
  pen.line(heavy, C.white, 1).line(fine, C.white, 0.5);
  pen.fill(box(145.8, REF - 0.75, 6.05, 1.5), C.yellow);

  const ra = s.word('chosenRa');
  const steep = Math.abs(now) >= 6000 || (has(ra) && ((now <= -2000 && f.height <= 2500 && f.height >= 1000) || (now <= -1200 && f.height <= 1000)));
  const y = rise(now);
  const colour = upActive || downActive ? C.white : steep ? C.amber : C.green;
  pen.clip(box(146, 28, 12.8, 106));
  pen.line(poly([PIVOT - 5, REF + (5 / TIP) * y, PIVOT - TIP, REF + y]), colour, 1.15, 0.35);
  pen.end();

  if (Math.abs(now) >= 200) {
    const forbidden = (upActive && lower > now) || (downActive && upper < now);
    const text = String(Math.round(Math.abs(now) / 100)).padStart(2, '0');
    const ty = REF + y - Math.sign(now) * 2.5;
    pen.fill(box(151.3, ty - 2.35, 7.3, 4.7), C.black);
    // barometric data standing in for the inertial: the figures get an amber frame
    if (!s.raw('vsInert').isNormalOperation()) {
      pen.line(box(151.4, ty - 2.3, 7, 4.6), C.amber, 0.45);
    }
    pen.text(text, 155, ty + T.smallest / 2, T.smallest, forbidden ? C.red : steep ? C.amber : C.green, { align: 'm' });
  }
}

function sectors(f: Frame, up: boolean, down: boolean, upper: number, lower: number, control: number): void {
  const { pen } = f;
  const outer = PIVOT - 10.9;
  const inner = PIVOT - 6.77;
  const ratio = 6.77 / 10.9;
  // only the band between the scale and the figures is coloured
  pen.clip(`M${outer} 29.92L${inner} 45.54V116.1L${outer} 131.72Z`);
  const both = up && down;
  const corrective = control === 4 || control === 5;
  if (down) {
    const y = rise(upper);
    pen.fill(poly([outer, 29.9, outer, REF + y, inner, REF + ratio * y, inner, 29.9], true), C.red);
  }
  if (up) {
    const y = rise(lower);
    pen.fill(poly([outer, 131.7, outer, REF + y, inner, REF + ratio * y, inner, 131.7], true), C.red);
  }
  const flyUp = up && control === 4 && !both;
  const flyDown = down && control === 5 && !both;
  if (flyUp || flyDown || (both && corrective)) {
    const a = rise(upper);
    const b = rise(lower);
    // one-sided advice: the green sector starts at the limit and is 18 mm tall
    const topOuter = flyUp ? REF + b * ratio - 18 : REF + a;
    const topInner = flyUp ? topOuter : REF + ratio * a;
    const footOuter = flyDown ? REF + a * ratio + 18 : REF + b;
    const footInner = flyDown ? footOuter : REF + ratio * b;
    pen.fill(poly([outer, topOuter, outer, footOuter, inner, footInner, inner, topInner], true), C.green);
  }
  pen.end();
}
