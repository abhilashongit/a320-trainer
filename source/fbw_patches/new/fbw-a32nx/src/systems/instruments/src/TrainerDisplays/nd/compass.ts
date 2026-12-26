// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: ND compass, range rings, aircraft symbol, heading and track symbols (FCOM DSC-31-45). Which signal
// drives what follows FlyByWire's ArcModeUnderlay, RoseModeUnderlay, PlanModeUnderlay and bug components; the picture
// is new.

import { C } from '../palette';
import { poly, ring } from '../pen';
import { ARC_R, Frame, LINE, onChart, RIM, ROSE_R, T, X } from './shared';

export const turnTo = (to: number, from: number): number => {
  const d = (((to - from) % 360) + 360) % 360;
  return d > 180 ? d - 360 : d;
};

const at = (f: Frame, degrees: number, radius: number): [number, number] => [
  X + radius * Math.sin((degrees * Math.PI) / 180),
  f.y - radius * Math.cos((degrees * Math.PI) / 180),
];

export function compass(f: Frame): void {
  if (f.plan) {
    planRings(f);
  } else if (f.arc) {
    arc(f);
  } else {
    rose(f);
  }
}

function scale(f: Frame, from: number, to: number, major: number, minor: number, labels: boolean): void {
  const { pen } = f;
  let ticks = '';
  for (let h = Math.ceil((f.heading + from) / 5) * 5; h < f.heading + to; h += 5) {
    const a = h - f.heading;
    const long = h % 10 === 0;
    ticks += poly([...at(f, a, f.r), ...at(f, a, f.r + (long ? major : minor))]);
    if (!long || (!labels && h % 30 !== 0)) {
      continue;
    }
    const tens = ((((h / 10) % 36) + 36) % 36);
    const big = tens % 3 === 0;
    const size = big ? (labels ? 25 : 21) : T.small;
    const [x, y] = at(f, a, f.r + major + 8);
    pen.push().turn(a, x, y).text(String(tens), x, y, size, C.white, { align: 'm' }).end();
  }
  pen.line(ticks, C.white, LINE.thin);
}

/** Dashes that start symmetrically at the top of an arc. */
function rangeArc(f: Frame, radius: number, half: number, colour: string): void {
  let d = '';
  const step = ((15 + 10.4) / radius) * (180 / Math.PI);
  const dash = (15 / radius) * (180 / Math.PI);
  for (let a = -Math.floor(half / step) * step; a <= half; a += step) {
    const [x1, y1] = at(f, a - dash / 2, radius);
    const [x2, y2] = at(f, a + dash / 2, radius);
    d += `M${x1.toFixed(1)} ${y1.toFixed(1)}A${radius} ${radius} 0 0 1 ${x2.toFixed(1)} ${y2.toFixed(1)}`;
  }
  f.pen.line(d, colour, LINE.thin);
}

/** The 2.5 NM ring of the traffic display: a mark every 30 degrees. */
function trafficRing(f: Frame, radius: number, half: number): void {
  let d = '';
  for (let a = -half; a <= half; a += 30) {
    if (a !== 180) {
      d += poly([...at(f, a, radius - 5.5), ...at(f, a, radius + 5.5)]);
    }
  }
  f.pen.line(d, C.white, LINE.normal);
}

const label = (range: number) => String(Number(range.toFixed(1)));

function arc(f: Frame): void {
  const { pen } = f;
  // without heading the scale and its symbols go; the bare arcs stay behind in red
  const colour = f.headingGood ? C.white : C.red;
  const [x1, y1] = at(f, -51.2, ARC_R);
  const [x2, y2] = at(f, 51.2, ARC_R);
  pen.clip('M5 0H763V768H5Z');
  pen.line(`M${x1} ${y1}A${ARC_R} ${ARC_R} 0 0 1 ${x2} ${y2}`, colour, LINE.thin);
  if (f.headingGood) {
    scale(f, -57, 57, 27, 14, true);
  }
  // 2.5 NM is the first arc at 10 NM and half way to it at 20
  const near = f.range <= 20;
  rangeArc(f, 369, 73, colour);
  rangeArc(f, 246, 73, colour);
  if (!(near && f.range === 10)) {
    rangeArc(f, 123, 69, colour);
  }
  if (near) {
    trafficRing(f, f.range === 10 ? 123 : 61.5, 60);
  }
  pen.end();
  const outer = label((f.range * 3) / 4);
  const inner = label(f.range / 2);
  pen.text(outer, 58, 482, T.small, C.cyan, { rim: 2 }).text(outer, 709, 482, T.small, C.cyan, { align: 'r', rim: 2 });
  pen.text(inner, 175, 528, T.small, C.cyan, { rim: 2 }).text(inner, 592, 528, T.small, C.cyan, { align: 'r', rim: 2 });
}

