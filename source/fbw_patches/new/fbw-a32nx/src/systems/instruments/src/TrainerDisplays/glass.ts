// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: what the redrawn PFD and ND share: the canvas with its power-up, dimming and self test, the latest
// value of every signal, and the timing of flags.

import { ArincEventBus, Arinc429Word } from '@flybywiresim/fbw-sdk';

import { C } from './palette';
import { Pen } from './pen';

/** A word nothing has sent yet reads as a failed source, as on the aircraft's data buses. */
const SILENT = new Arinc429Word(0);

/**
 * The smallest change of a signal that is drawn: about a fifth of a pixel. The systems never stand quite still, and
 * without this the parked aircraft's altitude scale would be painted afresh many times a second for nothing.
 */
const NOISE: Record<string, number> = {
  altitudeAr: 0.6,
  pitchAr: 0.02,
  rollAr: 0.02,
  heading: 0.02,
  track: 0.02,
  speedAr: 0.05,
  vs: 3,
  fpa: 0.02,
  latAcc: 0.002,
  estimatedBeta: 0.02,
};

/** The last value of every signal a display listens to. */
export class Signals {
  private readonly values = new Map<string, unknown>();

  constructor(bus: ArincEventBus, topics: readonly string[]) {
    const sub = bus.getSubscriber<any>();
    for (const topic of topics) {
      const noise = NOISE[topic];
      sub.on(topic).handle((v: any) => {
        if (noise && typeof v === 'object' && v) {
          const last = this.values.get(topic) as any;
          if (last && last.ssm === v.ssm && Math.abs(last.value - v.value) < noise) {
            return;
          }
          // the sender goes on using its own word, so keep a copy
          this.values.set(topic, Object.assign(Object.create(Object.getPrototypeOf(v)), v));
          return;
        }
        this.values.set(topic, v);
      });
    }
  }

  public put(topic: string, value: unknown): void {
    this.values.set(topic, value);
  }

  public word(topic: string): Arinc429Word {
    return (this.values.get(topic) as Arinc429Word) ?? SILENT;
  }

  /** A signal that arrives as a bare number but holds a word. */
  public raw(topic: string): Arinc429Word {
    return new Arinc429Word((this.values.get(topic) as number) ?? 0);
  }

  public num(topic: string): number {
    return Number(this.values.get(topic) ?? 0);
  }

  public on(topic: string): boolean {
    return Boolean(this.values.get(topic));
  }

  public str(topic: string): string {
    return String(this.values.get(topic) ?? '');
  }

  public get<T>(topic: string): T | undefined {
    return this.values.get(topic) as T | undefined;
  }
}

/** Usable data: neither failed nor "no computed data". */
export const has = (w: { isFailureWarning(): boolean; isNoComputedData(): boolean }): boolean =>
  !w.isFailureWarning() && !w.isNoComputedData();

export const clamp = (v: number, low: number, high: number): number => Math.min(high, Math.max(low, v));

/** Remembers when things began, so that flags can flash, boxes can go out and filters can settle. */
export class Timing {
  private readonly started = new Map<string, number>();
  private readonly seen = new Map<string, unknown>();
  private readonly latched = new Map<string, boolean>();
  /** Seconds on this display's clock, and since the last picture. */
  public now = 0;
  public dt = 0;

  public step(dt: number): void {
    this.dt = Math.min(dt, 0.3);
    this.now += dt;
  }

  /** Seconds since a condition became true; -1 while it is false. */
  public since(id: string, on: boolean): number {
    if (!on) {
      this.started.delete(id);
      return -1;
    }
    const t = this.started.get(id);
    if (t === undefined) {
      this.started.set(id, this.now);
      return 0;
    }
    return this.now - t;
  }

  /** A flag: flashes once a second for the given time, then stays. Returns whether it shows right now. */
  public flash(id: string, on: boolean, seconds = 9): boolean {
    const t = this.since(id, on);
    return t >= 0 && (t >= seconds || t % 1 < 0.5);
  }

  /** The common one-second beat, for symbols that keep flashing. */
  public beat(): boolean {
    return this.now % 1 < 0.5;
  }

  /** Seconds since a value last changed. A first value counts as a change. */
  public changed(id: string, value: unknown): number {
    if (!this.started.has(id) || this.seen.get(id) !== value) {
      this.seen.set(id, value);
      this.started.set(id, this.now);
    }
    return this.now - this.started.get(id)!;
  }

  /** On above one limit, off below another, unchanged in between. */
  public hold(id: string, on: boolean, off: boolean): boolean {
    const v = on ? true : off ? false : this.latched.get(id) ?? false;
    this.latched.set(id, v);
    return v;
  }

