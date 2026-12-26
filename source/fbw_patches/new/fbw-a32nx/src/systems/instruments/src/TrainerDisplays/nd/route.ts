// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: ND map: flight plan, waypoints, radio aids, airports, runways, constraints and the points the flight
// management computer predicts (FCOM DSC-31-45 "Rose nav mode / arc mode"). Which symbol means what follows
// FlyByWire's map layers; the picture is new.

import { BitFlags } from '@microsoft/msfs-sdk';
import { NdPwpSymbolTypeFlags as P, NdSymbol, NdSymbolTypeFlags as S, PathVector } from '@flybywiresim/fbw-sdk';

import { C } from '../palette';
import { poly, ring } from '../pen';
import { turnTo } from './compass';
import { ARC_AREA, course, Frame, LINE, onChart, PLAN_AREA, RIM, ROSE_AREA, T, Unsourced, X } from './shared';

const DASHES = [13, 11];

const ROUTES: [string, string, number[] | undefined][] = [
  ['vectorsSecondary', C.white, undefined],
  ['vectorsAlternate', C.cyan, DASHES],
  ['vectorsMissed', C.cyan, undefined],
  ['vectorsDashed', C.green, DASHES],
  ['vectorsActive', C.green, undefined],
  ['vectorsActiveEosid', C.yellow, undefined],
  ['vectorsTemporary', C.yellow, DASHES],
];

const FAR = 4000;

export function map(f: Frame): void {
  const { pen, s, chart } = f;
  if (!f.mapped || !chart || f.redrawing || f.unsourced(Unsourced.MapFailed) || s.on('fmsFailed')) {
    return;
  }
  if (f.unsourced(Unsourced.EnergyCircle) && !f.plan) {
    // distance needed to land: an arc round the aircraft, across its track
    const a = turnTo(s.word('track').value, f.heading);
    const r = f.r * 0.62;
    const spot = (d: number) => `${X + r * Math.sin(((a + d) * Math.PI) / 180)} ${f.y - r * Math.cos(((a + d) * Math.PI) / 180)}`;
    pen.line(`M${spot(-28)}A${r} ${r} 0 0 1 ${spot(28)}`, C.green, LINE.normal, RIM);
  }
  pen.clip(f.plan ? PLAN_AREA : f.arc ? ARC_AREA : ROSE_AREA);
  const symbols = s.get<NdSymbol[]>('symbols') ?? [];

  for (const symbol of symbols) {
    if (symbol.type & S.Constraint && symbol.location) {
      const colour = symbol.type & S.MagentaColor ? C.magenta : symbol.type & S.AmberColor ? C.amber : C.white;
      const [x, y] = onChart(chart, symbol.location);
      pen.line(ring(x, y, 14), colour, LINE.normal, RIM);
    }
  }
  for (const [topic, colour, dash] of ROUTES) {
    const d = (s.get<PathVector[]>(topic) ?? []).map((v) => leg(f, v)).join('');
    if (d) {
      pen.line(d, colour, LINE.normal, 0, dash);
    }
  }
  for (const symbol of symbols) {
    fixInfo(f, symbol);
  }
  for (const symbol of symbols) {
    if (symbol.type & S.Runway) {
      runway(f, symbol);
    } else if (symbol.constraints || BitFlags.isAny(symbol.type, S.Waypoint | S.FlightPlan | S.FixInfo | S.VorDme | S.Vor | S.Dme | S.Ndb | S.Airport)) {
      waypoint(f, symbol);
    }
  }
  for (const symbol of symbols) {
    predicted(f, symbol);
  }
  pen.end();
}

function leg(f: Frame, v: PathVector): string {
  const [x1, y1] = onChart(f.chart!, (v as any).startPoint);
  const [x2, y2] = onChart(f.chart!, (v as any).endPoint);
  if ([x1, y1, x2, y2].some((n) => !Number.isFinite(n) || Math.abs(n) > 40 * FAR)) {
    return '';
  }
  if (v.type === 0) {
    return poly([x1, y1, x2, y2]);
  }
  if (v.type === 1) {
    const r = course(v.centrePoint, v.endPoint)[0] * f.chart!.scale;
    return `M${x1.toFixed(1)} ${y1.toFixed(1)}A${r.toFixed(1)} ${r.toFixed(1)} 0 ${Math.abs(v.sweepAngle) >= 180 ? 1 : 0} ${v.sweepAngle > 0 ? 1 : 0} ${x2.toFixed(1)} ${y2.toFixed(1)}`;
  }
  return '';
}

