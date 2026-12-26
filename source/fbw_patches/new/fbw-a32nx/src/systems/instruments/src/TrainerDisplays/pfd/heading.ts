// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD heading scale (FCOM DSC-31-40 "Heading"). Which signal drives what follows FlyByWire's
// HeadingIndicator.tsx; the picture is new.

import { has } from '../glass';
import { C } from '../palette';
import { box, poly } from '../pen';
import { Frame, T, turnTo } from './shared';

const L = 32.14;
const R = 105.67;
const X = 68.906;
const TOP = 145.34;
/** Millimetres to a degree, and degrees shown to each side. */
const MM = 1.511;
const RANGE = 24;

export function heading(f: Frame): void {
  const { pen, s, t } = f;
  const hdg = s.word('heading');
  pen.fill(box(L, TOP, R - L, 13.4), C.tape);
  if (!hdg.isNormalOperation()) {
    pen.line(poly([L, 158.6, L, TOP, R, TOP, R, 158.6]), C.red);
    if (t.flash('HDG', true)) {
      pen.text('HDG', X, 153.4, T.largest, C.red, { align: 'm' });
    }
    t.flash('CHECKHDG', false);
    return;
  }
  t.flash('HDG', false);
  const now = hdg.value;
  const at = (h: number) => X + turnTo(h, now) * MM;

  pen.clip(box(L, TOP - 1, R - L, 15));
  let ticks = '';
  for (let h = Math.ceil((now - 27) / 5) * 5; h <= now + 27; h += 5) {
    const x = X + (h - now) * MM;
    ticks += poly([x, TOP, x, TOP + (h % 10 === 0 ? 3.9 : 1.9)]);
    if (h % 10 === 0) {
      const tens = ((h / 10) % 36 + 36) % 36;
      // the thirties stand out: 0, 3, 6 ... in larger figures
      const big = tens % 3 === 0;
      pen.text(String(tens), x, TOP + 9.3, big ? T.mid : T.smallest, C.white, { align: 'm' });
    }
  }
  pen.line(ticks, C.white);
  pen.end();
  pen.line(poly([L, 158.6, L, TOP, R, TOP, R, 158.6]), C.white);

  const trk = s.word('fcuDiscreteWord1').bitValueOr(25, false);
  const selected = s.word(trk ? 'fcuSelectedTrack' : 'fcuSelectedHeading');
  if (has(selected)) {
    const d = turnTo(selected.value, now);
    const x = X + d * MM;
    if (Math.abs(d) < RANGE) {
      pen.line(poly([x, TOP - 0.2, x + 2.9, TOP - 5.7, x - 2.9, TOP - 5.7], true), C.cyan, 0.6, 0.25);
    } else {
      const text = String(Math.round(selected.value) % 360 || 360).padStart(3, '0');
      pen.text(text, d > 0 ? R : L, TOP - 1.1, T.smallest, C.cyan, { align: d > 0 ? 'r' : 'l' });
    }
  }

  // landing system course: a dagger on the scale, or its figures in a box at the side it lies on
  const ls = lsSelected(f);
  const course = s.num('ilsCourse');
  if (ls && course >= 0 && s.get('ilsCourse') !== undefined && !f.unusual) {
    const d = turnTo(course, now);
    if (Math.abs(d) <= RANGE) {
      const x = at(course);
      pen.line(poly([x - 1.9, 152.9, x + 1.9, 152.9]) + poly([x, 146.3, x, 155.8]), C.magenta, 0.75, 0.3);
    } else {
      const x = d > 0 ? 100.6 : 26.1;
      const text = String(Math.round(course)).padStart(3, '0');
      pen.fill(box(x, 149.7, 12.3, 6.5), C.black).line(box(x, 149.7, 12.3, 6.5), C.white);
      pen.text(text, x + 6.15, 155.2, T.mid, C.magenta, { align: 'm' });
    }
  }

  pen.fill(box(X - 0.75, 139.2, 1.5, 8.1), C.yellow);

  const track = s.word('track');
  if (track.isNormalOperation() && Math.abs(turnTo(track.value, now)) < RANGE) {
    const x = at(track.value);
    pen.line(poly([x, 145.7, x + 1.3, 147.5, x, 149.3, x - 1.3, 147.5], true), C.green, 0.7, 0.3);
  }

  if (s.on('trueRefActive')) {
    // steady; flashes for 10 s when the slats come out with the true reference still in use
    if (t.flash('TRU', s.num('slatPosLeft') > 0.4, 10) || !(s.num('slatPosLeft') > 0.4)) {
      pen.fill(box(X - 6.5, 134.2, 13, 4.9), C.black).line(box(X - 6.5, 134.2, 13, 4.9), C.cyan);
      pen.text('TRU', X, 138.4, T.smallest, C.cyan, { align: 'm' });
    }
  }
  if (t.flash('CHECKHDG', f.checkHeading)) {
    pen.text('CHECK HDG', X, 143.9, T.small, C.amber, { align: 'm', rim: 0.4 });
  }
}

export const lsSelected = (f: Frame): boolean => {
  const eis = f.s.word('fcuEisDiscreteWord2');
  return eis.bitValueOr(22, false) || eis.isFailureWarning();
};
