// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD altitude scale, readout, target, barometric reference and metric altitude (FCOM DSC-31-40
// "Altitude"). Which signal drives what follows FlyByWire's AltitudeIndicator.tsx, DigitalAltitudeReadout.tsx and
// LinearDeviationIndicator.tsx; the picture is new.

import { clamp, has } from '../glass';
import { C } from '../palette';
import { box, poly } from '../pen';
import { Frame, REF, T } from './shared';

const LEFT = 117.75;
const RIGHT = 130.85;
const TOP = 38.09;
const FOOT = 123.56;
/** Feet above and below the reference, and millimetres to a foot. */
const RANGE = 570;
const MM = 0.075;

const OUTLINE = poly([LEFT, 76.34, RIGHT, 76.34, RIGHT, 73.67, 139.71, 73.67, 139.71, 87.98, RIGHT, 87.98, RIGHT, 85.31, LEFT, 85.31]);

export function altitude(f: Frame): void {
  const { pen, s, t } = f;
  const alt = s.word('altitudeAr');
  const good = alt.isNormalOperation() || alt.isFunctionalTest();
  const at = (feet: number) => REF + (alt.value - feet) * MM;
  pen.fill(box(LEFT, TOP, RIGHT - LEFT, FOOT - TOP), C.tape);

  if (!good) {
    pen.line(poly([LEFT, TOP, RIGHT, TOP, RIGHT, FOOT, LEFT, FOOT]), C.red);
    pen.fill(box(LEFT, 76.34, 13.6, 8.97), C.black);
    if (t.flash('ALT', true)) {
      pen.text('ALT', 124.4, 83.4, T.largest, C.red, { align: 'm' });
    }
  } else {
    t.flash('ALT', false);
    scale(f, alt.value, at);
  }

  if (t.flash('CHECKALT', checkAltitude(f))) {
    // two columns down the right of the scale, laid out as FCOM shows them
    'CHECK'.split('').forEach((c, i) => pen.text(c, 133.7, 46 + i * 5, T.smaller, C.amber, { align: 'm' }));
    'ALT'.split('').forEach((c, i) => pen.text(c, 138.1, 51 + i * 5, T.smaller, C.amber, { align: 'm' }));
  }
  if (good) {
    target(f, alt.value, at);
    metric(f, alt.value);
    readout(f, alt.value);
    profile(f, alt.value);
  }
  baro(f, alt.value);
}

function checkAltitude(f: Frame): boolean {
  const a = f.s.raw('a32nx_fwc_discrete_word_124_1');
  const b = f.s.raw('a32nx_fwc_discrete_word_124_2');
  return a.bitValue(24) || a.bitValue(25) || b.bitValue(24) || b.bitValue(25);
}

function scale(f: Frame, alt: number, at: (feet: number) => number): void {
  const { pen, s } = f;
  const phase = s.num('fwcFlightPhase');
  const landing = phase === 7 || phase === 8;
  const eis = s.word('fcuEisDiscreteWord2');
  const qnh = eis.bitValueOr(29, false) && !eis.bitValueOr(28, false);
  const elevation = s.word('landingElevation');

  pen.clip(box(114, TOP, 26, FOOT - TOP));
  let ticks = '';
  let marks = '';
  for (let ft = Math.max(-1500, Math.ceil((alt - 640) / 100) * 100); ft <= Math.min(50000, alt + 640); ft += 100) {
    ticks += `M${RIGHT - 2} ${at(ft).toFixed(2)}H${RIGHT}`;
    if (ft % 500 === 0) {
      pen.text(String(Math.abs(ft) / 100).padStart(3, '0'), 122.9, at(ft) + T.mid / 2, T.mid, C.white, { align: 'm' });
      marks += poly([115.8, at(ft) + 1.1, 117.2, at(ft), 115.8, at(ft) - 1.1]);
    }
  }
  pen.line(ticks, C.white).line(marks, C.white);
  // landing elevation: a blue bar across the scale (FlyByWire fills the scale brown below it)
  if (landing && qnh && has(elevation) && Math.abs(alt - elevation.value) < RANGE + 40) {
    pen.fill(box(LEFT, at(elevation.value) - 0.6, RIGHT - LEFT, 1.2), C.cyan);
  }
  pen.line(poly([RIGHT, TOP, RIGHT, FOOT]), C.white);

  // ground: a red ribbon from the radio height
  const ra = s.word('chosenRa');
  if (has(ra) && f.height <= RANGE) {
    pen.fill(box(131.15, REF + f.height * MM, 2.9, FOOT - REF - f.height * MM), C.red);
  }
  const mda = s.raw('fmMdaRaw');
  const qfe = !eis.bitValueOr(29, true);
  if (has(mda) && Math.abs(mda.value - alt) <= RANGE && (has(ra) || (landing && (qfe || (qnh && has(elevation)))))) {
    pen.fill(box(127.9, at(mda.value) - 0.56, 5.8, 1.12), C.amber);
  }
  pen.end();
  pen.line(poly([LEFT, TOP, 135.6, TOP]) + poly([LEFT, FOOT, 135.6, FOOT]), C.white);
}

