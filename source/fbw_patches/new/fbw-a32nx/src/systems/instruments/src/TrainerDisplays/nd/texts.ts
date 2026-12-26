// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: ND texts: speeds, wind, next waypoint, chronometer, cross track error, flags and messages (FCOM
// DSC-31-45). Which signal drives what follows FlyByWire's ND.tsx, FmMessages, TcasWxrMessages and Chrono; the picture
// is new.

import { FMMessage, SimVarString } from '@flybywiresim/fbw-sdk';
import { FMMessageTypes } from '@fmgc/components/fms-messages/FmMessages';

import { C } from '../palette';
import { box, Pen, poly } from '../pen';
import { Frame, LINE, T, Unsourced, X } from './shared';

const word3 = (v: number) => String(v).padStart(3, '0');

export function speeds(f: Frame): void {
  const { pen, s } = f;
  const value = (topic: string) => {
    const w = s.raw(topic);
    return w.isNormalOperation() ? String(Math.min(999, Math.max(0, Math.round(w.value)))) : w.isNoComputedData() ? '---' : '';
  };
  pen.text('GS', 3, 25, T.tiny, C.white).text(value('groundSpeed'), 86, 25, T.big, C.green, { align: 'r' });
  pen.text('TAS', 98, 25, T.tiny, C.white).text(value('trueAirSpeed'), 200, 25, T.big, C.green, { align: 'r' });
  if (f.plan) {
    return;
  }
  const direction = s.raw('windDirection');
  const speed = s.raw('windSpeed');
  const failed = direction.isFailureWarning() || speed.isFailureWarning();
  const none = direction.isNoComputedData() || speed.isNoComputedData();
  const from = Math.round(direction.value < 0 ? direction.value + 360 : direction.value) % 360;
  pen.text('/', 52, 57, T.small, C.white);
  if (failed) {
    return;
  }
  pen.text(none ? '---' : word3(from || (speed.value > 0.5 ? 360 : 0)), 48, 57, T.small, C.green, { align: 'r' });
  pen.text(none ? '---' : String(Math.round(speed.value)), 68, 57, T.small, C.green);
  const heading = s.raw('trueHeadingRaw');
  if (!none && heading.isNormalOperation() && speed.value > 2) {
    const [x, y] = [27, 84];
    pen.push().turn(from - heading.value + 180, x, y).line(poly([x, y + 15, x, y - 15]) + poly([x - 6.5, y - 3, x, y - 15, x + 6.5, y - 3]), C.green, LINE.normal).end();
  }
}

/** Top right: where the aircraft is bound for. */
export function nextWaypoint(f: Frame): void {
  const { pen, s } = f;
  if (!f.mapped) {
    return;
  }
  const ident = SimVarString.unpack([s.num('toWptIdent0'), s.num('toWptIdent1')]);
  pen.text(ident, 676, 25, T.big, C.white, { align: 'r' });
  if (!f.positionGood) {
    return;
  }
  const truth = s.on('trueRefActive');
  const bearing = s.get<number>(truth ? 'toWptTrueBearing' : 'toWptBearing');
  if (bearing !== undefined && Number.isFinite(bearing) && bearing !== -1 && ident) {
    pen.text(word3(Math.round(bearing) % 360 || 360), 744, 25, T.big, C.green, { align: 'r' });
    pen.text(truth ? 'T' : '°', 750, truth ? 22 : 25, truth ? T.tiny : T.big, C.cyan);
  }
  const distance = s.num('toWptDistance');
  if (distance > 0 && ident) {
    if (distance > 20) {
      pen.text(String(Math.round(distance)), 730, 57, T.big, C.green, { align: 'r' });
    } else {
      const [whole, tenth] = distance.toFixed(1).split('.');
      pen.text(whole, 700, 57, T.big, C.green, { align: 'r' }).text(`.${tenth}`, 703, 57, T.tiny, C.green);
    }
    pen.text('NM', 762, 57, T.tiny, C.cyan, { align: 'r' });
  }
  const eta = s.get<number>('toWptEta');
  if (eta !== undefined && eta !== -1 && ident) {
    const two = (v: number) => String(Math.floor(v)).padStart(2, '0');
    pen.text(`${two((eta / 3600) % 24)}:${two((eta % 3600) / 60)}`, 762, 91, T.big, C.green, { align: 'r' });
  }
}

/** Elapsed time, started, stopped and cleared by the same button. */
export class Chronometer {
  private state: 'clear' | 'running' | 'stopped' = 'clear';
  private seconds = 0;

  public push(): void {
    this.state = this.state === 'clear' ? 'running' : this.state === 'running' ? 'stopped' : 'clear';
    if (this.state === 'running') {
      this.seconds = 0;
    }
  }

  public step(dt: number): void {
    if (this.state === 'running') {
      this.seconds = Math.min(359940, this.seconds + dt);
    }
  }

  public draw(f: Frame): void {
    if (this.state === 'clear') {
      return;
    }
    const two = (v: number) => String(Math.floor(v)).padStart(2, '0');
    const s = this.seconds;
    // minutes and seconds up to an hour, hours and minutes after that
    const text = s >= 3600 ? `${two(s / 3600)}H${two((s % 3600) / 60)}'` : `${two(s / 60)}'${two(s % 60)}"`;
    f.pen.fill(box(0, 632, 104, 30), C.tape).text(text, 52, 655, T.mid, C.white, { align: 'm' });
  }
}

