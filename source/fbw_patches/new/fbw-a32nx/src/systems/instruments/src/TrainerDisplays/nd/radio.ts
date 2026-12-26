// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: ND radio aids: bearing pointers, their data in the lower corners, and the course displays of ROSE LS
// and ROSE VOR (FCOM DSC-31-45). Which signal drives what follows FlyByWire's RadioNeedle, RadioNavInfo, RoseLSPage and
// RoseVorPage; the picture is new.

import { EfisNdMode, MathUtils } from '@flybywiresim/fbw-sdk';

import { clamp } from '../glass';
import { C } from '../palette';
import { Pen, poly, ring } from '../pen';
import { turnTo } from './compass';
import { ARC_AREA, Frame, LINE, RIM, T, Unsourced, X } from './shared';

const enum Aid {
  Off,
  Adf,
  Vor,
}

/** R: tuned on the radio panel; M: tuned by hand in the MCDU; nothing: tuned by the computer. */
function tuning(f: Frame, bit: number): string {
  const { s } = f;
  const one = s.raw('fm.1.tuning_discrete_word');
  const two = s.raw('fm.2.tuning_discrete_word');
  if ((!s.on('fm.1.healthy_discrete') && !s.on('fm.2.healthy_discrete')) || (!one.isNormalOperation() && !two.isNormalOperation())) {
    return 'R';
  }
  return one.bitValueOr(bit, false) || two.bitValueOr(bit, false) ? 'M' : '';
}

function underlined(pen: Pen, text: string, x: number, y: number, size: number): void {
  if (text) {
    const w = Pen.width(text, size) / 2 + 1;
    pen.text(text, x, y, size, C.white, { align: 'm' }).line(poly([x - w, y + 4.5, x + w, y + 4.5]), C.white, 1.6);
  }
}

/** The bearing pointers around the compass. */
export function pointers(f: Frame): void {
  const { pen, s, t } = f;
  if (f.plan || !f.headingGood) {
    return;
  }
  const top = f.y - f.r;
  const foot = f.y + f.r;
  for (const n of [1, 2] as const) {
    const aid = s.num(`navaidMode${n}`);
    if (f.unsourced(n === 1 ? Unsourced.Receiver1Failed : Unsourced.Receiver2Failed)) {
      continue;
    }
    let d = '';
    let bearing = 0;
    let colour: string = C.white;
    if (aid === Aid.Vor && s.on(`nav${n}Available`)) {
      // the pointer swings round to a new bearing in about a second
      const wanted = s.num(`nav${n}RelativeBearing`);
      const last = swing.get(f.side * 10 + n) ?? wanted;
      bearing = last + turnTo(wanted, last) * Math.min(1, t.dt / 0.8);
      swing.set(f.side * 10 + n, bearing);
      colour = corrected(f, n) ? C.magenta : C.white;
      if (n === 1) {
        d = poly([X, top + 123, X, top + 51]) + poly([X, top, X, top + 27, X - 14, top + 51, X + 14, top + 51, X, top + 27]);
        d += poly([X, foot, X, foot - 27, X - 14, foot - 27, X, foot - 51, X + 14, foot - 27, X, foot - 27]) + poly([X, foot - 51, X, foot - 123]);
      } else {
        d = poly([X, top, X, top + 67, X - 14, top + 91, X - 7, top + 91, X - 7, top + 123]) + poly([X, top + 67, X + 14, top + 91, X + 7, top + 91, X + 7, top + 123]);
        d += poly([X, foot, X, foot - 67]) + poly([X - 7, foot - 123, X - 7, foot - 67, X + 7, foot - 67, X + 7, foot - 123]);
      }
    } else if (aid === Aid.Adf && s.num(`adf${n}SignalStrength`) > 0) {
      colour = C.green;
      bearing = s.num(`adf${n}Radial`);
      if (n === 1) {
        d = poly([X, top, X, top + 123]) + poly([X - 14, top + 51, X, top + 27, X + 14, top + 51]);
        d += poly([X, foot, X, foot - 123]) + poly([X - 14, foot - 27, X, foot - 51, X + 14, foot - 27]);
      } else {
        d = poly([X - 14, top + 123, X - 14, top + 91, X, top + 67, X + 14, top + 91, X + 14, top + 123]) + poly([X, top + 67, X, top]);
        d += poly([X, foot, X, foot - 89]) + poly([X - 14, foot - 123, X - 14, foot - 72, X, foot - 89, X + 14, foot - 72, X + 14, foot - 123]);
      }
    }
    if (d) {
      if (f.arc) {
        pen.clip(ARC_AREA);
      } else {
        pen.push();
      }
      pen.turn(bearing, X, f.y).line(d, colour, LINE.normal, RIM).end();
    }
  }
}