/** The altitude being flown to: the FCU's, or a constraint of the flight plan the aircraft will respect. */
function chosenTarget(f: Frame) {
  const { s } = f;
  const selected = s.word('fcuSelectedAltitude');
  const constraint = s.word('fmgcFmAltitudeConstraint');
  const word1 = s.word('fmgcDiscreteWord1');
  const ignored = s.word('fmgcDiscreteWord4').bitValueOr(14, false) || word1.bitValueOr(22, false) || word1.bitValueOr(23, false);
  if (ignored) {
    return { word: selected, colour: C.white };
  }
  return has(constraint) ? { word: constraint, colour: C.magenta } : { word: selected, colour: C.cyan };
}

function target(f: Frame, alt: number, at: (feet: number) => number): void {
  const { pen, s, t } = f;
  const { word, colour } = chosenTarget(f);
  if (t.flash('ALTSEL', !has(word))) {
    pen.text('ALT SEL', 136, 37.1, T.small, C.red, { align: 'r' });
  }
  if (!has(word)) {
    return;
  }
  const eis = s.word('fcuEisDiscreteWord2');
  const std = eis.bitValueOr(28, false) || eis.isFailureWarning();
  const level = std ? String(Math.round(word.value / 100)).padStart(3, '0') : String(Math.round(word.value));
  const d = alt - word.value;
  if (Math.abs(d) > RANGE) {
    pen.text((std ? 'FL' : '') + level, 135.8, d > 0 ? 128.7 : 37, std ? T.smaller : T.mid, colour, { align: 'r' });
    return;
  }
  const y = at(word.value);
  pen.clip(box(114, TOP - 0.3, 26, FOOT - TOP + 0.6));
  pen.fill(box(LEFT, y - 3.05, std ? 12.7 : 19.2, 6.1), C.black);
  pen.line(poly([122.8, y - 3, 122.8, y - 9.55, 115.75, y - 9.55, 115.75, y - 1, 117.7, y]), colour);
  pen.line(poly([122.8, y + 3, 122.8, y + 9.55, 115.75, y + 9.55, 115.75, y + 1, 117.7, y]), colour);
  pen.text(level, std ? 118.4 : 136.4, y + T.mid / 2, T.mid, colour, { align: std ? 'l' : 'r' });
  pen.end();
}

/** One rolling digit: value now showing, and how far (0..1) the next one has come in from above. */
function digit(f: Frame, now: string, next: string, turned: number, x: number, colour: string): void {
  if (turned > 0) {
    f.pen.text(next, x, 83.44 - 7 * (1 - turned), T.largest, colour, { align: 'm' });
  }
  f.pen.text(now, x, 83.44 + 7 * turned, T.largest, colour, { align: 'm' });
}

function readout(f: Frame, alt: number): void {
  const { pen, s, t } = f;
  const mda = s.raw('fmMdaRaw');
  const colour = has(mda) && alt < mda.value ? C.amber : C.green;
  const feet = Math.abs(clamp(alt, -1500, 50000));
  pen.fill(`${OUTLINE}Z`, C.black);

  const tens = feet % 100;
  const h = Math.floor(feet / 100) % 10;
  const k = Math.floor(feet / 1000) % 10;
  const m = Math.floor(feet / 10000) % 10;
  // the last 20 feet carry the hundreds over, and with them the digits before
  const turn = tens > 80 ? tens / 20 - 4 : 0;
  const turnK = h === 9 ? turn : 0;
  const turnM = k === 9 ? turnK : 0;
  const show = (v: number, always: boolean) => (v === 0 && !always ? '' : String(v));
  pen.clip(box(LEFT, 76.5, 13.3, 8.65));
  digit(f, show(m, false), show((m + 1) % 10, false), turnM, 120.3, colour);
  digit(f, show(k, m > 0), show((k + 1) % 10, m > 0 || k === 9), turnK, 124.95, colour);
  digit(f, String(h), String((h + 1) % 10), turn, 129.4 - 0.3, colour);
  pen.end();
  pen.clip(box(RIGHT + 0.2, 73.9, 8.7, 13.85));
  for (let v = Math.floor(tens / 20) * 20 - 40; v <= tens + 60; v += 20) {
    const y = 82.55 + ((tens - v) * 4.7) / 20;
    pen.text(String((v + 100) % 100).padStart(2, '0'), 135.4, y, T.smallest, colour, { align: 'm' });
  }
  pen.end();

  // altitude alert: pulses yellow on the way to the selected altitude, flashes amber on leaving it
  const alert = s.raw('a32nx_fwc_discrete_word_126_1');
  const near = alert.bitValueOr(27, false);
  const leaving = near && alert.bitValueOr(26, false);
  if (!leaving || t.beat()) {
    pen.line(OUTLINE, leaving ? C.amber : near && !t.beat() ? C.dimYellow : C.yellow);
  }
  if (alt < 0) {
    'NEG'.split('').forEach((c, i) => pen.text(c, 119.9, 77.9 + i * 5.25, T.mid, C.white, { align: 'm', rim: 0.3 }));
  }
}

