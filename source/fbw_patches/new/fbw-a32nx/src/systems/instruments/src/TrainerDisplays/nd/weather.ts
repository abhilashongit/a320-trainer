// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: invented rain for the weather radar. The kind of weather is the one picked in the menu; where the
// showers stand, how strong they are and how they grow and fade follows from the place and the clock alone, so that
// both NDs show the same sky.

import { Place } from './shared';

interface Sky {
  /** Reflectivity of the layer of rain, dBZ, and how patchy it is. */
  layer: number;
  patchy: number;
  /** Share of the 11 NM squares that grow a shower, and the strongest they get. */
  showers: number;
  strongest: number;
}

/** In the order of the menu: clear, scattered, broken, overcast, light rain, rain, heavy rain. */
const SKIES: Sky[] = [
  { layer: 0, patchy: 0, showers: 0, strongest: 0 },
  { layer: 0, patchy: 0, showers: 0.02, strongest: 27 },
  { layer: 0, patchy: 0, showers: 0.1, strongest: 31 },
  { layer: 9, patchy: 14, showers: 0.14, strongest: 30 },
  { layer: 18, patchy: 13, showers: 0.24, strongest: 36 },
  { layer: 20, patchy: 14, showers: 0.36, strongest: 45 },
  { layer: 22, patchy: 16, showers: 0.5, strongest: 54 },
];

const SQUARE = 11;
/** A shower lives 50 minutes and drifts with the wind. */
const LIFE = 3000;
const DRIFT = { x: 0.0045, y: 0.0025 };

const hash = (x: number, y: number, k: number): number => {
  let h = Math.imul(x, 374761393) + Math.imul(y, 668265263) + Math.imul(k, 2147483647);
  h = Math.imul(h ^ (h >>> 13), 1274126177);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
};

const soft = (t: number) => t * t * (3 - 2 * t);

const noise = (x: number, y: number, k: number): number => {
  const x0 = Math.floor(x);
  const y0 = Math.floor(y);
  const u = soft(x - x0);
  const v = soft(y - y0);
  const a = hash(x0, y0, k) * (1 - u) + hash(x0 + 1, y0, k) * u;
  const b = hash(x0, y0 + 1, k) * (1 - u) + hash(x0 + 1, y0 + 1, k) * u;
  return a * (1 - v) + b * v;
};

export interface Echo {
  dbz: number;
  /** Rough air inside a strong shower. */
  rough: boolean;
}

export class Rain {
  private readonly echo: Echo = { dbz: 0, rough: false };

  /** What a place returns. home is where it rains as the window shows. */
  public at(p: Place, home: Place, kind: number, seconds: number): Echo {
    const sky = SKIES[Math.min(SKIES.length - 1, Math.max(0, Math.round(kind)))];
    const e = this.echo;
    e.dbz = 0;
    e.rough = false;
    if (sky.layer === 0 && sky.showers === 0) {
      return e;
    }
    const narrow = Math.cos((home.lat * Math.PI) / 180) * 60;
    const x = p.long * narrow;
    const y = p.lat * 60;
    if (sky.layer > 0) {
      const mx = x - seconds * DRIFT.x;
      const my = y - seconds * DRIFT.y;
      const cloth = 0.6 * noise(mx / 17, my / 17, 1) + 0.28 * noise(mx / 6, my / 6, 2) + 0.12 * noise(mx / 2, my / 2, 3);
      const near = Math.exp(-((x - home.long * narrow) ** 2 + (y - home.lat * 60) ** 2) / 200);
      e.dbz = sky.layer + (cloth - 0.5) * 2 * sky.patchy + near * 3;
    }
    const sx = Math.floor(x / SQUARE);
    const sy = Math.floor(y / SQUARE);
    for (let i = sx - 1; i <= sx + 1; i++) {
      for (let j = sy - 1; j <= sy + 1; j++) {
        if (hash(i, j, 11) >= sky.showers) {
          continue;
        }
        const age = (seconds + hash(i, j, 12) * LIFE) % LIFE;
        const cx = (i + 0.2 + 0.6 * hash(i, j, 13)) * SQUARE + (age - LIFE / 2) * DRIFT.x * 0.5;
        const cy = (j + 0.2 + 0.6 * hash(i, j, 14)) * SQUARE + (age - LIFE / 2) * DRIFT.y * 0.5;
        const size = 2 + 3.2 * hash(i, j, 15);
        const turn = hash(i, j, 16) * Math.PI;
        const dx = x - cx;
        const dy = y - cy;
        const a = (dx * Math.cos(turn) + dy * Math.sin(turn)) / 1.5;
        const b = -dx * Math.sin(turn) + dy * Math.cos(turn);
        const d2 = (a * a + b * b) / (size * size);
        if (d2 > 5) {
          continue;
        }
        const strong = (0.6 + 0.4 * hash(i, j, 17)) * sky.strongest * Math.sin((Math.PI * age) / LIFE) ** 0.6;
        const dbz = strong * Math.exp(-0.55 * d2) + 7 * (noise(x / 1.1, y / 1.1, 4) - 0.5);
        if (dbz > e.dbz) {
          e.dbz = dbz;
          e.rough = dbz > 39 && noise(x / 1.6, y / 1.6, 5) > 0.5;
        }
      }
    }
    return e;
  }
}