function rose(f: Frame): void {
  const { pen } = f;
  const colour = f.headingGood ? C.white : C.red;
  pen.line(ring(X, f.y, ROSE_R), colour, LINE.thin);
  if (f.headingGood) {
    scale(f, -180, 180, 14, 8, false);
    let marks = '';
    for (let a = 45; a < 360; a += 45) {
      marks += poly([...at(f, a, ROSE_R + 1.5), ...at(f, a - 1.3, ROSE_R + 12), ...at(f, a + 1.3, ROSE_R + 12)], true);
    }
    pen.fill(marks, C.white);
  }
  if (f.range === 10) {
    trafficRing(f, 125, 180);
    pen.line(poly([...at(f, 180, 119.5), ...at(f, 180, 130.5)]), C.white, LINE.normal);
  } else {
    rangeArc(f, 125, 179, colour);
    if (f.range === 20) {
      trafficRing(f, 62.5, 180);
      pen.line(poly([...at(f, 180, 57), ...at(f, 180, 68)]), C.white, LINE.normal);
    }
  }
  pen.text(label(f.range / 2), 214, 556, T.small, C.cyan, { rim: 2 }).text(label(f.range / 4), 308, 474, T.small, C.cyan, { rim: 2 });
}

function planRings(f: Frame): void {
  const { pen } = f;
  pen.line(ring(X, 384, 250), C.white, LINE.thin);
  rangeArc({ ...f, y: 384 }, 125, 179, C.white);
  pen.text(label(f.range / 2), 214, 556, T.small, C.cyan, { rim: 2 }).text(label(f.range / 4), 308, 474, T.small, C.cyan, { rim: 2 });
  const points: [string, number, number, number, number, number][] = [
    ['N', X, 180, X, 143, 0],
    ['E', 598, 393.5, 625, 384, 90],
    ['S', X, 607, X, 625, 180],
    ['W', 170, 393.5, 143, 384, 270],
  ];
  for (const [letter, x, y, px, py, turn] of points) {
    pen.text(letter, x, y, T.mid, C.white, { align: 'm' });
    pen.push().turn(turn, px, py).fill(poly([px, py - 4.5, px + 6, py + 5.5, px - 6, py + 5.5], true), C.white).end();
  }
}

/** Selected heading or track, landing system course, actual track. */
export function bugs(f: Frame): void {
  const { pen, s } = f;
  if (f.plan || !f.headingGood) {
    return;
  }
  const y = f.y;
  const top = y - f.r;
  if (s.on('showSelectedHeading')) {
    const selected = s.num('selectedHeading');
    const a = turnTo(selected, f.heading);
    if (!f.arc || Math.abs(a) <= 48) {
      pen.push().turn(a, X, y).line(poly([X, top - 1, X - 12.5, top - 28, X + 12.5, top - 28], true), C.cyan, LINE.normal, RIM).end();
    } else {
      const side = a < 0 ? -37.5 : 37.5;
      pen.push().turn(side, X, y).text(String(Math.round(selected) % 360 || 360).padStart(3, '0'), X, top - 76, T.small, C.cyan, { align: 'm', rim: 1.5 }).end();
    }
  }
  const course = s.num('ilsCourse');
  if (f.mapped && s.on('efisLsActive') && s.get('ilsCourse') !== undefined && course >= 0) {
    const a = turnTo(course, f.heading);
    if (!f.arc || Math.abs(a) <= 48) {
      pen.push().turn(a, X, y).line(poly([X - 8, top - 14, X + 8, top - 14]) + poly([X, top - 6, X, top - 48]), C.magenta, LINE.normal, RIM).end();
    }
  }
  const track = s.word('track');
  if (track.isNormalOperation()) {
    const a = turnTo(track.value, f.heading);
    if (!f.arc || Math.abs(a) <= 50) {
      pen.push().turn(a, X, y).line(poly([X, top + 1, X - 5.5, top + 10, X, top + 19, X + 5.5, top + 10], true), C.green, LINE.normal, RIM).end();
    }
  }
}

/** The track line shows where the aircraft goes while no flight plan guides it. */
export function trackLine(f: Frame): void {
  const track = f.s.word('track');
  if (!f.mapped || f.plan || !f.headingGood || !track.isNormalOperation() || f.s.get('vectorsActive') != null) {
    return;
  }
  const a = turnTo(track.value, f.heading);
  f.pen.push().turn(a, X, f.y).line(poly([X, f.y - f.r + 21, X, f.y]), C.green, LINE.thin, 1.6).end();
}

export function aircraft(f: Frame): void {
  const { pen, s } = f;
  const plane = (x: number, y: number) => poly([x - 41, y, x + 41, y]) + poly([x, y - 29.5, x, y + 40.7]) + poly([x - 11.8, y + 31, x + 11.8, y + 31]);
  if (f.plan) {
    // true track, or true heading while standing still, on the map oriented to true north
    if (f.positionGood && f.headingGood && f.chart) {
      const [x, y] = onChart(f.chart, f.position);
      const moving = s.raw('groundSpeed');
      const track = s.raw('trueTrackRaw');
      const turn = moving.isNormalOperation() && moving.value > 30 && track.isNormalOperation() ? track.value : f.trueHeading;
      pen.clip('M0 0H768V768H0Z').turn(turn, x, y).line(plane(x, y), C.yellow, 4.6, 3).end();
    }
    return;
  }
  if (!f.headingGood) {
    pen.line(ring(X, f.y, 9), C.red, LINE.thin);
    return;
  }
  pen.line(plane(X, f.y), C.yellow, 4.6, 3);
  const top = f.y - f.r;
  pen.line(poly([X, top - 19, X, top + 19]), C.yellow, 5);
}
