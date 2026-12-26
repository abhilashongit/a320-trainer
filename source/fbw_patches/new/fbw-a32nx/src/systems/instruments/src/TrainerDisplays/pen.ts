// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: the drawing tool behind the redrawn PFD and ND.
//
// A display describes its picture with the calls below. Nothing is painted while it does: the calls are noted down,
// and the canvas is only touched when the finished list differs from the one already on the glass. A picture that
// stands still therefore costs next to nothing, however often the display is asked for it.

import { ADVANCE, CENTRE, GLYPHS, INK_LEFT, INK_RIGHT, STROKE, UNIT } from './glyphs';
import { C } from './palette';

export type Align = 'l' | 'm' | 'r';

interface Mark {
  /** What to do: stroke, fill, text, clip, save, restore, move, turn, scale, picture. */
  op: 's' | 'f' | 't' | 'c' | '(' | ')' | 'm' | 'r' | 'i' | 'a';
  key: string;
  path?: string;
  colour?: string;
  width?: number;
  x?: number;
  y?: number;
  size?: number;
  dash?: number[];
  image?: CanvasImageSource;
  w?: number;
  h?: number;
}

export interface TextOptions {
  align?: Align;
  /** Width of the dark rim, for letters in front of the horizon or the map. */
  rim?: number;
  /** Letter spacing as a share of the normal one. */
  tight?: number;
  /** Line weight as a share of the normal one. */
  weight?: number;
}

const paths = new Map<string, Path2D>();
const words = new Map<string, Path2D>();

const pathOf = (d: string): Path2D => {
  let p = paths.get(d);
  if (!p) {
    // shapes that change every frame would fill the store: start again when it has grown
    if (paths.size > 900) {
      paths.clear();
    }
    p = new Path2D(d);
    paths.set(d, p);
  }
  return p;
};

const wordOf = (text: string, tight: number): Path2D => {
  const key = `${tight}|${text}`;
  let p = words.get(key);
  if (!p) {
    if (words.size > 900) {
      words.clear();
    }
    p = new Path2D();
    let x = 0;
    for (const ch of text) {
      const d = GLYPHS[ch];
      if (d) {
        p.addPath(pathOf(d), new DOMMatrix([1, 0, 0, 1, x, 0]));
      }
      x += ADVANCE * tight;
    }
    words.set(key, p);
  }
  return p;
};

const n = (v: number) => (Number.isFinite(v) ? Math.round(v * 200) / 200 : 0);

export class Pen {
  private marks: Mark[] = [];
  private shown: string | null = null;
  private keys: string[] = [];
  /** Words of the picture, for the tests: text, colour, x, y. */
  public words: [string, string, number, number][] = [];
  /** How often the canvas was really painted. */
  public painted = 0;
  private ox = 0;
  private oy = 0;
  private readonly stack: [number, number][] = [];

  constructor(
    private readonly ctx: CanvasRenderingContext2D,
    /** Size of the picture in the units the display draws in. */
    private readonly span: number,
  ) {}

  public begin(): void {
    this.marks = [];
    this.keys = [];
    this.words = [];
    this.ox = 0;
    this.oy = 0;
    this.stack.length = 0;
  }

  private add(mark: Mark): void {
    this.marks.push(mark);
    this.keys.push(mark.key);
  }

  /** A line along an SVG path. With a rim, a dark edge is drawn under it. */
  public line(path: string, colour: string, width = 0.56, rim = 0, dash?: number[]): this {
    if (rim > 0) {
      this.add({ op: 's', key: `s${path}${C.black}${n(width + rim)}`, path, colour: C.black, width: width + rim });
    }
    this.add({ op: 's', key: `s${path}${colour}${n(width)}${dash ?? ''}`, path, colour, width, dash });
    return this;
  }

  public fill(path: string, colour: string): this {
    this.add({ op: 'f', key: `f${path}${colour}`, path, colour });
    return this;
  }

  /**
   * Lettering in the display's stroke font. x is the left edge, the middle or the right edge of the ink and y its
   * foot; size is the height of the capitals.
   */
  public text(text: string, x: number, y: number, size: number, colour: string, o: TextOptions = {}): this {
    if (text === '') {
      return this;
    }
    const tight = o.tight ?? 1;
    const k = size / UNIT;
    const count = [...text].length;
    const run = (count - 1) * ADVANCE * tight;
    const align = o.align ?? 'l';
    const left = align === 'l' ? -INK_LEFT : align === 'r' ? -(run + INK_RIGHT) : -(run / 2 + CENTRE);
    const px = x + left * k;
    const width = STROKE * (o.weight ?? 1);
    if (o.rim) {
      const w = width + (2 * o.rim) / k;
      this.add({ op: 't', key: `t${text}${n(px)},${n(y)},${n(size)}${C.black}${n(w)}${tight}`, path: text, colour: C.black, x: px, y, size: k, width: w, w: tight });
    }
    this.add({ op: 't', key: `t${text}${n(px)},${n(y)},${n(size)}${colour}${n(width)}${tight}`, path: text, colour, x: px, y, size: k, width, w: tight });
    this.words.push([text, colour, n(x + this.ox), n(y + this.oy)]);
    return this;
  }

