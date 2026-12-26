// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: the picture behind the ND: weather radar or EGPWS terrain (FCOM DSC-31-45 "EGPWS", DSC-34-SURV-30-30).
//
// The picture is a grid of 384 x 384 dots, filled in by a beam: the radar's swings from side to side, the terrain's
// opens from the middle outwards. A part of it that comes out the same as before costs no redraw.

import { C } from '../palette';
import { poly } from '../pen';
import { ARC_SCAN, ARC_R, Frame, onward, Place, ROSE_AREA, ROSE_R, T, Unsourced, X } from './shared';
import { Ground, UNKNOWN, WATER } from './terrain';
import { Runway } from './traffic';
import { Rain } from './weather';

const GRID = 384;
const CELL = 768 / GRID;
/** The beam moves in steps of three degrees. */
const STEP = 3;
const STEPS = 180 / STEP;
/** Seconds for a radar sweep, and for the terrain picture to open. */
const RADAR_SWEEP = 4;
const TERRAIN_SWEEP = 2.5;
/** The picture grows by this many pieces to a sweep: each piece costs the simulator a new picture of the screen. */
const WEDGES = 10;
const GATES = 128;

type Kind = 'radar' | 'terrain';

/** The dots each step of the beam covers: index, ray and distance as a share of the range. */
interface Layout {
  cells: Int32Array[];
  angle: Float32Array;
  reach: Float32Array;
}

const layouts = new Map<string, Layout>();

function layout(arc: boolean): Layout {
  const key = arc ? 'arc' : 'rose';
  let l = layouts.get(key);
  if (!l) {
    const y0 = arc ? 620 : 384;
    const r = arc ? ARC_R : ROSE_R;
    const lists: number[][] = Array.from({ length: STEPS }, () => []);
    const angle = new Float32Array(GRID * GRID);
    const reach = new Float32Array(GRID * GRID);
    for (let j = 0; j < GRID; j++) {
      for (let i = 0; i < GRID; i++) {
        const dx = (i + 0.5) * CELL - X;
        const dy = y0 - (j + 0.5) * CELL;
        const d = Math.hypot(dx, dy) / r;
        if (d > 1 || dy < 0) {
          continue;
        }
        const n = j * GRID + i;
        angle[n] = (Math.atan2(dx, dy) * 180) / Math.PI;
        reach[n] = d;
        lists[Math.min(STEPS - 1, Math.floor((angle[n] + 90) / STEP))].push(n);
      }
    }
    l = { cells: lists.map((v) => Int32Array.from(v)), angle, reach };
    layouts.set(key, l);
  }
  return l;
}

const rgba = (hex: string): number => {
  const v = parseInt(hex.slice(1), 16);
  return (255 << 24) | ((v & 255) << 16) | (v & 0xff00) | (v >> 16);
};

const RED = rgba(C.red);
const YELLOW = rgba(C.yellow);
const GREEN = rgba(C.green);
const MAGENTA = rgba(C.magenta);
/** The radar fills whole areas: a shade darker, so that the map stays readable on top. */
const ECHO = { green: rgba('#1f9e45'), yellow: rgba('#d2c62a'), red: rgba('#dc2432'), rough: rgba('#d65fdc'), high: rgba('#c9791a') };

/** Dot patterns: how much of the area a density fills. */
const dense = (i: number, j: number) => !(i % 2 && j % 2);
const medium = (i: number, j: number) => (i + j) % 2 === 0;
const light = (i: number, j: number) => i % 2 === 0 && j % 2 === 0;

export class Scan {
  private readonly canvas = document.createElement('canvas');
  private readonly context: CanvasRenderingContext2D;
  private readonly image: ImageData;
  private readonly dots: Uint32Array;
  private readonly ground = new Ground();
  private readonly rain = new Rain();
  private kind: Kind | null = null;
  private setting = '';
  private stamp = 0;
  private progress = 0;
  private side = 1;
  private home: Place | null = null;