export function crossTrack(f: Frame): void {
  const { pen, s } = f;
  if (!f.mapped || !f.positionGood || !f.headingGood) {
    return;
  }
  const error = s.num('crossTrackError');
  const rnp = s.num('rnp');
  const size = Math.min(99.9, Math.abs(error));
  // hundredths on approaches that ask for 0.3 NM or better
  const text = rnp > 0 && rnp <= 0.3 + Number.EPSILON && size >= 0.02 && size < 0.3 ? size.toFixed(2) : size >= 0.1 ? size.toFixed(1) : '';
  if (!text) {
    return;
  }
  const right = error < 0;
  if (f.plan) {
    pen.text(text + (right ? 'R' : 'L'), 44, 690, T.small, C.green);
  } else {
    pen.text(text + (right ? 'R' : 'L'), right ? 424 : 344, f.y + 27, T.small, C.green, { align: right ? 'l' : 'r', rim: 1.5 });
  }
}

/** Approach selected, true reference, and the flags in the middle. */
export function flags(f: Frame): void {
  const { pen, s, t } = f;
  const approach = SimVarString.unpack([s.num('apprMessage0'), s.num('apprMessage1')]).trim();
  if (!f.plan) {
    pen.text(approach, X, 25, T.big, C.green, { align: 'm' });
    if (s.on('trueRefActive')) {
      const y = approach ? 56 : 36;
      pen.fill(box(X - 34, y - 21, 68, 25), C.black).line(box(X - 34, y - 21, 68, 25), C.cyan, LINE.thin);
      pen.text('TRU', X, y, T.small, C.cyan, { align: 'm' });
    }
    if (t.flash('HDG', !f.headingGood)) {
      pen.text('HDG', X, 241, T.flag, C.red, { align: 'm' });
    }
    if (t.flash('CHECKHDG', f.checkHeading)) {
      pen.text('CHECK HDG', X, f.arc ? 176 : 200, T.big, C.amber, { align: 'm', rim: 2 });
    }
  }
  if (f.mapped) {
    const lost = f.unsourced(Unsourced.MapFailed) || (!f.plan && (!f.headingGood || !f.positionGood)) || s.on('fmsFailed');
    if (lost) {
      pen.text('MAP NOT AVAIL', X, 321, T.flag, C.red, { align: 'm' });
    } else if (f.redrawing) {
      pen.text(f.redrawing === 'mode' ? 'MODE CHANGE' : 'RANGE CHANGE', X, 321, T.flag, C.green, { align: 'm' });
    }
  }
  const shear = f.unsourced(Unsourced.WindshearWarning) ? C.red : f.unsourced(Unsourced.WindshearCaution) ? C.amber : null;
  const terrain = f.unsourced(Unsourced.TerrainAheadWarning) ? C.red : f.unsourced(Unsourced.TerrainAheadCaution) ? C.amber : null;
  const middle = (text: string, colour: string) => pen.text(text, X, 356, T.big, colour, { align: 'm', rim: 2 });
  if (shear && f.plan) {
    middle('W/S CHANGE MODE', shear);
  } else if (shear && f.range > 10) {
    middle('W/S SET RNG 10 NM', shear);
  } else if (terrain && f.plan) {
    middle('TERR CHANGE MODE', terrain);
  } else if (terrain && f.range >= 160) {
    middle('TERR REDUCE RANGE', terrain);
  }
  if (t.flash('PREDWS', f.unsourced(Unsourced.PredictiveWindshearFailed))) {
    pen.text('PRED W/S', 762, 548, T.small, C.amber, { align: 'r', rim: 2 });
  }
  if (f.unsourced(Unsourced.Offset) && f.mapped) {
    pen.text('OFST R 12', 232, 672, T.small, C.yellow, { rim: 1.5 });
  }
}

const NAVIGATION = Object.values(FMMessageTypes) as FMMessage[];

/** The box along the bottom: the most urgent navigation message, with an arrow when more are waiting. */
export function navigationMessages(f: Frame): void {
  const { pen, s } = f;
  if (!f.mapped) {
    return;
  }
  const flagsSet = s.num('ndMessageFlags');
  const active = NAVIGATION.filter((m) => ((m.ndFlag ?? 0) & flagsSet) > 0).sort((a, b) => (a.ndPriority ?? 0) - (b.ndPriority ?? 0));
  if (!active.length) {
    return;
  }
  const message = active[active.length - 1];
  const text = message.efisText ?? message.text;
  const colour = message.color === 'White' ? C.white : message.color === 'Green' ? C.green : C.amber;
  pen.fill(box(164, 707, 440, 28), C.black).line(box(164, 707, 440, 28), C.white, LINE.thin);
  pen.text(text, 372, 731, Math.min(T.big, 400 / Pen.width(text, 1)), colour, { align: 'm' });
  if (active.length > 1) {
    pen.line(poly([592, 711, 592, 730]) + poly([586, 723, 592, 731, 598, 723]), C.green, LINE.normal);
  }
}

export interface TrafficNote {
  text: string;
  colour: string;
}

/** The line above it: what the traffic system says about itself. */
export function trafficNotes(f: Frame, own: TrafficNote | null, demand: TrafficNote | null): void {
  const { pen, t } = f;
  if (own && !f.plan) {
    const y = f.mapped ? 680 : 713;
    pen.fill(box(164, y, 440, 27), C.black).line(box(164, y, 440, 27), C.white, LINE.thin);
    pen.text(own.text, 172, y + 23.5, T.big, own.colour);
  }
  if (f.unsourced(Unsourced.TrafficNoBearing) && !f.plan) {
    // an intruder whose direction is not known: distance, relative altitude and vertical arrow in figures
    pen.text('5.2NM', 330, 742, T.small, C.amber).text('+06', 416, 742, T.small, C.amber);
    pen.line(poly([470, 742, 470, 724]) + poly([465, 730, 470, 724, 475, 730]), C.amber, LINE.thin);
  }
  if (demand && t.beat()) {
    pen.text(demand.text, X, 388, T.big, demand.colour, { align: 'm', rim: 2 });
  }
}
