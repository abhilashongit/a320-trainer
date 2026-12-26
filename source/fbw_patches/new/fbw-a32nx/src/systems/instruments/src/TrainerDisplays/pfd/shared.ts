// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: what the parts of the redrawn PFD have in common. All lengths are millimetres on a 158.75 mm square
// glass, the scale FlyByWire's own PFD is laid out in.

import { Signals, Timing } from '../glass';
import { Pen } from '../pen';

/** Height of capitals. */
export const T = { largest: 5.3, large: 4.95, mid: 4.5, smaller: 4.05, small: 3.75, smallest: 3.4, tiny: 3.0 } as const;

/** Height of the speed, altitude and attitude reference line. */
export const REF = 80.82;

export interface Frame {
  pen: Pen;
  s: Signals;
  t: Timing;
  /** 1 captain, 2 first officer. */
  side: 1 | 2;
  /** Decluttered picture in an unusual attitude. */
  unusual: boolean;
  /** Smoothed radio height, feet. */
  height: number;
  onGround: boolean;
  /** The two pilots' displays disagree by 5 degrees or more. */
  checkAttitude: boolean;
  checkHeading: boolean;
  /** Reactive windshear warning of the ground proximity computer. */
  windshear: boolean;
  /**
   * States the display can show but nothing in this simulation can cause yet. They stay false in the cockpit; the
   * state sheet of the test bench switches them on.
   */
  unsourced: (state: Unsourced) => boolean;
}

export enum Unsourced {
  V1Invalid,
  WindshearAheadCaution,
  WindshearAheadWarning,
  LocReceiverFailed,
  GlideReceiverFailed,
  DmeFailed,
  VerticalDeviationFailed,
  VerticalDeviationShown,
  StopRudderInput,
  GoAroundSoft,
  LandingSystemFailed,
}

/** Distance from the horizon to a pitch angle: 1.8 mm a degree near the horizon, closing up further out. */
export const pitchOffset = (pitch: number): number => {
  if (pitch > 30) {
    return 20 + pitch;
  }
  if (pitch > 20) {
    return -0.04 * pitch ** 2 + 3.4 * pitch - 16;
  }
  if (pitch > -5) {
    return pitch * 1.8;
  }
  if (pitch >= -15) {
    return 0.04 * pitch ** 2 + 2.2 * pitch + 1;
  }
  return pitch - 8;
};

/** How far the roll index and the radio height give way beyond 60 degrees of bank. */
export const rollRetreat = (roll: number): number =>
  Math.abs(roll) > 60 ? Math.max(0, 41 - 35.87 / Math.sin((Math.abs(roll) / 180) * Math.PI)) : 0;

/** Shortest way from one bearing to another, -180..180. */
export const turnTo = (to: number, from: number): number => {
  const d = (((to - from) % 360) + 360) % 360;
  return d > 180 ? d - 360 : d;
};

/** Pitch normal law, as either flight control data concentrator reports it. */
export const normalLaw = (s: Signals): boolean =>
  s.word('fcdc1DiscreteWord1').bitValueOr(11, false) || s.word('fcdc2DiscreteWord1').bitValueOr(11, false);