const swing = new Map<number, number>();

/** A pointer converted between magnetic and true reference turns magenta on the map displays. */
function corrected(f: Frame, n: 1 | 2): boolean {
  return f.s.on('trueRefActive') !== stationTrue(f, n) && f.mapped;
}

const stationTrue = (f: Frame, n: 1 | 2): boolean => {
  const lat = f.s.get<{ lat: number }>(`nav${n}Location`)?.lat ?? 0;
  return Math.abs(lat) > 75 && f.s.num(`nav${n}StationDeclination`) < Number.EPSILON;
};

/** Which aid each selector has called up, in the lower corners. */
export function stations(f: Frame): void {
  const { pen, s, t } = f;
  if (f.plan) {
    return;
  }
  for (const n of [1, 2] as const) {
    const aid = s.num(`navaidMode${n}`);
    if (aid !== Aid.Vor && aid !== Aid.Adf) {
      continue;
    }
    const x = n === 1 ? 38 : 664;
    const ix = n === 1 ? 24 : 744;
    const vor = aid === Aid.Vor;
    const colour = vor ? C.white : C.green;
    const failed = f.unsourced(n === 1 ? Unsourced.Receiver1Failed : Unsourced.Receiver2Failed);
    if (failed) {
      if (t.flash(`aid${n}`, true)) {
        pen.text(`${vor ? 'VOR' : 'ADF'}${n}`, x, 692, T.small, C.red);
        if (vor) {
          pen.text(`DME${n}`, x, 759, T.small, C.red);
        }
      }
      continue;
    }
    t.flash(`aid${n}`, false);
    const shapes = vor
      ? [poly([ix, 674, ix, 680, ix + 11, 696, ix - 11, 696, ix, 680]) + poly([ix, 696, ix, 720]), poly([ix, 674, ix, 680, ix + 11, 696, ix + 5.5, 696, ix + 5.5, 720]) + poly([ix, 680, ix - 11, 696, ix - 5.5, 696, ix - 5.5, 720])]
      : [poly([ix - 7, 687, ix, 679, ix + 7, 687]) + poly([ix, 679, ix, 720]), poly([ix - 6, 720, ix - 6, 697, ix, 690, ix + 6, 697, ix + 6, 720]) + poly([ix, 690, ix, 675])];
    const magenta = vor && corrected(f, n) && s.on(`nav${n}Available`);
    pen.line(shapes[n - 1], magenta ? C.magenta : colour, LINE.thin);
    pen.text(`${vor ? 'VOR' : 'ADF'}${n}`, x, 692, T.small, colour);
    if (magenta) {
      pen.text('CORR', n === 1 ? x + 62 : x - 48, 691, T.micro, C.magenta);
    } else if (vor && !f.mapped && s.on(`nav${n}Available`) && s.on('trueRefActive') !== stationTrue(f, n)) {
      pen.text(stationTrue(f, n) ? 'TRUE' : 'MAG', n === 1 ? x + 62 : x - 48, 691, T.micro, C.amber);
    }
    if (vor) {
      const ident = s.str(`nav${n}Ident`);
      const frequency = s.num(`nav${n}Frequency`);
      const dme = s.num(`nav${n}DmeDistance`);
      const received = ident !== '' && (s.on(`nav${n}Available`) || s.on(`nav${n}HasDme`) || dme > 0);
      // the identification takes a moment to be decoded; until then the frequency stands in
      if (t.since(`ident${n}${ident}`, received) > 2) {
        pen.text(ident, x, 722, T.small, C.white);
      } else if (frequency > 1) {
        const whole = String(Math.trunc(frequency));
        const fx = n === 2 ? x - 22 : x;
        pen.text(whole, fx, 722, T.small, C.white).text(`.${String(Math.round((frequency % 1) * 100)).padStart(2, '0')}`, fx + 43, 722, T.tiny, C.white);
      }
      const dx = n === 1 ? x - 14 : x;
      if (s.on(`nav${n}HasDme`) && dme > 0) {
        const text = dme >= 20 ? String(Math.round(dme)) : dme.toFixed(1);
        const [whole, tenth] = text.split('.');
        pen.text(whole, dx + (tenth ? 28 : 43), 757, T.small, C.green, { align: 'r' });
        if (tenth) {
          pen.text(`.${tenth}`, dx + 29, 757, T.tiny, C.green);
        }
      } else {
        pen.text('---', dx + 43, 757, T.small, C.green, { align: 'r' });
      }
      pen.text('NM', dx + 54, 757, T.tiny, C.cyan);
    } else {
      const heard = s.num(`adf${n}SignalStrength`) > 0;
      const frequency = s.num(`adf${n}ActiveFrequency`);
      pen.text(heard ? s.str(`adf${n}Ident`) : frequency > 0 ? String(Math.floor(frequency)) : '', x, 722, T.small, C.green);
    }
    underlined(pen, tuning(f, 10 + n + (vor ? 0 : 2)), n === 1 ? 142 : 628, 722, T.tiny);
  }
}

