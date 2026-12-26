// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: traffic on the ND (FCOM DSC-34-SURV-60).
//
// The trainer's sky is empty, so the aircraft here are invented: a few flights that repeat around the airport, worked
// out from the clock alone, so that both NDs show the same ones. How they are sorted into other, proximate, traffic
// advisory and resolution advisory, which of them the selectors let through, and how they are drawn is the real
// system's, as FCOM describes it.

import { NdTraffic } from '@flybywiresim/fbw-sdk';

import { clamp } from '../glass';
import { C } from '../palette';
import { box, poly, ring } from '../pen';
import { ARC_TRAFFIC, Chart, course, Frame, LINE, onChart, onward, Place, RIM, ROSE_AREA, T } from './shared';
import { TrafficNote } from './texts';

const enum Level {
  Other,
  Proximate,
  Advisory,
  Resolution,
}

const enum Panel {
  Standby,
  TaOnly,
  TaRa,
}

const enum Show {
  Threat,
  All,
  Above,
  Below,
}

interface Target {
  place: Place;
  /** Feet, and feet a minute. */
  height: number;
  climb: number;
}

interface Contact {
  place: Place;
  /** Hundreds of feet above the own aircraft. */
  relative: number;
  climb: number;
  level: Level;
  distance: number;
}

/** A runway as the invented flights use it. */
export interface Runway {
  lat: number;
  long: number;
  bearing: number;
  elevation: number;
}

/** One flight: how long it takes, how long until it comes again, its head start, and where it is by then. */
interface Flight {
  lasts: number;
  every: number;
  head: number;
  at: (seconds: number, r: Runway) => Target;
}

const FLIGHTS: Flight[] = [
  {
    // straight in: 26 NM out at 180 kt, then 140 down the last 10
    lasts: 640,
    every: 900,
    head: 120,
    at: (t, r) => {
      const left = t < 320 ? 26 - t * 0.05 : 10 - (t - 320) * 0.0389;
      const d = Math.max(0, left);
      return { place: onward(r, d, r.bearing + 180), height: r.elevation + d * 318, climb: d > 0 ? -760 : 0 };
    },
  },
  {
    // off the runway and away to the right
    lasts: 560,
    every: 1200,
    head: 700,
    at: (t, r) => {
      const away = Math.min(t, 150) * 0.05;
      const turn = onward(r, away + 1, r.bearing);
      const place = t < 150 ? turn : onward(onward(r, 8.5, r.bearing), (t - 150) * 0.072, r.bearing + 65);
      return { place, height: r.elevation + Math.min(t * 38, 13000), climb: t * 38 < 13000 ? 2280 : 0 };
    },
  },
  {
    // downwind, base and final from the south, levelling at 4000 ft above the field
    lasts: 900,
    every: 1500,
    head: 300,
    at: (t, r) => {
      const abeam = onward(r, 5, r.bearing + 90);
      if (t < 400) {
        return { place: onward(abeam, t * 0.055 - 9, r.bearing + 180), height: r.elevation + Math.max(4000, 9000 - t * 20), climb: t < 250 ? -1200 : 0 };
      }
      const corner = onward(abeam, 13, r.bearing + 180);
      if (t < 500) {
        return { place: onward(corner, (t - 400) * 0.05, r.bearing - 90), height: r.elevation + 4000, climb: 0 };
      }
      const d = Math.max(0, 13 - (t - 500) * 0.0389);
      return { place: onward(r, d, r.bearing + 180), height: r.elevation + Math.min(4000, d * 318), climb: d * 318 < 4000 && d > 0 ? -740 : 0 };
    },
  },
  {
    // a light aircraft circling low nearby
    lasts: 1800,
    every: 1800,
    head: 0,
    at: (t, r) => ({ place: onward(onward(r, 7, r.bearing + 60), 2.2, t * 1.25), height: r.elevation + 1700, climb: 0 }),
  },
  {
    // passing over, higher than the display looks unless ABV is chosen
    lasts: 700,
    every: 1050,
    head: 500,
    at: (t, r) => ({ place: onward(onward(r, 9, 35), t * 0.115 - 40, 310), height: r.elevation + 8800, climb: 0 }),
  },
];

export class Traffic {
  private contacts: Contact[] = [];
  private next = 0;
  private note: TrafficNote | null = null;
  private demand: TrafficNote | null = null;
  private readonly before = new Map<number, number>();