  /** First-order lag, as FlyByWire's displays smooth their signals. */
  private readonly lags = new Map<string, [number, number]>();

  public lag(id: string, input: number, corner: number): number {
    const u = Number.isNaN(input) ? 0 : input;
    const [lastIn, lastOut] = this.lags.get(id) ?? [u, u];
    const s = this.dt * corner;
    const out = ((u + lastIn) * s) / (s + 2) + ((2 - s) / (s + 2)) * lastOut;
    this.lags.set(id, [u, Number.isFinite(out) ? out : 0]);
    return Number.isFinite(out) ? out : 0;
  }

  /** For the test bench: every smoothed value arrives at once. */
  public settle(): void {
    this.lags.clear();
    this.jump = true;
  }

  private jump = false;

  public forget(id: string): void {
    this.lags.delete(id);
  }

  /** Follows its input at no more than the given rate per second. */
  public follow(id: string, input: number, rate: number): number {
    const last = this.lags.get(id)?.[1] ?? (this.jump ? input : 0);
    const out = last + clamp((Number.isNaN(input) ? 0 : input) - last, -rate * this.dt, rate * this.dt);
    this.lags.set(id, [input, out]);
    return out;
  }
}

type UnitState = 'on' | 'off' | 'selftest' | 'standby';

/**
 * One display unit: 15 s of self test when it is switched on cold, straight back on after an interruption of less
 * than 10 s, dark without power, with its knob at the stop, or failed. The knob dims the picture in between.
 */
export class Glass {
  public readonly pen: Pen;
  public readonly time = new Timing();
  public state: UnitState;
  private readonly canvas = document.createElement('canvas');
  private until = 0;
  private dim = '';
  private wait = 0;

  constructor(
    mount: HTMLElement,
    private readonly span: number,
    cold: boolean,
    private readonly selfTest: number,
  ) {
    this.canvas.style.cssText = 'position:absolute;left:0;top:0;width:768px;height:768px;display:block';
    const sharpness = Number((window as any).TRAINER_SHARPNESS || window.devicePixelRatio || 1);
    this.canvas.width = this.canvas.height = Math.round(768 * sharpness);
    mount.appendChild(this.canvas);
    this.pen = new Pen(this.canvas.getContext('2d', { alpha: false })!, span);
    this.state = cold ? 'off' : 'standby';
    this.until = 10;
    // the test bench reads the picture's words from here and can let time pass
    (window as any).TRAINER_DISPLAY = { glass: this, skip: (s: number) => this.skip(s) };
  }

  private skip(seconds: number): void {
    for (let t = 0; t < seconds; t += 0.05) {
      this.time.step(0.05);
    }
    this.time.settle();
  }

  private power(powered: boolean, knob: number, failed: boolean): void {
    const alive = powered && knob > 0;
    if (failed) {
      this.state = 'off';
    } else if (this.state === 'on' && !alive) {
      this.state = 'standby';
      this.until = this.time.now + 10;
    } else if (this.state === 'standby' && alive) {
      this.state = 'on';
    } else if (this.state === 'standby' && this.time.now >= this.until) {
      this.state = 'off';
    } else if (this.state === 'off' && alive) {
      this.state = 'selftest';
      this.until = this.time.now + this.selfTest;
    } else if (this.state === 'selftest' && !alive) {
      this.state = 'off';
    } else if (this.state === 'selftest' && this.time.now >= this.until) {
      this.state = 'on';
    }
  }

  /** Once per tick of the page. draw() describes the picture; it is only called while the unit is on. */
  public tick(ms: number, powered: boolean, knob: number, failed: boolean, draw: (pen: Pen, time: Timing) => void): void {
    this.wait += ms;
    if (this.wait < 30) {
      return;
    }
    this.time.step(this.wait / 1000);
    this.wait = 0;
    this.power(powered, knob, failed);
    const lit = this.state === 'on' || this.state === 'selftest';
    const dim = lit ? (0.08 + 0.92 * clamp(knob, 0, 1)).toFixed(2) : '0';
    if (dim !== this.dim) {
      this.dim = dim;
      this.canvas.style.opacity = dim;
    }
    this.pen.begin();
    if (this.state === 'on') {
      draw(this.pen, this.time);
    } else if (this.state === 'selftest') {
      const u = this.span / 100;
      this.pen.text('SELF TEST IN PROGRESS', 50 * u, 49 * u, 2.9 * u, C.green, { align: 'm' });
      this.pen.text('(MAX 40 SECONDS)', 50 * u, 55 * u, 2.9 * u, C.green, { align: 'm' });
    }
    this.pen.finish();
  }
}
