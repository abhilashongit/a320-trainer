// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD flight mode annunciator (FCOM DSC-22_30-100). Which signal gives which text follows FlyByWire's
// FMA.tsx; the picture is new. Where the two disagree on a wording, FCOM is followed.

import { C } from '../palette';
import { box, Pen, poly } from '../pen';
import { Frame, T, Unsourced } from './shared';

const Y = [6.9, 14.1, 21.3];
/** Middles of the five columns, and the lines between them. */
const COL = { a: 16.6, b: 49.7, c: 84.4, d: 118.1, e: 145.9 };
const LINE = [33.12, 66.24, 102.52, 133.72];
/** A new mode is boxed for 10 s, a mode the aircraft fell back to for 15. */
const NEW = 10;
const REVERSION = 15;

interface Words {
  text: string;
  colour: string;
}

/** Several colours in one line, centred as one. */
function row(f: Frame, parts: Words[], x: number, y: number, size: number): void {
  const all = parts.map((p) => p.text).join('');
  const cell = Pen.width('00', size) - Pen.width('0', size);
  let left = x - Pen.width(all, size) / 2;
  for (const p of parts) {
    // blanks keep their cells
    const lead = p.text.length - p.text.trimStart().length;
    f.pen.text(p.text.trim(), left + lead * cell, y, size, p.colour);
    left += p.text.length * cell;
  }
}

/** A white box around whatever is new in a cell. */
function newBox(f: Frame, id: string, text: string, frame: string, seconds = NEW): void {
  const age = f.t.changed(`fma${id}`, text);
  if (text && age < seconds) {
    f.pen.line(frame, C.white);
  }
}

export function fma(f: Frame): void {
  const { pen, s } = f;
  const word2 = s.word('fmgcDiscreteWord2');
  const word1 = s.word('fmgcDiscreteWord1');
  const word4 = s.word('fmgcDiscreteWord4');
  const rollOut = word2.bitValueOr(26, false);
  const flare = word1.bitValueOr(25, false) || word2.bitValueOr(25, false);
  const land = word4.bitValueOr(14, false) && !flare && !rollOut;
  const final = word2.bitValueOr(12, false) && word1.bitValueOr(23, false);
  const common = rollOut ? 'ROLL OUT' : flare ? 'FLARE' : land ? 'LAND' : final ? 'FINAL APP' : '';

  const special = message(f);
  const thrust = thirdLine(f);
  const presel = !special && !thrust ? preselection(f) : null;
  const full = [0.35, 21.2];
  const short = [0.35, 15.9];
  const span = (i: number, [a, b]: number[]) => poly([LINE[i], a, LINE[i], b]);
  let lines = span(2, full) + span(3, full);
  lines += span(0, presel && !f.unusual ? short : full);
  if (f.unusual || !common) {
    lines += span(1, special ? short : full);
  }
  pen.line(lines, C.grey, 0.5);

  autothrust(f, thrust);
  if (!f.unusual) {
    if (common) {
      pen.text(common, 67.8, Y[0], T.mid, C.green, { align: 'm' });
      newBox(f, 'BC1', common, box(49.6, 1.4, 36.4, 6.7));
      f.t.changed('fmaB1', '');
      f.t.changed('fmaC1', '');
    } else {
      f.t.changed('fmaBC1', '');
      vertical(f);
      lateral(f);
    }
    armed(f);
    capability(f);
    minimum(f);
    if (presel) {
      pen.text(presel, 44.5, Y[2], T.mid, C.cyan, { align: 'm' });
    }
  }
  if (special) {
    const { text, colour, flashes } = special;
    if (!flashes || f.t.flash(`fma${text}`, true)) {
      pen.text(text, 67.8, Y[2], Math.min(T.mid, 66 / Pen.width(text, 1)), colour, { align: 'm' });
    }
  }
  engagement(f);
}

