// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: PFD deviation scales, landing system data and marker beacons (FCOM DSC-31-40 "Trajectory
// deviation"). Which signal drives what follows FlyByWire's LandingSystemIndicator.tsx; the picture is new.

import { MathUtils } from '@flybywiresim/fbw-sdk';

import { C } from '../palette';
import { box, poly, ring } from '../pen';
import { lsSelected } from './heading';
import { Frame, REF, T, Unsourced } from './shared';

const X = 68.906;
const LOC_Y = 130.5;
const GS_X = 109.7;
/** One dot of either scale. */
const DOT = 15.11;

export function deviations(f: Frame): void {
  const { pen, s, t } = f;
  if (f.unusual) {
    return;
  }
  const ls = lsSelected(f);
  if (ls) {
    data(f);
    localizer(f);
    glideslope(f);
    marker(f);
    pen.text('ILS', 100, 122.6, T.smaller, C.magenta);
  } else {
    linear(f);
  }
  const word3 = s.word('fmgcDiscreteWord3');
  const armed = word3.bitValueOr(20, false) || word3.bitValueOr(22, false);
  if (!ls && armed && t.beat()) {
    pen.text('LS', 101.6, 135.4, T.large, C.amber);
  }
}

function data(f: Frame): void {
  const { pen, s } = f;
  const ident = s.str('navIdent');
  const freq = s.num('navFreq');
  if (s.on('hasLoc') && ident) {
    pen.text(ident, 1.4, 145.1, T.large, C.magenta);
  }
  if (f.unsourced(Unsourced.LandingSystemFailed)) {
    pen.text(`ILS${f.side}`, 1.4, 151.2, T.large, C.red);
  } else if (freq >= 108 && freq <= 112) {
    const whole = String(Math.trunc(freq));
    pen.text(whole, 1.4, 151.2, T.large, C.magenta);
    pen.text(`.${String(Math.round((freq - Math.trunc(freq)) * 100)).padStart(2, '0')}`, 13.4, 151.2, T.smallest, C.magenta);
  }
  if (f.unsourced(Unsourced.DmeFailed)) {
    // steady, unlike the other flags
    pen.text(`DME${f.side}`, 1.4, 157.3, T.large, C.red);
  } else if (s.on('hasDme') && s.raw('fm1NavDiscrete').isNormalOperation()) {
    const d = MathUtils.round(s.num('dme'), 0.1);
    const whole = d < 20 ? String(Math.trunc(d)) : String(Math.round(d));
    pen.text(whole, 1.4, 157.3, T.large, C.magenta);
    if (d < 20) {
      pen.text(`.${Math.round((d - Math.trunc(d)) * 10) % 10}`, 1.4 + whole.length * 4.1 - 0.6, 157.3, T.smallest, C.magenta);
    }
    pen.text('NM', 17.4, 157.3, T.smallest, C.cyan);
  }
}

const HALF = { x: 3.78, y: 2.52 };

function localizer(f: Frame): void {
  const { pen, s, t } = f;
  const back = s.on('fm1Backbeam');
  if (back) {
    pen.text('B/C', 38.4, 126.5, T.smaller, C.magenta);
  }
  const failed = f.unsourced(Unsourced.LocReceiverFailed);
  const valid = s.on('hasLoc') && !failed;
  let dots = 0;
  if (valid) {
    dots = ((back ? -1 : 1) * t.lag('loc', MathUtils.correctMsfsLocaliserError(s.num('navRadialError')), 1.5)) / 0.8;
  } else {
    t.forget('loc');
  }
  // excessive deviation: a quarter of a dot for 2 s between 1000 and 15 ft in a CAT 2 or 3 approach
  const word2 = s.word('fmgcDiscreteWord2');
  const word4 = s.word('fmgcDiscreteWord4');
  const cat23 = word4.bitValueOr(23, false) || word4.bitValueOr(24, false) || word4.bitValueOr(25, false);
  const engaged = word2.bitValueOr(13, false) || word2.bitValueOr(14, false) || word4.bitValueOr(14, false) || word2.bitValueOr(25, false);
  const height = f.height;
  const off = t.since('locOff', valid && Math.abs(dots) > 0.25 && height < 1000 && height > 15 && cat23 && engaged) >= 2;
  const beyond = t.since('locMax', valid && Math.abs(dots) > 2) >= 2;
  if (t.flash('LOC', failed)) {
    pen.text('LOC', X, 127, T.smaller, C.red, { align: 'm' });
  }
  if (!off || t.beat()) {
    pen.line([-2, -1, 1, 2].map((d) => ring(X + d * DOT, LOC_Y, 1)).join(''), C.white);
    if (valid) {
      if (dots > 2) {
        if (!beyond || t.beat()) {
          pen.line(poly([X + 2 * DOT, LOC_Y - HALF.y, X + 2 * DOT + HALF.x, LOC_Y, X + 2 * DOT, LOC_Y + HALF.y]), C.magenta, 0.65);
        }
      } else if (dots < -2) {
        if (!beyond || t.beat()) {
          pen.line(poly([X - 2 * DOT, LOC_Y - HALF.y, X - 2 * DOT - HALF.x, LOC_Y, X - 2 * DOT, LOC_Y + HALF.y]), C.magenta, 0.65);
        }
      } else {
        const x = X + dots * DOT;
        pen.line(poly([x - HALF.x, LOC_Y, x, LOC_Y - HALF.y, x + HALF.x, LOC_Y, x, LOC_Y + HALF.y], true), C.magenta, 0.65);
      }
    }
  }
  pen.fill(box(X - 0.75, LOC_Y - 3.2, 1.5, 6.4), C.yellow);
}