  constructor() {
    this.canvas.width = this.canvas.height = GRID;
    this.context = this.canvas.getContext('2d')!;
    this.image = this.context.createImageData(GRID, GRID);
    this.dots = new Uint32Array(this.image.data.buffer);
  }

  private number(name: string): number {
    return SimVar.GetSimVarValue(name, 'number');
  }

  /** Terrain takes the place of the weather while its button is in. */
  private choose(f: Frame): Kind | null {
    if (f.plan || !f.headingGood || !f.positionGood) {
      return null;
    }
    if (
      this.number(`L:A32NX_EFIS_TERR_${f.side === 1 ? 'L' : 'R'}_ACTIVE`) > 0 &&
      !(this.number('L:A32NX_GPWS_TERR_OFF') > 0) &&
      this.number('L:A32NX_ELEC_AC_1_BUS_IS_POWERED') > 0
    ) {
      return 'terrain';
    }
    const system = this.number('L:XMLVAR_A320_WeatherRadar_Sys');
    const bus = this.number(`L:A32NX_ELEC_AC_${system === 2 ? 2 : 1}_BUS_IS_POWERED`);
    return system !== 1 && bus > 0 ? 'radar' : null;
  }

  public needsRunway(): boolean {
    return this.kind === 'terrain';
  }

  public update(f: Frame, seconds: number, dt: number, runway: Runway | null): void {
    const kind = this.choose(f);
    const mode = this.number('L:XMLVAR_A320_WeatherRadar_Mode');
    const setting = `${kind}${f.arc}${f.range}${kind === 'radar' ? mode : ''}`;
    if (setting !== this.setting) {
      this.setting = setting;
      this.kind = kind;
      this.dots.fill(0);
      this.progress = 0;
      this.side = 1;
      this.stamp++;
      this.context.putImageData(this.image, 0, 0);
    }
    if (!kind) {
      return;
    }
    this.home ??= f.position;
    if (kind === 'terrain' && !this.ground.ready()) {
      return;
    }
    const total = kind === 'radar' ? STEPS : STEPS / 2;
    const before = Math.floor(this.progress / total * WEDGES) * (total / WEDGES);
    this.progress += (dt / (kind === 'radar' ? RADAR_SWEEP : TERRAIN_SWEEP)) * total;
    const now = Math.min(total, Math.floor(this.progress / total * WEDGES) * (total / WEDGES));
    let changed = false;
    for (let n = before; n < now; n++) {
      if (kind === 'radar') {
        changed = this.radarStep(f, this.side > 0 ? n : STEPS - 1 - n, mode, seconds) || changed;
      } else {
        changed = this.terrainStep(f, STEPS / 2 + n, runway) || changed;
        changed = this.terrainStep(f, STEPS / 2 - 1 - n, runway) || changed;
      }
    }
    if (this.progress >= total) {
      // terrain that has just arrived is swept in at once; otherwise the picture is renewed as the aircraft moves
      this.progress = 0;
      this.side = -this.side;
    }
    if (changed) {
      this.stamp++;
      this.context.putImageData(this.image, 0, 0);
    }
  }

  private place(f: Frame, angle: number, nm: number): Place {
    return onward(f.position, nm, f.trueHeading + angle);
  }

  private radarStep(f: Frame, step: number, mode: number, seconds: number): boolean {
    const l = layout(f.arc);
    const range = f.arc ? f.range : f.range / 2;
    const weather = this.number('L:TRAINER_WEATHER');
    let changed = false;
    // three rays to a step, one degree apart; each loses strength behind heavy rain
    const rays: Uint8Array[] = [];
    for (let r = 0; r < STEP; r++) {
      const angle = -90 + step * STEP + r + 0.5;
      let lost = 0;
      const echoes = new Uint8Array(GATES + 1);
      for (let g = 0; g <= GATES; g++) {
        const nm = ((g + 0.5) / GATES) * range;
        const p = this.place(f, angle, nm);
        if (mode === 3) {
          echoes[g] = this.mapping(p);
          continue;
        }
        const e = this.rain.at(p, this.home!, weather, seconds);
        const seen = e.dbz - lost;
        lost += (Math.max(0, seen - 38) * 0.14 * range) / GATES;
        const rough = mode >= 1 && e.rough && nm <= 40 && seen > 30;
        echoes[g] = rough ? 4 : mode === 2 ? 0 : seen >= 40 ? 3 : seen >= 30 ? 2 : seen >= 20 ? 1 : 0;
      }
      rays.push(echoes);
    }
    const colours = [0, ECHO.green, mode === 3 ? ECHO.high : ECHO.yellow, ECHO.red, ECHO.rough];
    const cells = l.cells[step];
    for (let k = 0; k < cells.length; k++) {
      const n = cells[k];
      const ray = rays[Math.min(STEP - 1, Math.max(0, Math.floor(l.angle[n] + 90 - step * STEP)))];
      const c = colours[ray[Math.floor(l.reach[n] * GATES)]];
      if (this.dots[n] !== c) {
        this.dots[n] = c;
        changed = true;
      }
    }
    return changed;
  }