function autothrust(f: Frame, third: Words & { flashes?: boolean } | null): void {
  const { pen, s, t } = f;
  const ats = s.word('fcuAtsDiscreteWord');
  const fma = s.word('fcuAtsFmaDiscreteWord');
  const engaged = ats.bitValueOr(13, false);
  const active = ats.bitValueOr(14, false);
  const bit = (n: number) => fma.bitValueOr(n, false);
  const brake = s.num('autoBrakeMode');
  const braking = s.on('autoBrakeActive');

  // manual thrust: two lines in a box of their own
  const manual: [string, string][] = [];
  if (bit(11)) {
    manual.push(['TOGA', C.white]);
  } else if (f.unsourced(Unsourced.GoAroundSoft)) {
    manual.push(['GA SOFT', C.white]);
  } else if (bit(13)) {
    const temp = Math.round(s.num('flexTemp'));
    manual.push(['FLX ', C.white], [temp >= 0 ? `+${temp}` : String(temp), C.cyan]);
  } else if (bit(29)) {
    manual.push(['DTO', C.white]);
  } else if (bit(12) && engaged && !active) {
    manual.push(['MCT', C.white]);
  } else if (bit(15) && engaged && !active) {
    manual.push(['THR', C.amber]);
  }

  if (manual.length) {
    const wide = Math.max(16.4, Pen.width(manual.map((m) => m[0]).join(''), T.mid) + 3);
    pen.line(box(COL.a - wide / 2, 1.2, wide, 14.1), manual[0][1] === C.amber ? C.amber : C.white);
    pen.text('MAN', COL.a, Y[0], T.mid, C.white, { align: 'm' });
    row(f, manual.map(([text, colour]) => ({ text, colour: colour === C.amber ? C.white : colour })), COL.a, Y[1] - 0.3, T.mid);
    t.changed('fmaA1', '');
  } else {
    const alarm = bit(17) ? 'A.FLOOR' : bit(18) ? 'TOGA LK' : '';
    const mode = alarm || (bit(19) ? 'SPEED' : bit(20) ? 'MACH' : bit(12) && engaged && active ? 'THR MCT' : bit(14) ? 'THR CLB' : bit(15) && engaged && active ? 'THR LVR' : bit(16) ? 'THR IDLE' : braking ? ['', 'BRK LO', 'BRK MED', 'BRK MAX'][brake] ?? '' : '');
    pen.text(mode, COL.a, Y[0], mode.length > 7 ? T.smaller : T.mid, C.green, { align: 'm' });
    if (alarm) {
      if (t.beat()) {
        pen.line(box(1.4, 1.4, 30.4, 6.7), C.amber);
      }
      t.changed('fmaA1', '');
    } else {
      newBox(f, 'A1', mode, box(2, 1.4, 29.2, 6.7));
    }
    // an armed autobrake waits in blue under the thrust mode
    if (!braking && (brake === 1 || brake === 2)) {
      pen.text(brake === 1 ? 'BRK LO' : 'BRK MED', COL.a, Y[1], T.smaller, C.cyan, { align: 'm' });
    }
  }
  if (third && (!third.flashes || t.beat())) {
    pen.text(third.text, COL.a, Y[2], third.text === 'BRK MAX' ? T.smaller : Math.min(T.mid, 30 / Pen.width(third.text, 1)), third.colour, { align: 'm' });
  }
}

function thirdLine(f: Frame): (Words & { flashes?: boolean }) | null {
  const { s } = f;
  const fma = s.word('fcuAtsFmaDiscreteWord');
  if (s.word('ecu1MaintenanceWord6').bitValueOr(12, false) || s.word('ecu2MaintenanceWord6').bitValueOr(12, false)) {
    return { text: 'THR LK', colour: C.amber, flashes: true };
  }
  if (fma.bitValueOr(22, false)) {
    return { text: 'LVR CLB', colour: C.white, flashes: true };
  }
  if (fma.bitValueOr(23, false)) {
    return { text: 'LVR MCT', colour: C.white, flashes: true };
  }
  if (fma.bitValueOr(21, false)) {
    return { text: 'LVR ASYM', colour: C.amber };
  }
  if (s.num('autoBrakeMode') === 3 && !s.on('autoBrakeActive')) {
    return { text: 'BRK MAX', colour: C.cyan };
  }
  return null;
}