  /** Width of the ink of a text at a capital height. */
  public static width(text: string, size: number, tight = 1): number {
    return (([...text].length - 1) * ADVANCE * tight + INK_RIGHT - INK_LEFT) * (size / UNIT);
  }

  /** Everything until the matching end() only shows inside the path. */
  public clip(path: string): this {
    this.push();
    this.add({ op: 'c', key: `c${path}`, path });
    return this;
  }

  public push(): this {
    this.stack.push([this.ox, this.oy]);
    this.add({ op: '(', key: '(' });
    return this;
  }

  public end(): this {
    [this.ox, this.oy] = this.stack.pop() ?? [0, 0];
    this.add({ op: ')', key: ')' });
    return this;
  }

  public move(x: number, y: number): this {
    this.ox += x;
    this.oy += y;
    this.add({ op: 'm', key: `m${n(x)},${n(y)}`, x, y });
    return this;
  }

  /** Turn by degrees, clockwise, around a point. */
  public turn(degrees: number, x = 0, y = 0): this {
    this.add({ op: 'r', key: `r${n(degrees)},${n(x)},${n(y)}`, size: degrees, x, y });
    return this;
  }

  /** Strength of everything that follows, until end(). */
  public faint(alpha: number): this {
    this.push();
    this.add({ op: 'a', key: `a${n(alpha)}`, size: alpha });
    return this;
  }

  /** A ready picture. stamp changes when its content does. */
  public picture(image: CanvasImageSource, stamp: string, x: number, y: number, w: number, h: number): this {
    this.add({ op: 'i', key: `i${stamp}${n(x)},${n(y)},${n(w)},${n(h)}`, image, x, y, w, h });
    return this;
  }

  /** Paint the picture, if it is not on the glass already. */
  public finish(): boolean {
    const next = this.keys.join('\n');
    const canvas = this.ctx.canvas;
    const size = `${canvas.width}|`;
    if (this.shown === size + next) {
      return false;
    }
    this.shown = size + next;
    this.painted++;
    const c = this.ctx;
    const k = canvas.width / this.span;
    c.setTransform(k, 0, 0, k, 0, 0);
    c.globalAlpha = 1;
    c.fillStyle = C.black;
    c.fillRect(0, 0, this.span, this.span);
    c.lineCap = 'round';
    c.lineJoin = 'round';
    let depth = 0;
    for (const m of this.marks) {
      switch (m.op) {
        case 's':
          c.strokeStyle = m.colour!;
          c.lineWidth = m.width!;
          if (m.dash) {
            c.setLineDash(m.dash);
            c.lineCap = 'butt';
          }
          c.stroke(pathOf(m.path!));
          if (m.dash) {
            c.setLineDash([]);
            c.lineCap = 'round';
          }
          break;
        case 'f':
          c.fillStyle = m.colour!;
          c.fill(pathOf(m.path!), 'evenodd');
          break;
        case 't':
          c.save();
          c.translate(m.x!, m.y!);
          c.scale(m.size!, m.size!);
          c.strokeStyle = m.colour!;
          c.lineWidth = m.width!;
          c.stroke(wordOf(m.path!, m.w!));
          c.restore();
          break;
        case 'c':
          c.clip(pathOf(m.path!));
          break;
        case '(':
          depth++;
          c.save();
          break;
        case ')':
          depth--;
          c.restore();
          break;
        case 'm':
          c.translate(m.x!, m.y!);
          break;
        case 'r':
          c.translate(m.x!, m.y!);
          c.rotate((m.size! * Math.PI) / 180);
          c.translate(-m.x!, -m.y!);
          break;
        case 'a':
          c.globalAlpha *= m.size!;
          break;
        case 'i':
          c.imageSmoothingEnabled = false;
          c.drawImage(m.image!, m.x!, m.y!, m.w!, m.h!);
          break;
      }
    }
    while (depth-- > 0) {
      c.restore();
    }
    return true;
  }
}

/** A list of numbers as an SVG path: L-joined, closed if asked. */
export const poly = (points: number[], closed = false): string => {
  let d = '';
  for (let i = 0; i < points.length; i += 2) {
    d += `${i ? 'L' : 'M'}${n(points[i])} ${n(points[i + 1])}`;
  }
  return closed ? `${d}Z` : d;
};

export const ring = (x: number, y: number, r: number): string =>
  `M${n(x - r)} ${n(y)}a${n(r)} ${n(r)} 0 1 0 ${n(2 * r)} 0a${n(r)} ${n(r)} 0 1 0 ${n(-2 * r)} 0Z`;

export const box = (x: number, y: number, w: number, h: number): string =>
  `M${n(x)} ${n(y)}h${n(w)}v${n(h)}h${n(-w)}Z`;