  /** Ground mapping: water black, ground green, towns and mountains amber. */
  private mapping(p: Place): number {
    if (!this.ground.ready()) {
      return 0;
    }
    const h = this.ground.height(p.lat, p.long);
    if (h === WATER || h === UNKNOWN) {
      return 0;
    }
    const further = this.ground.height(p.lat + 0.012, p.long);
    // steep ground and high ground return more
    return Math.abs(further - h) > 600 || h > 5000 ? 2 : 1;
  }

  private terrainStep(f: Frame, step: number, runway: Runway | null): boolean {
    const l = layout(f.arc);
    const range = f.arc ? f.range : f.range / 2;
    const vs = f.s.raw('verticalSpeedRaw');
    const sinking = vs.isNormalOperation() && vs.value < -1000 ? vs.value / 2 : 0;
    const own = this.number('PLANE ALTITUDE') + sinking;
    const gearDown = this.number('L:A32NX_LGCIU_1_LEFT_GEAR_DOWNLOCKED') > 0;
    const caution = gearDown ? -250 : -500;
    // terrain near the height of the closest runway stays dark, so that an airport does not colour its own valley
    const field = runway ? runway.elevation + 400 : -Infinity;
    const cells = l.cells[step];
    const cosLat = Math.cos((f.position.lat * Math.PI) / 180);
    let changed = false;
    for (let k = 0; k < cells.length; k++) {
      const n = cells[k];
      const nm = l.reach[n] * range;
      let lat: number;
      let long: number;
      if (range <= 80) {
        // near by the earth is flat enough
        const a = ((l.angle[n] + f.trueHeading) * Math.PI) / 180;
        lat = f.position.lat + (nm * Math.cos(a)) / 60;
        long = f.position.long + (nm * Math.sin(a)) / 60 / cosLat;
      } else {
        const p = this.place(f, l.angle[n], nm);
        lat = p.lat;
        long = p.long;
      }
      const h = this.ground.height(lat, long);
      const i = n % GRID;
      const j = (n / GRID) | 0;
      let c = 0;
      if (h === UNKNOWN) {
        c = medium(i, j) ? MAGENTA : 0;
      } else if (h !== WATER && h > field) {
        const above = h - own;
        if (above >= 2000) {
          c = dense(i, j) ? RED : 0;
        } else if (above >= 1000) {
          c = dense(i, j) ? YELLOW : 0;
        } else if (above >= caution) {
          c = medium(i, j) ? YELLOW : 0;
        } else if (above >= -1000) {
          c = medium(i, j) ? GREEN : 0;
        } else if (above >= -2000) {
          c = light(i, j) ? GREEN : 0;
        }
      }
      if (this.dots[n] !== c) {
        this.dots[n] = c;
        changed = true;
      }
    }
    return changed;
  }