function preselection(f: Frame): string | null {
  const speed = f.s.word('preselSpeed');
  const mach = f.s.word('preselMach');
  if (speed.isNormalOperation()) {
    return `SPEED SEL:${Math.round(speed.value)}`;
  }
  return mach.isNormalOperation() ? `MACH SEL:${mach.value.toFixed(2).replace(/^0/, '')}` : null;
}

function vertical(f: Frame): void {
  const { pen, s, t } = f;
  const w1 = s.word('fmgcDiscreteWord1');
  const w7 = s.word('fmgcDiscreteWord7');
  const bit = (n: number) => w1.bitValueOr(n, false);
  const [climb, descend, open] = [bit(11), bit(12), bit(14)];
  const [track, capture, alt, cruise] = [bit(20), bit(21), bit(19), bit(26)];
  const constraint = s.word('fmgcFmAltitudeConstraint').isNormalOperation();
  const tcas = w7.bitValueOr(13, false);

  let mode = '';
  let value: string | null = null;
  if (bit(22) && (track || capture)) {
    mode = track ? 'G/S' : 'G/S*';
  } else if (bit(24) && (descend || climb)) {
    mode = descend ? 'EXP DES' : 'EXP CLB';
  } else if (bit(15) || bit(16)) {
    mode = 'SRS';
  } else if (tcas) {
    mode = 'TCAS';
  } else if (bit(23)) {
    mode = 'FINAL';
  } else if (descend) {
    mode = open ? 'OP DES' : 'DES';
  } else if (climb) {
    mode = open ? 'OP CLB' : 'CLB';
  } else if (cruise && (!alt || !constraint)) {
    mode = 'ALT CRZ';
  } else if (alt && (track || capture) && !cruise) {
    mode = `ALT${constraint ? ' CST' : ''}${track ? '' : '*'}`;
  } else if (bit(18)) {
    mode = 'FPA';
    const fpa = s.word('fcuSelectedFpa');
    const v = Math.round(fpa.value * 10) / 10;
    value = fpa.isNoComputedData() || fpa.isFailureWarning() ? '-----' : `${v > 0 ? '+' : v === 0 ? ' ' : ''}${v.toFixed(1)}°`;
  } else if (bit(17)) {
    mode = 'V/S';
    const vs = s.word('fcuSelectedVerticalSpeed');
    const v = Math.round(vs.value);
    value = vs.isNoComputedData() || vs.isFailureWarning() ? '-----' : `${v > 0 ? '+' : ''}${v}`.padStart(5);
  }

  // the target speed cannot be held: an amber box and a pulsing value until it can
  const giving = s.word('fmgcDiscreteWord4').bitValueOr(29, false) && mode !== '';
  const reverted = s.word('fmgcDiscreteWord3').bitValueOr(18, false);
  const tall = tcas && w7.bitValueOr(18, false);
  const frame = box(34.9, 1.4, 29.6, tall ? 14 : 6.7);
  if (value === null) {
    pen.text(mode, COL.b, Y[0], mode.length > 7 ? T.smaller : T.mid, C.green, { align: 'm' });
  } else {
    row(f, [{ text: mode, colour: C.green }, { text: value, colour: giving && !t.beat() ? C.dimCyan : C.cyan }], COL.b, Y[0], T.smaller);
  }
  const back = t.since('fmaRev', reverted);
  if (giving) {
    if (t.beat()) {
      pen.line(frame, C.amber);
    }
    t.changed('fmaB1', mode);
  } else if (back >= 0 && back < REVERSION) {
    pen.line(frame, C.white);
    t.changed('fmaB1', mode);
  } else {
    newBox(f, 'B1', mode, frame);
  }
}