function glideslope(f: Frame): void {
  const { pen, s, t } = f;
  const failed = f.unsourced(Unsourced.GlideReceiverFailed);
  if (!s.on('fm1Backbeam')) {
    const valid = s.on('hasGlideslope') && !failed;
    let dots = 0;
    if (valid) {
      dots = t.lag('gs', s.num('glideSlopeError'), 1.5) / 0.4;
    } else {
      t.forget('gs');
    }
    // excessive deviation: one dot for 2 s above 100 ft. The scale keeps still on the ground.
    const off = t.since('gsOff', valid && Math.abs(dots) > 1 && f.height > 100 && !f.onGround) >= 2;
    const beyond = t.since('gsMax', valid && Math.abs(dots) > 2) >= 2;
    if (t.flash('GS', failed)) {
      ['G', '/', 'S'].forEach((c, i) => pen.text(c, GS_X, 58.5 + i * 5.2, T.mid, C.red, { align: 'm' }));
    }
    if (!off || t.beat()) {
      pen.line([-2, -1, 1, 2].map((d) => ring(GS_X, REF + d * DOT, 1)).join(''), C.white);
      if (valid) {
        const end = REF + Math.sign(dots) * 2 * DOT;
        if (Math.abs(dots) > 2) {
          if (!beyond || t.beat()) {
            pen.line(poly([GS_X - HALF.y, end, GS_X, end + Math.sign(dots) * HALF.x, GS_X + HALF.y, end]), C.magenta, 0.65);
          }
        } else {
          const y = REF + dots * DOT;
          pen.line(poly([GS_X, y - HALF.x, GS_X + HALF.y, y, GS_X, y + HALF.x, GS_X - HALF.y, y], true), C.magenta, 0.65);
        }
      }
    }
  }
  pen.fill(box(106.4, REF - 0.75, 8.4, 1.5), C.yellow);
  // the profile scale would be wanted as well: glide has priority, and says so
  if (f.unsourced(Unsourced.VerticalDeviationShown) && t.beat()) {
    pen.text('V/DEV', 97.5, 46.1, T.smallest, C.amber);
  }
}

function marker(f: Frame): void {
  const { pen, s, t } = f;
  const state = s.num('markerBeacon');
  const [text, colour, rate] = ([['', C.white, 1], ['OM', C.cyan, 0.5], ['MM', C.amber, 0.33], ['AWY', C.white, 0.17]] as const)[state] ?? ['AWY', C.white, 0.17];
  // each beacon in the rhythm of its tone
  if (text && t.now % rate < rate * 0.7) {
    pen.text(text, 100, 128, T.smaller, colour);
  }
}

/** Without the landing system: deviation from the flight plan, sideways and in height. */
function linear(f: Frame): void {
  const { pen, s, t } = f;
  const xtk = s.num('xtk');
  if (s.on(f.side === 1 ? 'ldevRequestLeft' : 'ldevRequestRight') && Math.abs(xtk) > 0) {
    pen.text('L/DEV', 20.5, 126.4, T.smallest, C.green);
    pen.line([-2, -1, 1, 2].map((d) => poly([X + d * DOT, LOC_Y - 1, X + d * DOT, LOC_Y + 1])).join(''), C.white);
    const dots = xtk / 0.1;
    if (Math.abs(dots) > 2) {
      const e = Math.sign(dots);
      pen.line(poly([X + e * 2 * DOT, LOC_Y - 3.1, X + e * (2 * DOT + 2.1), LOC_Y - 3.1, X + e * (2 * DOT + 2.1), LOC_Y + 3.1, X + e * 2 * DOT, LOC_Y + 3.1]), C.green, 0.65);
    } else {
      const x = X + dots * DOT;
      pen.line(box(x - 2.2, LOC_Y - 3.1, 4.4, 6.2) + poly([x, LOC_Y - 3.1, x, LOC_Y + 3.1]), C.green, 0.65);
    }
    pen.fill(box(X - 0.75, LOC_Y - 3.2, 1.5, 6.4), C.yellow);
  }
  if (t.flash('VDEVFAIL', f.unsourced(Unsourced.VerticalDeviationFailed))) {
    ['V', '/', 'D', 'E', 'V'].forEach((c, i) => pen.text(c, GS_X, 86.6 + i * 5.2, T.mid, C.red, { align: 'm' }));
  }
  if (f.unsourced(Unsourced.VerticalDeviationShown)) {
    // 100 ft to a mark, 200 ft to each side
    const dots = s.num('vdev') / 100;
    pen.text('V/DEV', 97.5, 46.1, T.smallest, C.green);
    pen.line([-2, -1, 1, 2].map((d) => poly([GS_X - 1, REF + d * DOT, GS_X + 1, REF + d * DOT])).join(''), C.white);
    if (Math.abs(dots) > 2) {
      const e = Math.sign(dots);
      pen.line(poly([GS_X - 3.1, REF + e * 2 * DOT, GS_X - 3.1, REF + e * (2 * DOT + 2), GS_X + 3.1, REF + e * (2 * DOT + 2), GS_X + 3.1, REF + e * 2 * DOT]), C.green, 0.65);
    } else {
      const y = REF + dots * DOT;
      pen.line(box(GS_X - 3.1, y - 2.2, 6.2, 4.4) + poly([GS_X - 3.1, y, GS_X + 3.1, y]), C.green, 0.65);
    }
  }
  if (s.word('altitudeAr').isNormalOperation()) {
    pen.fill(box(106.4, REF - 0.75, 8.4, 1.5), C.yellow);
  }
}