  public draw(f: Frame): void {
    const { pen, s, t } = f;
    this.warnings(f);
    if (!this.kind || f.redrawing) {
      return;
    }
    const fault = this.fault(f);
    if (!(fault && fault[1] === C.red)) {
      const knob = s.num('scanBrightness');
      pen.clip(f.arc ? ARC_SCAN : ROSE_AREA).faint(Math.max(0, Math.min(1, knob)));
      pen.picture(this.canvas, `${this.kind}${this.stamp}`, 0, 0, 768, 768);
      pen.end().end();
    }
    // lower right: what the picture is
    if (this.kind === 'terrain') {
      const ahead = f.unsourced(Unsourced.TerrainAheadWarning) ? C.red : f.unsourced(Unsourced.TerrainAheadCaution) ? C.amber : null;
      pen.text('TERR', 762, 596, T.small, C.cyan, { align: 'r' });
      if (f.unsourced(Unsourced.TerrainRangeError)) {
        pen.text('TERR RNG', 762, 640, T.small, C.red, { align: 'r' });
      } else if (f.unsourced(Unsourced.TerrainTest)) {
        pen.text('TERR TST', 762, 640, T.small, C.amber, { align: 'r' });
      } else if (t.flash('AHEAD', ahead !== null)) {
        pen.text('TERR', 762, 620, T.small, ahead!, { align: 'r' }).text('AHEAD', 762, 642, T.small, ahead!, { align: 'r' });
      }
      const [least, most] = [s.num('egpwc.minElevation'), s.num('egpwc.maxElevation')];
      if (least >= 0 && most > 0) {
        pen.text(String(Math.round(most / 100 + 0.5)).padStart(3, '0'), 748, 640, T.small, C.green, { align: 'r' });
        pen.text(String(Math.floor(least / 100)).padStart(3, '0'), 748, 664, T.small, C.green, { align: 'r' });
      }
      return;
    }
    // the tilt knob of this panel cannot be turned in the cockpit model: it stands at the horizon
    pen.text('TILT', 762, 596, T.small, C.cyan, { align: 'r' });
    pen.text(this.number('L:A32NX_RADAR_MULTISCAN_AUTO') > 0 ? 'AUTO' : '0.00', 762, 618, T.small, C.cyan, { align: 'r' });
    if (fault) {
      pen.text(fault[0], 762, 642, T.small, fault[1], { align: 'r' });
    }
  }

  private fault(f: Frame): [string, string] | null {
    const list: [Unsourced, string, string][] = [
      [Unsourced.RadarTransceiver, 'WXR RT', C.red],
      [Unsourced.RadarAntenna, 'WXR ANT', C.red],
      [Unsourced.RadarControl, 'WXR CTL', C.red],
      [Unsourced.RadarRange, 'WXR RNG', C.red],
      [Unsourced.RadarWeak, 'WXR WEAK', C.amber],
      [Unsourced.RadarAttitude, 'WXR ATT', C.amber],
      [Unsourced.RadarStabilisation, 'WXR STAB', C.amber],
    ];
    const hit = list.find(([state]) => f.unsourced(state));
    return hit ? [hit[1], hit[2]] : null;
  }

  /** Predicted windshear ahead: red and black bars between two yellow lines. */
  private warnings(f: Frame): void {
    if (f.plan || !(f.unsourced(Unsourced.WindshearCaution) || f.unsourced(Unsourced.WindshearWarning)) || f.range > 10) {
      return;
    }
    const { pen } = f;
    const scale = f.r / (f.arc ? f.range : f.range / 2);
    const from = 1.6 * scale;
    const to = 2.6 * scale;
    const spot = (degrees: number, r: number): [number, number] => [X + r * Math.sin((degrees * Math.PI) / 180), f.y - r * Math.cos((degrees * Math.PI) / 180)];
    pen.line(poly([...spot(-12, from), ...spot(-12, f.r)]) + poly([...spot(10, from), ...spot(10, f.r)]), C.yellow, 2.7);
    for (let k = 0; k < 5; k++) {
      const a = from + ((to - from) * k) / 5;
      const b = from + ((to - from) * (k + 1)) / 5;
      pen.fill(`M${spot(-12, a)}A${a} ${a} 0 0 1 ${spot(10, a)}L${spot(10, b)}A${b} ${b} 0 0 0 ${spot(-12, b)}Z`, k % 2 ? C.black : C.red);
    }
  }
}