function lateral(f: Frame): void {
  const { pen, s } = f;
  const w2 = s.word('fmgcDiscreteWord2');
  const w3 = s.word('fmgcDiscreteWord3');
  const bit = (n: number) => w2.bitValueOr(n, false);
  const back = w3.bitValueOr(19, false) ? ' B/C' : '';
  let mode = '';
  if (bit(15)) {
    mode = 'GA TRK';
  } else if (bit(13)) {
    mode = `LOC${back}*`;
  } else if (bit(16)) {
    mode = 'HDG';
  } else if (bit(11) && bit(20)) {
    mode = 'RWY';
  } else if (bit(11) && bit(23)) {
    mode = 'RWY TRK';
  } else if (bit(17)) {
    mode = 'TRK';
  } else if (bit(14)) {
    mode = `LOC${back}`;
  } else if (bit(12)) {
    mode = w3.bitValueOr(23, false) ? 'APP NAV' : 'NAV';
  }
  pen.text(mode, COL.c, Y[0], mode.length > 7 ? T.smaller : T.mid, C.green, { align: 'm' });
  newBox(f, 'C1', mode, box(68.4, 1.4, 32, 6.7));
}

function armed(f: Frame): void {
  const { pen, s } = f;
  const w1 = s.word('fmgcDiscreteWord1');
  const w3 = s.word('fmgcDiscreteWord3');
  const bit = (n: number) => w3.bitValueOr(n, false);
  const first: Words | null = bit(24)
    ? { text: 'CLB', colour: C.cyan }
    : bit(12)
      ? { text: 'ALT', colour: s.word('fmgcFmAltitudeConstraint').isNormalOperation() ? C.magenta : C.cyan }
      : bit(25)
        ? { text: 'DES', colour: C.cyan }
        : null;
  const second = bit(22) ? 'G/S' : bit(23) ? 'FINAL' : '';
  if (first) {
    pen.text(first.text, first.text === 'CLB' && !second ? COL.b : 41, Y[1], T.smaller, first.colour, { align: 'm' });
  }
  pen.text(second, 56.6, Y[1], T.smaller, C.cyan, { align: 'm' });

  const lateralArmed = bit(16) ? (bit(19) ? 'LOC B/C' : 'LOC') : bit(14) ? (bit(23) || w1.bitValueOr(23, false) ? 'APP NAV' : 'NAV') : '';
  pen.text(lateralArmed, COL.c, Y[1], T.smaller, C.cyan, { align: 'm' });
}

function capability(f: Frame): void {
  const { pen, s } = f;
  const w3 = s.word('fmgcDiscreteWord3');
  const w4 = s.word('fmgcDiscreteWord4');
  const [first, second] = w4.bitValueOr(23, false)
    ? ['CAT 2', '']
    : w4.bitValueOr(24, false)
      ? ['CAT 3', 'SINGLE']
      : w4.bitValueOr(25, false)
        ? ['CAT 3', 'DUAL']
        : w3.bitValueOr(20, false) || w4.bitValueOr(14, false)
          ? ['CAT 1', '']
          : ['', ''];
  pen.text(first, COL.d, Y[0], T.mid, C.white, { align: 'm' }).text(second, COL.d, Y[1], T.mid, C.white, { align: 'm' });
  newBox(f, 'D1', first + second, box(104.2, 1.4, 27.8, second ? 14 : 6.7));
}