/** ROSE LS and ROSE VOR: data of the selected station, course pointer and deviation. */
export function courseDisplay(f: Frame): void {
  if (f.mode === EfisNdMode.ROSE_ILS) {
    landingSystem(f);
  } else if (f.mode === EfisNdMode.ROSE_VOR) {
    vor(f);
  }
}

function heading(f: Frame, title: string, frequency: number, valid: boolean, colour: string): void {
  const { pen } = f;
  pen.text(title, 640, 28, T.mid, C.white, { align: 'r' });
  if (valid) {
    pen.text(String(Math.trunc(frequency)), 705, 28, T.mid, colour, { align: 'r' });
    pen.text(`.${String(Math.round((frequency % 1) * 100)).padStart(2, '0')}`, 748, 28, T.tiny, colour, { align: 'r' });
  } else {
    pen.text('---.--', 748, 28, T.tiny, colour, { align: 'r' });
  }
}

function pointer(f: Frame, turn: number, colour: string, extra: () => void): void {
  const { pen } = f;
  const y = f.y;
  pen.push().turn(turn, X, y);
  pen.line(poly([X - 32, y - 128, X + 32, y - 128]) + poly([X, y - 250, X, y - 90]) + poly([X, y + 90, X, y + 250]), colour, LINE.thick, RIM);
  extra();
  pen.end();
}

const DOTS = [-148, -74, 74, 148];