  /** Once a second, like the interrogations of the real system. */
  public update(f: Frame, seconds: number, dt: number, runway: Runway | null): void {
    this.next -= dt;
    if (this.next > 0) {
      return;
    }
    const step = 1 - this.next;
    this.next = 1;
    const { s } = f;
    const panel = SimVar.GetSimVarValue('L:A32NX_SWITCH_TCAS_Position', 'number') as Panel;
    const show = SimVar.GetSimVarValue('L:A32NX_SWITCH_TCAS_Traffic_Position', 'number') as Show;
    const reporting = SimVar.GetSimVarValue('L:A32NX_SWITCH_ATC_ALT', 'number') > 0;
    const transponder = SimVar.GetSimVarValue('L:A32NX_TRANSPONDER_MODE', 'number') > 0;
    const powered = SimVar.GetSimVarValue('L:A32NX_ELEC_DC_1_BUS_IS_POWERED', 'bool') > 0;
    this.contacts = [];
    this.note = null;
    this.demand = null;
    if (panel === Panel.Standby || !reporting || !transponder || !powered) {
      return;
    }
    const altitude = s.raw('pressureAltitudeRaw');
    const ra = s.raw('RA');
    const fault = !altitude.isNormalOperation() || ra.isFailureWarning() || s.on('tcasFault');
    if (fault) {
      this.note = { text: 'TCAS', colour: C.amber };
      return;
    }
    const height = ra.isNormalOperation() ? ra.value : Infinity;
    // advisories only: chosen on the panel, or by the system itself below 1000 ft
    const advisoriesOnly = panel === Panel.TaOnly || height < 1000 || s.on('tcasTaOnly');
    if (advisoriesOnly) {
      this.note = { text: 'TA ONLY', colour: C.white };
    }
    if (!f.positionGood) {
      return;
    }
    const own = altitude.value;
    const ground = height === Infinity ? -Infinity : own - height;
    const sent = s.get<NdTraffic[]>('traffic') ?? [];
    const targets: [number, Target][] = sent.map((n, i) => [
      100 + i,
      { place: { lat: n.lat, long: n.lon }, height: own + n.relativeAlt * 100, climb: n.vertSpeed },
    ]);
    if (runway && !sent.length) {
      FLIGHTS.forEach((flight, i) => {
        const t = (seconds + flight.head) % flight.every;
        if (t < flight.lasts) {
          targets.push([i, flight.at(t, runway)]);
        }
      });
    }
    const all: Contact[] = [];
    for (const [id, target] of targets) {
      const [distance] = course(f.position, target.place);
      const last = this.before.get(id);
      this.before.set(id, distance);
      const difference = target.height - own;
      // on or near the ground: not shown to an aircraft below 1700 ft itself
      if (height < 1700 && target.height - ground < 380) {
        continue;
      }
      if (distance > 40 || Math.abs(difference) > 9900) {
        continue;
      }
      const closing = last === undefined ? 0 : (last - distance) / step;
      const away = Math.abs(difference);
      const time = closing > 0 ? distance / closing : Infinity;
      const given = sent[id - 100]?.intrusionLevel;
      let level = distance < 6 && away < 1200 ? Level.Proximate : Level.Other;
      if (time < (advisoriesOnly ? 20 : 40) && away < 850) {
        level = Level.Advisory;
      }
      if (!advisoriesOnly && time < 25 && away < 600) {
        level = Level.Resolution;
      }
      if (given !== undefined) {
        level = advisoriesOnly ? Math.min(given, Level.Advisory) : given;
      }
      all.push({ place: target.place, relative: Math.round(difference / 100), climb: target.climb, level, distance });
    }
    const worst = Math.max(Level.Other, ...all.map((c) => c.level));
    const top = show === Show.Above ? 9900 : 2700;
    const foot = show === Show.Below ? -9900 : -2700;
    this.contacts = all
      .filter((c) => c.level >= Level.Advisory || (c.relative * 100 <= top && c.relative * 100 >= foot && (show !== Show.Threat || worst >= Level.Advisory)))
      .sort((a, b) => b.level - a.level || a.distance - b.distance)
      .slice(0, 8);
    if (worst >= Level.Advisory) {
      const colour = worst === Level.Resolution ? C.red : C.amber;
      this.demand = f.plan ? { text: 'TCAS:CHANGE MODE', colour } : f.range > 40 ? { text: 'TCAS:REDUCE RANGE', colour } : null;
    }
  }

  public messages(): [TrafficNote | null, TrafficNote | null] {
    return [this.note, this.demand];
  }

  public draw(f: Frame): void {
    // in ROSE and ARC, at 10, 20 and 40 NM
    if (f.plan || f.range > 40 || !f.headingGood || f.redrawing) {
      return;
    }
    const { pen } = f;
    const chart: Chart = { middle: f.position, up: f.trueHeading, x: 384, y: f.y, scale: f.r / (f.arc ? f.range : f.range / 2) };
    pen.clip(f.arc ? ARC_TRAFFIC : ROSE_AREA);
    // the most threatening on top
    for (const c of [...this.contacts].reverse()) {
      const [x, y] = onChart(chart, c.place);
      this.symbol(f, x, y, c);
    }
    pen.end();
  }

  private symbol(f: Frame, x: number, y: number, c: Contact): void {
    const { pen } = f;
    const colour = c.level === Level.Resolution ? C.red : c.level === Level.Advisory ? C.amber : C.white;
    if (c.level === Level.Resolution) {
      pen.line(box(x - 8, y - 8, 16, 16), C.black, 3).fill(box(x - 8, y - 8, 16, 16), colour);
    } else if (c.level === Level.Advisory) {
      pen.line(ring(x, y, 8.5), C.black, 3).fill(ring(x, y, 8.5), colour);
    } else {
      const d = poly([x, y - 10, x + 7.5, y, x, y + 10, x - 7.5, y], true);
      if (c.level === Level.Proximate) {
        pen.line(d, C.black, 4).fill(d, colour);
      }
      pen.line(d, colour, LINE.thin, c.level === Level.Other ? RIM : 0);
    }
    // relative altitude in hundreds of feet, over the symbol when above, under it when below
    const above = c.relative >= 0;
    const text = `${above ? '+' : '-'}${String(clamp(Math.abs(c.relative), 0, 99)).padStart(2, '0')}`;
    pen.text(text, x, above ? y - 14 : y + 29, T.tiny, colour, { align: 'm', rim: 1.5 });
    if (Math.abs(c.climb) > 500) {
      const s = c.climb > 0 ? -1 : 1;
      pen.line(poly([x + 16, y - s * 9, x + 16, y + s * 9]) + poly([x + 12, y + s * 4, x + 16, y + s * 9, x + 20, y + s * 4]), colour, LINE.thin, RIM);
    }
  }
}