function minimum(f: Frame): void {
  const { pen, s } = f;
  const dh = s.raw('fmDhRaw');
  const mda = s.raw('fmMdaRaw');
  const good = (w: typeof dh) => !w.isNoComputedData() && !w.isFailureWarning();
  if (s.raw('fmEisDiscreteWord2Raw').bitValueOr(29, false)) {
    pen.text('NO DH', COL.d, Y[2], T.mid, C.white, { align: 'm' });
  } else if (good(dh) || good(mda)) {
    const [name, value] = good(dh) ? ['RADIO', dh.value] : ['BARO', mda.value];
    pen.text(name, 104, Y[2], T.smallest, C.white).text(String(Math.round(value)), 132.4, Y[2], T.smallest, C.cyan, { align: 'r' });
  }
}

function engagement(f: Frame): void {
  const { pen, s } = f;
  const one = s.word('fmgc1DiscreteWord4');
  const two = s.word('fmgc2DiscreteWord4');
  const fcu = s.word('fcuDiscreteWord2');
  const ap1 = one.bitValueOr(12, false);
  const ap2 = two.bitValueOr(12, false);
  const fd1 = one.bitValueOr(13, false);
  const fd2 = two.bitValueOr(13, false);
  const leftOff = fcu.bitValueOr(26, false);
  const rightOff = fcu.bitValueOr(27, false);

  const ap = ap1 && ap2 ? 'AP1+2' : ap1 ? 'AP1' : ap2 ? 'AP2' : '';
  pen.text(ap, COL.e, Y[0], T.mid, C.white, { align: 'm' });
  newBox(f, 'E1', ap, box(135, 1.4, 21.8, 6.7));

  let fd = '';
  if (ap1 || ap2 || fd1 || fd2) {
    // each side shows its own flight director, or the other one when its own has failed
    const left = leftOff ? '-' : fd1 ? '1' : fd2 ? '2' : '-';
    const right = rightOff ? '-' : fd2 ? '2' : fd1 ? '1' : '-';
    fd = `${left}FD${right}`;
  }
  pen.text(fd, COL.e, Y[1], T.mid, C.white, { align: 'm', tight: 0.94 });
  newBox(f, 'E2', fd, box(135, 8.6, 21.8, 6.7));

  const ats = s.word('fcuAtsDiscreteWord');
  const engaged = ats.bitValueOr(13, false);
  const active = ats.bitValueOr(14, false);
  if (engaged) {
    pen.text('A/THR', COL.e, Y[2], active ? T.mid : T.smaller, active ? C.white : C.cyan, { align: 'm' });
  }
  newBox(f, 'E3', engaged ? (active ? 'active' : 'armed') : '', box(135, 15.9, 21.8, 6.6));
}

/** The message across the middle of the third line. */
function message(f: Frame): (Words & { flashes?: boolean }) | null {
  const { s } = f;
  const law = s.word('fcdcDiscreteWord1');
  const w7 = s.word('fmgcDiscreteWord7');
  const phase = s.num('fwcFlightPhase');
  const flying = phase >= 2 && phase <= 9 && phase !== 4 && phase !== 5;
  if (!law.isFailureWarning() && flying) {
    if (![11, 12, 13, 15].some((n) => law.bitValue(n))) {
      return { text: 'MAN PITCH TRIM ONLY', colour: C.red, flashes: true };
    }
    if (law.bitValue(15)) {
      return { text: 'USE MAN PITCH TRIM', colour: C.amber, flashes: true };
    }
  }
  if (!f.unusual) {
    if (w7.bitValueOr(12, false)) {
      return { text: 'TCAS', colour: C.cyan };
    }
    if (w7.bitValueOr(24, false)) {
      return { text: 'TCAS RA INHIBITED', colour: C.white };
    }
    if (w7.bitValueOr(25, false)) {
      return { text: 'TRK FPA DESELECTED', colour: C.white };
    }
  }
  if (s.on('tdReached')) {
    return { text: 'T/D REACHED', colour: C.white };
  }
  if (s.on('checkSpeedMode') && !f.unusual) {
    return { text: 'CHECK SPEED MODE', colour: C.white };
  }
  return s.on('setHoldSpeed') ? { text: 'SET HOLD SPEED', colour: C.white } : null;
}