const diamond = (x: number, y: number) => poly([x, y - 7, x + 7, y, x, y + 7, x - 7, y], true);

function name(f: Frame, text: string, x: number, y: number, colour: string): void {
  f.pen.text(text, x + 14, y + 19, T.small, colour, { rim: 1.5 });
}

function waypoint(f: Frame, symbol: NdSymbol): void {
  const { pen } = f;
  const [x, y] = onChart(f.chart!, symbol.location);
  if (Math.abs(x) > FAR || Math.abs(y) > FAR) {
    return;
  }
  const type = symbol.type;
  const planned = Boolean(type & S.FlightPlan);
  const to = Boolean(type & S.ActiveLegTermination);
  let colour: string = C.magenta;
  let shape = diamond(x, y);
  if (type & S.Airport) {
    colour = planned ? C.white : C.magenta;
    shape = [0, 45, 90, 135].map((a) => {
      const c = Math.cos((a * Math.PI) / 180) * 12;
      const s = Math.sin((a * Math.PI) / 180) * 12;
      return poly([x - c, y - s, x + c, y + s]);
    }).join('');
  } else {
    // FCOM: white for the TO waypoint, green in the plan, blue while tuned, magenta when only called up
    colour = to || (type & S.SecondaryFlightPlan && planned) ? C.white : planned || type & S.FixInfo ? C.green : type & S.Tuned ? C.cyan : C.magenta;
    if (type & S.VorDme) {
      shape = ring(x, y, 7) + poly([x, y - 15, x, y - 7]) + poly([x, y + 7, x, y + 15]) + poly([x - 15, y, x - 7, y]) + poly([x + 7, y, x + 15, y]);
    } else if (type & S.Vor) {
      shape = poly([x, y - 14, x, y + 14]) + poly([x - 14, y, x + 14, y]);
    } else if (type & S.Dme) {
      shape = ring(x, y, 7);
    } else if (type & S.Ndb) {
      shape = poly([x - 9.5, y + 8, x, y - 9, x + 9.5, y + 8], true);
    }
  }
  pen.line(shape, colour, LINE.normal, RIM);
  name(f, symbol.ident, x, y, colour);
  if (type & (S.CourseReversalLeft | S.CourseReversalRight)) {
    const side = type & S.CourseReversalLeft ? -1 : 1;
    pen.push().turn((symbol.direction ?? 0) - f.chart!.up, x, y);
    pen.line(`M${x} ${y}A21 21 0 0 ${side > 0 ? 1 : 0} ${x + side * 42} ${y}` + poly([x + side * 42 - 5, y - 6, x + side * 42, y + 1, x + side * 42 + 5, y - 6]), C.white, LINE.normal, RIM);
    pen.end();
  }
  symbol.constraints?.forEach((line, i) => pen.text(line, x + 14, y + 39 + 19 * i, T.tiny, C.magenta, { rim: 1.5 }));
}

function runway(f: Frame, symbol: NdSymbol): void {
  const { pen } = f;
  const chart = f.chart!;
  const [x, y] = onChart(chart, symbol.location);
  const turn = (symbol.direction ?? 0) - chart.up;
  // to scale up to 40 NM of map, a fixed size beyond
  const length = f.range <= 80 ? Math.max(8, (symbol.length ?? 1) * chart.scale) : 25;
  const foot = f.range <= 80 ? y : y + 12.5;
  pen.push().turn(turn, x, y).line(poly([x - 5, foot, x - 5, foot - length, x + 5, foot - length, x + 5, foot], true), C.white, LINE.normal, RIM).end();
  const a = ((turn + 55) * Math.PI) / 180;
  const nx = x + 38 * Math.sin(a);
  const ny = y - 38 * Math.cos(a);
  pen.text(symbol.ident.substring(0, 4), nx - 26, ny, T.small, C.white, { rim: 1.5 });
  pen.text(symbol.ident.substring(4), nx - 26, ny + 20, T.small, C.white, { rim: 1.5 });
}

