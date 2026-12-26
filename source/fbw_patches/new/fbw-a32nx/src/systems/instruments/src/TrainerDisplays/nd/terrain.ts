// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: real terrain for the ND's EGPWS picture (tools/make_terrain.py), loaded a tile at a time.

interface Tile {
  file: string;
  south: number;
  west: number;
  height: number;
  width: number;
  /** Samples to a degree, feet of the first step, feet to a step. */
  per: number;
  base: number;
  step: number;
  data?: Uint8ClampedArray | null;
  across?: number;
}

/** No tile, or a hole in the data. */
export const UNKNOWN = -9999;
export const WATER = -5000;

export class Ground {
  private tiles: Tile[] | null = null;
  private asked = false;
  /** Goes up whenever more terrain has arrived. */
  public version = 0;

  private async load(tile: Tile): Promise<void> {
    tile.data = null;
    try {
      const blob = await (await fetch(`terrain/${tile.file}`)).blob();
      const image = await createImageBitmap(blob, { colorSpaceConversion: 'none', premultiplyAlpha: 'none' });
      const canvas = document.createElement('canvas');
      canvas.width = image.width;
      canvas.height = image.height;
      const context = canvas.getContext('2d', { willReadFrequently: true })!;
      context.drawImage(image, 0, 0);
      const rgba = context.getImageData(0, 0, image.width, image.height).data;
      const grey = new Uint8ClampedArray(rgba.length / 4);
      for (let i = 0; i < grey.length; i++) {
        grey[i] = rgba[i * 4];
      }
      tile.across = image.width;
      tile.data = grey;
    } catch (e) {
      console.error(`terrain ${tile.file}: ${e}`);
    }
    this.version++;
  }

  /** Whether the list of tiles is there; asks for it the first time. */
  public ready(): boolean {
    if (!this.asked) {
      this.asked = true;
      fetch('terrain/index.json')
        .then((r) => r.json())
        .then((index) => {
          this.tiles = index.tiles;
          this.version++;
        })
        .catch(() => (this.tiles = []));
    }
    return this.tiles !== null;
  }

  private last: Tile | null = null;

  /** Terrain height in feet. */
  public height(lat: number, long: number): number {
    const inside = (t: Tile) => lat >= t.south && lat < t.south + t.height && long >= t.west && long < t.west + t.width;
    // the fine tile comes first in the list; it only counts while the last one used is not a finer one
    let tile = this.last && inside(this.last) && this.last.per > 100 ? this.last : null;
    if (!tile) {
      tile = this.tiles?.find(inside) ?? null;
      this.last = tile;
    }
    if (!tile) {
      return Math.abs(lat) > 85 ? UNKNOWN : WATER;
    }
    if (tile.data === undefined) {
      void this.load(tile);
    }
    if (!tile.data) {
      return UNKNOWN;
    }
    const x = Math.floor((long - tile.west) * tile.per);
    const y = Math.floor((tile.south + tile.height - lat) * tile.per);
    const v = tile.data[Math.min(y, tile.height * tile.per - 1) * tile.across! + x];
    return v === 0 ? WATER : v === 255 ? UNKNOWN : tile.base + (v - 1) * tile.step;
  }

  /** Whether every tile asked for so far has arrived. */
  public settled(): boolean {
    return this.tiles !== null && !this.tiles.some((t) => t.data === null);
  }
}