function baro(f: Frame, alt: number): void {
  const { pen, s, t } = f;
  const eis = s.word('fcuEisDiscreteWord2');
  const std = eis.bitValueOr(28, false) || eis.isFailureWarning();
  const qnh = eis.bitValueOr(29, false);
  const climbing = s.num('fmgcFlightPhase') <= 3;
  const level = s.raw('fmTransLvlRaw');
  const above = s.raw('fmTransAltRaw');
  // STD kept below the transition level on the way down, or not set above the transition altitude on the way up
  const wrong = std
    ? !climbing && level.isNormalOperation() && level.value * 100 > alt
    : climbing && above.isNormalOperation() && above.value < alt;
  if (wrong && !t.beat()) {
    return;
  }
  if (std) {
    pen.line(box(124.8, 131.7, 13.1, 7.1), C.yellow).text('STD', 131.35, 137.5, T.mid, C.cyan, { align: 'm' });
    return;
  }
  const inches = s.word('fcuEisDiscreteWord1').bitValueOr(11, false);
  const value = inches ? s.word('fcuEisBaro').value.toFixed(2) : String(Math.round(s.word('fcuEisBaroHpa').value));
  if (!qnh) {
    pen.line(box(116.8, 132.4, 14.2, 7), C.white);
  }
  pen.text(qnh ? 'QNH' : 'QFE', 118.3, 138.1, T.mid, C.white);
  pen.text(value, 141.4, 138.1, T.mid, C.cyan, { align: 'm' });
}

function metric(f: Frame, alt: number): void {
  const { pen, s } = f;
  const { word, colour } = chosenTarget(f);
  if (!s.word('fcuDiscreteWord1').bitValueOr(20, false) || !has(word)) {
    return;
  }
  const metres = (feet: number) => String(Math.round((feet * 0.3048) / 10) * 10);
  const mda = s.raw('fmMdaRaw');
  pen.line(box(116.6, 140.3, 29.2, 7), C.yellow);
  pen.text(metres(alt), 135.6, 146, T.mid, has(mda) && alt < mda.value ? C.amber : C.green, { align: 'r' });
  pen.text('M', 142, 146, T.mid, C.cyan, { align: 'm' });
  pen.text(metres(word.value), 100.6, 37.7, T.smallest, colour, { align: 'r' }).text('M', 105.2, 37.7, T.smallest, C.cyan, { align: 'm' });
}

/** Distance from the computed descent profile: a magenta ring beside the scale, stopping at 500 ft. */
function profile(f: Frame, alt: number): void {
  const { pen, s } = f;
  if (s.on('verticalProfileLatched')) {
    pen.line(poly([119, 78.3, 116, 78.3, 116, 83.3, 119, 83.3]), C.magenta);
  }
  if (!s.on('linearDeviationActive')) {
    return;
  }
  const d = alt - s.num('targetAltitude');
  const y = REF + clamp(d, -500, 500) * MM;
  const x = 114.6;
  const r = 1.4;
  if (Math.abs(d) <= 500) {
    pen.line(`M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`, C.magenta, 0.6, 0.25);
    return;
  }
  // at the stop only the half towards the profile is left, with the distance in hundreds of feet
  pen.line(`M${x - r} ${y}a${r} ${r} 0 0 ${d > 0 ? 0 : 1} ${2 * r} 0Z`, C.magenta, 0.6, 0.25);
  if (Math.abs(d) > 540) {
    const text = String(Math.min(99, Math.round(Math.abs(d) / 100))).padStart(2, '0');
    pen.text(text, x, d > 0 ? y + 6.4 : y - 3, T.smallest, C.magenta, { align: 'm' });
  }
}