function landingSystem(f: Frame): void {
  const { pen, s, t } = f;
  // each ND shows the other side's receiver: ILS 2 for the captain, ILS 1 for the first officer
  const n = f.side === 1 ? 2 : 1;
  const nav = `nav${n + 2}`;
  const frequency = s.num(`${nav}Frequency`);
  const tuned = frequency >= 108 && frequency <= 112;
  const course = s.num(`${nav}Obs`);
  heading(f, `ILS${n}`, frequency, tuned, C.magenta);
  pen.text('CRS', 692, 58, T.mid, C.white, { align: 'r' });
  if (tuned) {
    pen.text(String(Math.round(course) % 360 || 360).padStart(3, '0'), 745, 58, T.mid, C.magenta, { align: 'r' });
    pen.text(s.str(`${nav}Ident`), 748, 88, T.mid, C.magenta, { align: 'r' });
    underlined(pen, tuning(f, 14 + n), 665, 87, T.tiny);
  } else {
    pen.text('---', 745, 58, T.mid, C.magenta, { align: 'r' });
  }
  pen.text('°', 751, 58, T.mid, C.cyan);

  const back = s.on('fm.1.backbeam');
  const failed = f.unsourced(Unsourced.LocFailed);
  const height = s.raw('RA').value;
  const radio = s.raw('RA').isNormalOperation();
  if (t.flash('LOC', failed)) {
    pen.text('LOC', X, 330, T.flag, C.red, { align: 'm', rim: 2 });
  }
  if (f.headingGood) {
    const valid = s.on('localizerValid') && !failed;
    const dots = (back ? -1 : 1) * (MathUtils.correctMsfsLocaliserError(s.num(`${nav}RadialError`)) / 0.8);
    // a quarter of a dot off, above 15 ft: bar and scale flash
    const off = valid && radio && height > 15 && height < 1000 && Math.abs(dots) > 0.25;
    const steady = !off || t.beat();
    pointer(f, turnTo(course, f.heading), C.magenta, () => {
      if (steady) {
        pen.line(DOTS.map((d) => ring(X + d, f.y, 5)).join(''), C.white, LINE.normal);
        if (valid) {
          const x = X + clamp(dots, -2, 2) * 74;
          pen.line(poly([x, f.y - 80, x, f.y + 80]), C.magenta, LINE.thick, RIM);
        }
      }
      if (back) {
        pen.text('B/C', X - 182, f.y + 32, T.small, C.magenta);
      }
    });
  }
  if (back) {
    return;
  }
  const lost = f.unsourced(Unsourced.GlideFailed);
  if (t.flash('GS', lost)) {
    ['G', '/', 'S'].forEach((c, i) => pen.text(c, 750, 336 + i * 26, T.mid, C.red, { align: 'm' }));
  }
  const glide = s.on('glideSlopeValid') && !lost;
  const dots = s.num('glideSlopeDeviation') / 0.4;
  const steady = !(glide && radio && height > 100 && Math.abs(dots) > 1) || t.beat();
  if (!lost) {
    pen.line(poly([738, f.y, 762, f.y]), C.yellow, 5);
  }
  if (steady) {
    pen.line([-128, -64, 64, 128].map((d) => ring(750, f.y + d, 4)).join(''), C.white, LINE.normal);
    if (glide) {
      const y = f.y + clamp(dots, -2, 2) * 64;
      // beyond the scale only the outer half of the symbol is left
      const up = poly([740, y, 750, y - 16, 760, y]);
      const down = poly([740, y, 750, y + 16, 760, y]);
      pen.line((dots <= 2 ? up : '') + (dots >= -2 ? down : ''), C.magenta, LINE.normal);
    }
  }
}

function vor(f: Frame): void {
  const { pen, s, t } = f;
  const n = f.side;
  const nav = `nav${n}`;
  const frequency = s.num(`${nav}Frequency`);
  const tuned = frequency > 0;
  const course = s.num(`${nav}Obs`);
  const known = course >= 0 && tuned;
  heading(f, `VOR${n}`, frequency, tuned, C.white);
  if (f.unsourced(Unsourced.CourseFailed)) {
    pen.text('CRSXXX', 748, 58, T.mid, C.red, { align: 'r' });
  } else {
    pen.text('CRS', 692, 58, T.mid, known ? C.white : C.cyan, { align: 'r' });
    pen.text(known ? String(Math.round(course) % 360 || 360).padStart(3, '0') : '---', 745, 58, T.mid, C.cyan, { align: 'r' });
    pen.text('°', 751, 58, T.mid, C.cyan);
  }
  if (tuned) {
    pen.text(s.str(`${nav}Ident`), 748, 88, T.mid, C.white, { align: 'r' });
    underlined(pen, tuning(f, 10 + n), 665, 87, T.tiny);
  }
  const failed = f.unsourced(Unsourced.VorFailed);
  if (t.flash('VOR', failed)) {
    pen.text('VOR', X, 440, T.flag, C.red, { align: 'm', rim: 2 });
  }
  if (!f.headingGood) {
    return;
  }
  pen.push().turn(known ? turnTo(course, f.heading) : 0, X, f.y).line(DOTS.map((d) => ring(X + d, f.y, 5)).join(''), C.white, LINE.normal).end();
  if (!known || f.unsourced(Unsourced.CourseFailed)) {
    return;
  }
  pointer(f, turnTo(course, f.heading), C.cyan, () => {
    if (!s.on(`${nav}Available`) || failed) {
      return;
    }
    const error = MathUtils.normalise180(s.num(`${nav}RadialError`));
    const from = Math.abs(error) > 90;
    // flying from the station the bar still shows the side the course lies on
    const off = from ? Math.sign(error) * (180 - Math.abs(error)) : error;
    const x = X + clamp(off, -10, 10) * 14.8;
    const a = f.y - 80;
    const b = f.y + 80;
    pen.line(poly([x, a, x, b]) + (from ? poly([x - 12, b - 18, x, b, x + 12, b - 18]) : poly([x - 12, a + 18, x, a, x + 12, a + 18])), C.cyan, LINE.thick, RIM);
  });
}