function fixInfo(f: Frame, symbol: NdSymbol): void {
  if (!(symbol.type & S.FixInfo)) {
    return;
  }
  const chart = f.chart!;
  const [x, y] = onChart(chart, symbol.location);
  let d = '';
  for (const radial of symbol.radials ?? []) {
    if (Number.isFinite(radial)) {
      const a = ((radial - chart.up) * Math.PI) / 180;
      d += poly([x, y, x + Math.sin(a) * 900, y - Math.cos(a) * 900]);
    }
  }
  for (const radius of symbol.radii ?? []) {
    if (Number.isFinite(radius)) {
      d += ring(x, y, radius * chart.scale);
    }
  }
  if (d) {
    f.pen.line(d, C.cyan, LINE.thin, 0, DASHES);
  }
}

/** Points the aircraft will reach a height, a speed or the descent at. */
function predicted(f: Frame, symbol: NdSymbol): void {
  const kind = symbol.typePwp ?? 0;
  if (!kind) {
    return;
  }
  const { pen, s } = f;
  const chart = f.chart!;
  let x: number;
  let y: number;
  if (symbol.location) {
    [x, y] = onChart(chart, symbol.location);
  } else if (symbol.distanceFromAirplane) {
    const a = (turnTo(s.word('track').value, f.heading) * Math.PI) / 180;
    x = X + Math.sin(a) * symbol.distanceFromAirplane * chart.scale;
    y = f.y - Math.cos(a) * symbol.distanceFromAirplane * chart.scale;
  } else {
    return;
  }
  const type = symbol.type;
  const colour = type & S.MagentaColor ? C.magenta : type & S.AmberColor ? C.amber : type & S.CyanColor ? C.cyan : C.white;
  const bent = (up: number) => poly([x, y, x + 21, y, x + 41, y - up * 16]) + poly([x + 33, y - up * 17, x + 41, y - up * 16, x + 40, y - up * 8]);
  const levelling = (from: number) => poly([x - 42, y + from * 16, x - 22, y, x, y]) + poly([x - 6, y - 5, x, y, x - 6, y + 5]);
  const circled = (letter: string, c: string) => {
    pen.line(ring(x, y, 13.5), c, LINE.normal, RIM);
    pen.text(letter, x, y + 8.5, T.small, c, { align: 'm' });
  };
  if (kind & P.PwpStartOfClimb) {
    pen.line(bent(1), colour, LINE.normal, RIM);
  } else if (kind & P.PwpTopOfDescent) {
    pen.line(bent(-1), colour, LINE.normal, RIM);
  } else if (kind & P.PwpClimbLevelOff) {
    pen.line(levelling(1), colour, LINE.normal, RIM);
  } else if (kind & P.PwpDescentLevelOff) {
    pen.line(levelling(-1), colour, LINE.normal, RIM);
  } else if (kind & P.PwpInterceptProfile) {
    pen.line(poly([x - 38, y, x - 25, y - 16, x - 25, y + 16, x - 11, y, x, y]) + poly([x - 6, y - 5, x, y, x - 6, y + 5]), colour, LINE.normal, RIM);
  } else if (kind & P.PwpDecel) {
    circled('D', colour);
  } else if (kind & P.PwpCdaFlap1) {
    circled('1', colour);
  } else if (kind & P.PwpCdaFlap2) {
    circled('2', colour);
  } else if (kind & P.PwpTimeMarker) {
    circled('', C.green);
  } else if (kind & P.PwpSpeedChange) {
    pen.line(ring(x, y, 7), C.black, 2.6).fill(ring(x, y, 7.5), colour);
  } else if (kind & P.PwpEndOfVdMarker && type & S.CyanColor) {
    pen.push().turn(symbol.direction ? symbol.direction - chart.up : 0, x, y).line(poly([x - 15, y + 15, x - 15, y, x + 15, y, x + 15, y + 15]), colour, LINE.normal, RIM).end();
  }
}
