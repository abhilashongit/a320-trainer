// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: what the parts of the redrawn ND have in common. Lengths are pixels on a 768 x 768 picture, the scale
// FlyByWire's own ND is laid out in.

import { EfisNdMode } from '@flybywiresim/fbw-sdk';

import { Signals, Timing } from '../glass';
import { Pen } from '../pen';

/** Height of capitals. */
export const T = { flag: 24, big: 20, mid: 18.5, small: 17, tiny: 15, micro: 12.5 } as const;

/** Line weights. */
export const LINE = { thin: 2, normal: 2.7, thick: 3.6 } as const;
export const RIM = 2.6;

export const X = 384;
export const ARC_Y = 620;
export const ARC_R = 492;
export const ROSE_Y = 384;
export const ROSE_R = 250;

/** Where the map may be drawn: clear of the corners with their texts. */
export const ARC_AREA = 'M0 312A492 492 0 0 1 768 312V562H648L591 625V768H174V683L122 625H0Z';
/** Traffic stays clear of the messages below the aircraft. */
export const ARC_TRAFFIC = 'M0 312A492 492 0 0 1 768 312V562H648L591 625V686H177L122 625H0Z';
export const ROSE_AREA = 'M45 155H282A250 250 0 0 1 486 155H723V562H648L591 625V768H174V683L122 625H45Z';
export const PLAN_AREA = 'M45 112H140L280 56H488L628 112H723V720H114V633H45Z';
/** Where the radar and terrain picture may be drawn. */
export const ARC_SCAN = 'M0 312A492 492 0 0 1 768 312V562H648L591 625H0Z';

export interface Place {
  lat: number;
  long: number;
}

const RAD = Math.PI / 180;

/** Distance in nautical miles and true bearing on the great circle. */
export const course = (from: Place, to: Place): [number, number] => {
  const a = from.lat * RAD;
  const b = to.lat * RAD;
  const d = (to.long - from.long) * RAD;
  const h = Math.sin((b - a) / 2) ** 2 + Math.cos(a) * Math.cos(b) * Math.sin(d / 2) ** 2;
  const bearing = Math.atan2(Math.sin(d) * Math.cos(b), Math.cos(a) * Math.sin(b) - Math.sin(a) * Math.cos(b) * Math.cos(d));
  return [2 * 3440.065 * Math.asin(Math.min(1, Math.sqrt(h))), (bearing / RAD + 360) % 360];
};

/** The place at a distance and true bearing. */
export const onward = (from: Place, nm: number, bearing: number): Place => {
  const d = nm / 3440.065;
  const a = from.lat * RAD;
  const b = bearing * RAD;
  const lat = Math.asin(Math.sin(a) * Math.cos(d) + Math.cos(a) * Math.sin(d) * Math.cos(b));
  const long = from.long * RAD + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(a), Math.cos(d) - Math.sin(a) * Math.sin(lat));
  return { lat: lat / RAD, long: ((long / RAD + 540) % 360) - 180 };
};

/** The map: a place in the middle, a true bearing upwards, and a scale. */
export interface Chart {
  middle: Place;
  up: number;
  x: number;
  y: number;
  /** Pixels to a nautical mile. */
  scale: number;
}

export const onChart = (c: Chart, p: Place): [number, number] => {
  const [nm, bearing] = course(c.middle, p);
  const a = (bearing - c.up) * RAD;
  return [c.x + Math.sin(a) * nm * c.scale, c.y - Math.cos(a) * nm * c.scale];
};

export interface Frame {
  pen: Pen;
  s: Signals;
  t: Timing;
  side: 1 | 2;
  mode: EfisNdMode;
  arc: boolean;
  rose: boolean;
  plan: boolean;
  /** ROSE NAV, ARC and PLAN carry the map. */
  mapped: boolean;
  /** Selected range, nautical miles. */
  range: number;
  /** Middle of the compass. */
  y: number;
  r: number;
  headingGood: boolean;
  heading: number;
  positionGood: boolean;
  position: Place;
  trueHeading: number;
  chart: Chart | null;
  /** The map is being drawn afresh after a mode or range change. */
  redrawing: 'mode' | 'range' | null;
  checkHeading: boolean;
  unsourced: (state: Unsourced) => boolean;
}

/** States nothing in this simulation can cause yet: false in the cockpit, switched on by the state sheet. */
export enum Unsourced {
  MapFailed,
  WindshearCaution,
  WindshearWarning,
  LocFailed,
  GlideFailed,
  VorFailed,
  Receiver1Failed,
  Receiver2Failed,
  CourseFailed,
  Offset,
  PredictiveWindshearFailed,
  TerrainAheadCaution,
  TerrainAheadWarning,
  TerrainRangeError,
  TerrainTest,
  RadarTransceiver,
  RadarAntenna,
  RadarControl,
  RadarRange,
  RadarWeak,
  RadarAttitude,
  RadarStabilisation,
  EnergyCircle,
  TrafficNoBearing,
}

export const isRoseMode = (mode: EfisNdMode): boolean => mode === EfisNdMode.ROSE_ILS || mode === EfisNdMode.ROSE_VOR || mode === EfisNdMode.ROSE_NAV;
