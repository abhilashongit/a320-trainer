// A320 Trainer navigation database: free or Navigraph data prepared by tools/navdata.py, plus the fixes and
// terminal procedures of the imported SimBrief flight plan. SPDX-License-Identifier: GPL-3.0

/* eslint-disable class-methods-use-this */

import { Coordinates, distanceTo, placeBearingDistance } from 'msfs-geo';

import { DataInterface } from '../../../shared/DataInterface';
import { Airport } from '../../../shared/types/Airport';
import { Airway, AirwayDirection, AirwayLevel } from '../../../shared/types/Airway';
import { Approach, ApproachType, LevelOfService } from '../../../shared/types/Approach';
import { Arrival } from '../../../shared/types/Arrival';
import { AirportCommunication, CommunicationType } from '../../../shared/types/Communication';
import { DatabaseIdent } from '../../../shared/types/DatabaseIdent';
import { Departure } from '../../../shared/types/Departure';
import { Gate } from '../../../shared/types/Gate';
import { IlsNavaid } from '../../../shared/types/IlsNavaid';
import { LsCategory } from '../../../shared/types/Common';
import { Marker } from '../../../shared/types/Marker';
import { NdbClass, NdbNavaid } from '../../../shared/types/NdbNavaid';
import { ApproachWaypointDescriptor, LegType, ProcedureLeg, TurnDirection } from '../../../shared/types/ProcedureLeg';
import { Runway, RunwayDesignator, RunwaySurfaceType } from '../../../shared/types/Runway';
import { AirportSubsectionCode, EnrouteSubsectionCode, NavaidSubsectionCode, SectionCode } from '../../../shared/types/SectionCode';
import { VhfNavaid, VhfNavaidType, VorClass } from '../../../shared/types/VhfNavaid';
import { Waypoint, WaypointArea } from '../../../shared/types/Waypoint';
import { Fix } from '../../../shared';
import {
  NearbyFacility,
  NearbyFacilityMonitor,
  NearbyFacilityMonitorAddedCallback,
  NearbyFacilityMonitorRemovedCallback,
  NearbyFacilityType,
} from '../../NearbyFacilityMonitor';

type AirportRow = {
  n: string;
  y: number;
  x: number;
  e: number;
  m: number;
  r: string;
  t: number;
  rw: any[][];
  ls: any[][];
  f: any[][];
  ta?: number;
  tl?: number;
  sl?: number;
  sla?: number;
};

/** [ident, lat, lon, region] */
type FixRow = [string, number, number, string, string?];

const norm = (a: number) => ((a % 360) + 360) % 360;
const M_PER_NM = 1852;

export class TrainerBackend implements DataInterface {
  private static instance?: TrainerBackend;

  private airports: Record<string, AirportRow> = {};
  private alias: Record<string, string> = {};
  private vhf = new Map<string, any[][]>();
  private ndb = new Map<string, any[][]>();
  private vhfAll: any[][] = [];
  private ndbAll: any[][] = [];
  private fixes = new Map<string, FixRow[]>();
  private fixGrid = new Map<string, FixRow[]>();
  private airportGrid = new Map<string, string[]>();
  private airways: Record<string, any[][]> = {};
  private ident: any = {};
  private procedureIndex: string[] = [];
  private procedureFiles = new Map<string, Promise<any>>();
  /** from the imported SimBrief plan */
  private overlayAirways: Record<string, any[][]> = {};
  private overlayProcedures: Record<string, { sids: any[]; stars: any[] }> = {};
  private ready: Promise<void>;

  constructor(private readonly root = 'navdata') {
    this.ready = this.load();
    TrainerBackend.instance = this;
  }

  static get current(): TrainerBackend | undefined {
    return TrainerBackend.instance;
  }

  private async json(name: string): Promise<any> {
    const response = await fetch(`${this.root}/${name}`);
    if (!response.ok) {
      throw new Error(`navigation data ${name}: ${response.status}`);
    }
    return response.json();
  }

  private async load(): Promise<void> {
    const [airports, navaids, fixes, airways, ident, procedures] = await Promise.all([
      this.json('airports.json'),
      this.json('navaids.json'),
      this.json('fixes.json'),
      this.json('airways.json'),
      this.json('ident.json'),
      this.json('procedures/index.json').catch(() => []),
    ]);
    this.airports = airports.airports;
    this.alias = airports.alias;
    this.airways = airways;
    this.ident = ident;
    this.procedureIndex = procedures;
    this.vhfAll = navaids.vhf;
    this.ndbAll = navaids.ndb;
    navaids.vhf.forEach((v: any[], i: number) => {
      v[11] = i;
      TrainerBackend.push(this.vhf, v[0], v);
    });
    navaids.ndb.forEach((n: any[], i: number) => {
      n[8] = i;
      TrainerBackend.push(this.ndb, n[0], n);
    });
    for (const f of fixes as FixRow[]) {
      this.addFix(f);
    }
    for (const [code, a] of Object.entries(this.airports)) {
      TrainerBackend.push(this.airportGrid, TrainerBackend.cell(a.y, a.x), code);
    }
  }

  private static push<T>(map: Map<string, T[]>, key: string, value: T): void {
    const list = map.get(key);
    if (list) {
      list.push(value);
    } else {
      map.set(key, [value]);
    }
  }

  private static cell(lat: number, lon: number): string {
    return `${Math.floor(lat)}:${Math.floor(((lon + 540) % 360) - 180)}`;
  }

  private addFix(row: FixRow): void {
    TrainerBackend.push(this.fixes, row[0], row);
    TrainerBackend.push(this.fixGrid, TrainerBackend.cell(row[1], row[2]), row);
  }

  private code(ident: string): string | undefined {
    const key = ident.trim().toUpperCase();
    if (this.airports[key]) {
      return key;
    }
    return this.airports[this.alias[key]] ? key : undefined;
  }

  private row(code: string): AirportRow | undefined {
    return this.airports[code] ?? this.airports[this.alias[code]];
  }

  private regionNear(lat: number, lon: number): string {
    let best = 'ZZ';
    let bestDistance = Infinity;
    for (let ring = 1; ring <= 6 && bestDistance === Infinity; ring += 2) {
      for (let i = -ring; i <= ring; i++) {
        for (let j = -ring; j <= ring; j++) {
          for (const code of this.airportGrid.get(TrainerBackend.cell(lat + i, lon + j)) ?? []) {
            const a = this.airports[code];
            const d = (a.y - lat) ** 2 + ((a.x - lon) * Math.cos((lat * Math.PI) / 180)) ** 2;
            if (d < bestDistance) {
              bestDistance = d;
              best = a.r;
            }
          }
        }
      }
    }
    return best;
  }

  // ------------------------------------------------------------------ objects

  private airport(code: string): Airport {
    const a = this.row(code)!;
    const longest = a.rw.reduce((m, r) => Math.max(m, r[5]), 0);
    return {
      databaseId: `A${a.r}${code}`,
      sectionCode: SectionCode.Airport,
      subSectionCode: AirportSubsectionCode.ReferencePoints,
      area: WaypointArea.Terminal,
      ident: code,
      airportIdent: code,
      icaoCode: a.r,
      name: a.n.toUpperCase(),
      location: { lat: a.y, long: a.x, alt: a.e },
      longestRunwayLength: longest,
      longestRunwaySurfaceType: a.rw.some((r) => r[8]) ? RunwaySurfaceType.Hard : RunwaySurfaceType.Soft,
      transitionAltitude: a.ta || undefined,
      transitionLevel: a.tl ? Math.round(a.tl / 100) : undefined,
      speedLimit: a.sl || undefined,
      speedLimitAltitude: a.sla || undefined,
      magVar: a.m,
    };
  }

  private runwayList(code: string): Runway[] {
    const a = this.row(code);
    if (!a) {
      return [];
    }
    return a.rw.map((r) => {
      const [name, lat, lon, elevation, bearing, length, width, displaced, hard] = r;
      const number = parseInt(name, 10);
      const designator =
        { L: RunwayDesignator.Left, R: RunwayDesignator.Right, C: RunwayDesignator.Centre }[name.slice(2) as 'L'] ??
        RunwayDesignator.None;
      const start = { lat, long: lon };
      const threshold = displaced > 0 ? placeBearingDistance(start, bearing, displaced / M_PER_NM) : start;
      const opposite = a.rw.find((o) => o !== r && Math.abs(norm(o[4] - bearing) - 180) < 3 && o[5] === length);
      const gradient = opposite ? (Math.atan2((opposite[3] - elevation) * 0.3048, length) * 180) / Math.PI : 0;
      const ls = a.ls.find((l) => l[0] === name);
      const location = { lat: threshold.lat, long: threshold.long, alt: elevation };
      return {
        sectionCode: SectionCode.Airport,
        subSectionCode: AirportSubsectionCode.Runways,
        databaseId: `R${a.r}${code}${name}`,
        icaoCode: a.r,
        ident: `${code}${name}`,
        airportIdent: code,
        area: WaypointArea.Terminal,
        number,
        designator,
        location,
        thresholdLocation: location,
        startLocation: start,
        bearing,
        magneticBearing: norm(bearing - a.m),
        magVar: a.m,
        gradient,
        thresholdCrossingHeight: elevation + 50,
        length,
        width,
        lsIdent: ls ? ls[1] : '',
        lsFrequencyChannel: ls ? ls[2] : undefined,
        lsCategory: ls ? this.category(ls[3]) : LsCategory.None,
        surfaceType: hard ? RunwaySurfaceType.Hard : RunwaySurfaceType.Soft,
      } as Runway;
    });
  }

  private category(value: number): LsCategory {
    return [LsCategory.LocOnly, LsCategory.LocOnly, LsCategory.Category1, LsCategory.Category2, LsCategory.Category3][value] ?? LsCategory.Category1;
  }

  private ilsList(code: string): IlsNavaid[] {
    const a = this.row(code);
    if (!a) {
      return [];
    }
    return a.ls.map((l) => {
      const [, ident, frequency, category, lat, lon, bearing, angle, gsLat, gsLon, gsAlt, dLat, dLon, dAlt] = l;
      return {
        sectionCode: SectionCode.Airport,
        subSectionCode: AirportSubsectionCode.LocalizerGlideSlope,
        databaseId: `V${a.r}${code}${ident}`,
        icaoCode: a.r,
        ident,
        airportIdent: code,
        frequency,
        category: this.category(category),
        locLocation: { lat, long: lon },
        locBearing: norm(bearing - a.m),
        stationDeclination: a.m,
        gsSlope: angle ? -angle : undefined,
        gsLocation: angle ? { lat: gsLat, long: gsLon, alt: gsAlt } : undefined,
        dmeLocation: dLat ? { lat: dLat, long: dLon, alt: dAlt } : undefined,
        trueReferenced: false,
      } as IlsNavaid;
    });
  }

  private vhfObject(v: any[]): VhfNavaid {
    const [ident, name, kind, lat, lon, elevation, frequency, range, declination, , region, index] = v;
    const type =
      [VhfNavaidType.Unknown, VhfNavaidType.Vor, VhfNavaidType.VorDme, VhfNavaidType.Dme, VhfNavaidType.Tacan, VhfNavaidType.Vortac][kind] ??
      VhfNavaidType.Unknown;
    return {
      sectionCode: SectionCode.Navaid,
      subSectionCode: NavaidSubsectionCode.VhfNavaid,
      databaseId: `V${region}    ${ident} ${index}`,
      icaoCode: region,
      ident,
      name: String(name).toUpperCase(),
      area: WaypointArea.Enroute,
      location: { lat, long: lon },
      frequency,
      figureOfMerit: range > 130 ? 3 : range > 70 ? 2 : range > 25 ? 1 : 0,
      range,
      stationDeclination: declination,
      trueReferenced: false,
      dmeLocation: kind !== 1 ? { lat, long: lon, alt: elevation } : undefined,
      type,
      class: range > 100 ? VorClass.HighAlt : range > 40 ? VorClass.LowAlt : VorClass.Terminal,
    } as VhfNavaid;
  }

  private ndbObject(n: any[]): NdbNavaid {
    const [ident, name, lat, lon, frequency, range, , region, index] = n;
    return {
      sectionCode: SectionCode.Navaid,
      subSectionCode: NavaidSubsectionCode.NdbNavaid,
      databaseId: `N${region}    ${ident} ${index}`,
      icaoCode: region,
      ident,
      name: String(name).toUpperCase(),
      area: WaypointArea.Enroute,
      location: { lat, long: lon },
      frequency,
      class: range > 75 ? NdbClass.High : range > 35 ? NdbClass.Normal : NdbClass.Low,
      bfoOperation: false,
    } as NdbNavaid;
  }

  private waypoint(row: FixRow, airportIdent?: string): Waypoint {
    const [ident, lat, lon, region] = row;
    const databaseId = `W${region}${airportIdent ?? '    '}${ident} ${lat.toFixed(3)} ${lon.toFixed(3)}`;
    const base = { databaseId, icaoCode: region, ident, name: ident, location: { lat, long: lon } };
    return airportIdent
      ? ({
          ...base,
          sectionCode: SectionCode.Airport,
          subSectionCode: AirportSubsectionCode.TerminalWaypoints,
          area: WaypointArea.Terminal,
          airportIdent,
        } as Waypoint)
      : ({
          ...base,
          sectionCode: SectionCode.Enroute,
          subSectionCode: EnrouteSubsectionCode.Waypoints,
          area: WaypointArea.Enroute,
        } as Waypoint);
  }

  /** The database object a procedure or airway means by an identifier at a place. */
  private fixAt(ident: string, lat: number, lon: number, region?: string): Fix {
    const here = { lat, long: lon };
    const near = (list: any[][] | undefined, y: number, x: number) =>
      list?.find((i) => distanceTo(here, { lat: i[y], long: i[x] }) < 1);
    const v = near(this.vhf.get(ident), 3, 4);
    if (v) {
      return this.vhfObject(v);
    }
    const n = near(this.ndb.get(ident), 2, 3);
    if (n) {
      return this.ndbObject(n);
    }
    let w = this.fixes.get(ident)?.find((f) => distanceTo(here, { lat: f[1], long: f[2] }) < 1);
    if (!w) {
      w = [ident, lat, lon, region || this.regionNear(lat, lon)];
      this.addFix(w);
    }
    return this.waypoint(w);
  }

  private static withDistance<T extends { location: Coordinates; distance?: number }>(list: T[], ppos?: Coordinates): T[] {
    if (ppos) {
      list.forEach((i) => (i.distance = distanceTo(ppos, i.location)));
      list.sort((a, b) => a.distance! - b.distance!);
    }
    return list;
  }

  // ------------------------------------------------------------------ DataInterface

  async getDatabaseIdent(): Promise<DatabaseIdent> {
    await this.ready;
    return {
      provider: this.ident.provider,
      airacCycle: this.ident.cycle,
      effectiveFrom: this.ident.from || new Date().toISOString().slice(0, 10),
      effectiveTo: this.ident.to || new Date(Date.now() + 28 * 86400000).toISOString().slice(0, 10),
    };
  }

  async getAirports(idents: string[]): Promise<Airport[]> {
    await this.ready;
    return idents.map((i) => this.code(i)).filter((c): c is string => !!c).map((c) => this.airport(c));
  }

  async getRunways(airportIdentifier: string): Promise<Runway[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    return code ? this.runwayList(code) : [];
  }

  async getGates(_airportIdentifier: string): Promise<Gate[]> {
    return [];
  }

  async getHolds(_airportIdentifier: string): Promise<ProcedureLeg[]> {
    return [];
  }

  async getWaypointsAtAirport(airportIdentifier: string): Promise<Waypoint[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    const a = code && this.row(code);
    if (!a) {
      return [];
    }
    const out: Waypoint[] = [];
    for (let i = -1; i <= 1; i++) {
      for (let j = -1; j <= 1; j++) {
        for (const f of this.fixGrid.get(TrainerBackend.cell(a.y + i, a.x + j)) ?? []) {
          if (distanceTo({ lat: a.y, long: a.x }, { lat: f[1], long: f[2] }) < 30) {
            out.push(this.waypoint(f));
          }
        }
      }
    }
    return out;
  }

  async getNdbsAtAirport(airportIdentifier: string): Promise<NdbNavaid[]> {
    await this.ready;
    return this.ndbAll.filter((n) => n[6] === airportIdentifier).map((n) => this.ndbObject(n));
  }

  async getIlsAtAirport(airportIdentifier: string, ident?: string, _lsIcaoCode?: string): Promise<IlsNavaid[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    return code ? this.ilsList(code).filter((l) => !ident || l.ident === ident) : [];
  }

  async getCommunicationsAtAirport(airportIdentifier: string): Promise<AirportCommunication[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    const a = code && this.row(code);
    if (!a) {
      return [];
    }
    const types: Record<string, CommunicationType> = {
      ATIS: CommunicationType.Atis,
      TWR: CommunicationType.Tower,
      GND: CommunicationType.GroundControl,
      APP: CommunicationType.ApproachControl,
      DEP: CommunicationType.DepartureControl,
      DEL: CommunicationType.ClearanceDelivery,
      CTAF: CommunicationType.Unicom,
    };
    return a.f.map(
      (f) =>
        ({
          name: f[1],
          frequency: f[2],
          type: types[f[0]] ?? CommunicationType.Unknown,
          sectorisation: '',
          location: { lat: a.y, long: a.x },
        }) as unknown as AirportCommunication,
    );
  }

  async getLsMarkers(_airport: string, _runway: string, _ls: string): Promise<Marker[]> {
    return [];
  }

  async getWaypoints(idents: string[], ppos?: Coordinates, icaoCode?: string): Promise<Waypoint[]> {
    await this.ready;
    const out = idents.flatMap((i) => this.fixes.get(i) ?? []).filter((f) => !icaoCode || f[3] === icaoCode);
    return TrainerBackend.withDistance(out.map((f) => this.waypoint(f)), ppos);
  }

  async getNdbNavaids(idents: string[], ppos?: Coordinates, icaoCode?: string): Promise<NdbNavaid[]> {
    await this.ready;
    const out = idents.flatMap((i) => this.ndb.get(i) ?? []).filter((n) => !icaoCode || n[7] === icaoCode);
    return TrainerBackend.withDistance(out.map((n) => this.ndbObject(n)), ppos);
  }

  async getVhfNavaids(idents: string[], ppos?: Coordinates, icaoCode?: string): Promise<VhfNavaid[]> {
    await this.ready;
    const out = idents.flatMap((i) => this.vhf.get(i) ?? []).filter((v) => !icaoCode || v[10] === icaoCode);
    return TrainerBackend.withDistance(out.map((v) => this.vhfObject(v)), ppos);
  }

  async getIlsNavaids(idents: string[], ppos?: Coordinates, icaoCode?: string, airportIdent?: string): Promise<IlsNavaid[]> {
    await this.ready;
    const out: IlsNavaid[] = [];
    const codes = airportIdent ? [airportIdent] : Object.keys(this.airports).filter((c) => this.airports[c].ls.some((l) => idents.includes(l[1])));
    for (const code of codes) {
      out.push(...this.ilsList(code).filter((l) => idents.includes(l.ident) && (!icaoCode || l.icaoCode === icaoCode)));
    }
    if (ppos) {
      out.sort((a, b) => distanceTo(ppos, a.locLocation) - distanceTo(ppos, b.locLocation));
    }
    return out;
  }

  async getFixes(idents: string[], ppos?: Coordinates, icaoCode?: string): Promise<Fix[]> {
    const [w, n, v] = await Promise.all([
      this.getWaypoints(idents, undefined, icaoCode),
      this.getNdbNavaids(idents, undefined, icaoCode),
      this.getVhfNavaids(idents, undefined, icaoCode),
    ]);
    return TrainerBackend.withDistance<any>([...w, ...n, ...v], ppos);
  }

  private airwayObject(name: string, chain: any[], index: number): Airway {
    const [level, ...nodes] = chain;
    return {
      databaseId: `E    ${name} ${index}`,
      ident: name,
      level: level === 3 ? AirwayLevel.Both : level === 1 ? AirwayLevel.High : AirwayLevel.Low,
      direction: AirwayDirection.Either,
      fixes: nodes.map((n: any[]) => this.fixAt(n[0], n[1], n[2]) as Waypoint),
    };
  }

  private chainsOf(name: string): any[][] {
    return [...(this.overlayAirways[name] ?? []), ...(this.airways[name] ?? [])];
  }

  async getAirways(idents: string[]): Promise<Airway[]> {
    await this.ready;
    return idents.flatMap((name) => this.chainsOf(name).map((c, i) => this.airwayObject(name, c, i)));
  }

  async getAirwayByFix(ident: string, icaoCode: string, airwayIdent: string): Promise<Airway[]> {
    await this.ready;
    return this.chainsOf(airwayIdent)
      .map((c, i) => ({ c, i }))
      .filter(({ c }) => c.slice(1).some((n: any[]) => n[0] === ident))
      .map(({ c, i }) => this.airwayObject(airwayIdent, c, i))
      .filter((a) => a.fixes.some((f) => f.ident === ident && (!icaoCode || f.icaoCode === icaoCode)));
  }

  async getVhfNavaidFromId(databaseId: string): Promise<VhfNavaid> {
    await this.ready;
    const v = this.vhfAll[Number(databaseId.split(' ').pop())];
    if (!v) {
      throw new Error(`Unknown navaid ${databaseId}`);
    }
    return this.vhfObject(v);
  }

  createNearbyFacilityMonitor(type: NearbyFacilityType): NearbyFacilityMonitor {
    return new TrainerNearbyMonitor(type, (lat, lon, radius, max) => this.nearby(type, lat, lon, radius, max), this.ready);
  }

  private nearby(type: NearbyFacilityType, lat: number, lon: number, radius: number, max: number): NearbyFacility[] {
    const here = { lat, long: lon };
    const found: [number, () => NearbyFacility][] = [];
    const consider = (y: number, x: number, make: () => NearbyFacility) => {
      if (Math.abs(y - lat) * 60 > radius) {
        return;
      }
      const d = distanceTo(here, { lat: y, long: x });
      if (d <= radius) {
        found.push([d, make]);
      }
    };
    const facility = (kind: NearbyFacilityType, item: any, extra: object = {}): NearbyFacility => ({
      type: kind,
      ident: item.ident,
      databaseId: item.databaseId,
      sectionCode: item.sectionCode,
      location: item.location,
      ...extra,
    });
    if (type & NearbyFacilityType.VhfNavaid) {
      for (const v of this.vhfAll) {
        consider(v[3], v[4], () => {
          const o = this.vhfObject(v);
          return facility(NearbyFacilityType.VhfNavaid, o, { vhfType: o.type, vhfClass: o.class });
        });
      }
    }
    if (type & NearbyFacilityType.NdbNavaid) {
      for (const n of this.ndbAll) {
        consider(n[2], n[3], () => facility(NearbyFacilityType.NdbNavaid, this.ndbObject(n)));
      }
    }
    if (type & NearbyFacilityType.Airport) {
      for (const [code, a] of Object.entries(this.airports)) {
        if (a.t > 0) {
          consider(a.y, a.x, () => facility(NearbyFacilityType.Airport, this.airport(code), { magVar: a.m }));
        }
      }
    }
    if (type & NearbyFacilityType.Waypoint) {
      const reach = Math.min(Math.ceil(radius / 60) + 1, 6);
      for (let i = -reach; i <= reach; i++) {
        for (let j = -reach * 2; j <= reach * 2; j++) {
          for (const f of this.fixGrid.get(TrainerBackend.cell(lat + i, lon + j)) ?? []) {
            consider(f[1], f[2], () => facility(NearbyFacilityType.Waypoint, this.waypoint(f)));
          }
        }
      }
    }
    return found
      .sort((a, b) => a[0] - b[0])
      .slice(0, max)
      .map(([, make]) => make());
  }

  // ------------------------------------------------------------------ terminal procedures

  private async published(code: string): Promise<{ sids?: any[]; stars?: any[]; apps?: any[] }> {
    await this.ready;
    const prefix = code.slice(0, 2);
    if (!this.procedureIndex.includes(prefix)) {
      return {};
    }
    let file = this.procedureFiles.get(prefix);
    if (!file) {
      file = this.json(`procedures/${prefix}.json`);
      this.procedureFiles.set(prefix, file);
    }
    return (await file)[code] ?? {};
  }

  private procedureFix(f: any[], code: string): Fix {
    const [ident, lat, lon, region] = f;
    const runway = /^RW(\d\d[LCR]?)$/.exec(ident);
    if (runway) {
      const r = this.runwayList(code).find((x) => x.ident === `${code}${runway[1]}`);
      if (r) {
        return r;
      }
    }
    if (ident === code) {
      return this.airport(code);
    }
    return this.fixAt(ident, lat, lon, region);
  }

  private legs(list: any[], procedureIdent: string, code: string): ProcedureLeg[] {
    const magVar = this.row(code)!.m;
    const level = (v: any) => (typeof v === 'string' && v.startsWith('FL') ? parseInt(v.slice(2), 10) * 100 : v === null || v === '' ? undefined : Number(v));
    return list.map(
      (l) =>
        ({
          procedureIdent,
          type: l.t as LegType,
          overfly: !!l.ov,
          waypoint: l.f ? this.procedureFix(l.f, code) : undefined,
          recommendedNavaid: l.nav ? this.procedureFix(l.nav, code) : undefined,
          arcCentreFix: l.arc ? this.procedureFix(l.arc, code) : undefined,
          arcRadius: l.r,
          rho: l.rho,
          theta: l.th,
          course: l.c,
          length: l.d,
          lengthTime: l.tm,
          verticalAngle: l.va,
          rnp: l.rnp,
          transitionAltitude: l.ta,
          altitudeDescriptor: l.alt ? l.alt[0] : undefined,
          altitude1: l.alt ? level(l.alt[1]) : undefined,
          altitude2: l.alt ? level(l.alt[2]) : undefined,
          speed: l.spd ? l.spd[1] : undefined,
          speedDescriptor: l.spd ? l.spd[0] : undefined,
          turnDirection: l.turn as TurnDirection | undefined,
          approachWaypointDescriptor: l.desc,
          magVar,
        }) as unknown as ProcedureLeg,
    );
  }

  private async terminal(airportIdentifier: string, kind: 'sids' | 'stars'): Promise<any[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    if (!code) {
      return [];
    }
    const published = (await this.published(code))[kind] ?? [];
    const imported = (this.overlayProcedures[code]?.[kind] ?? []).filter((p) => !published.some((q: any) => q.i === p.i));
    const a = this.row(code)!;
    return [...published, ...imported].map((p: any) => {
      const transition = (t: any, group: string) => ({
        databaseId: `P${a.r}${code}${p.i}${group}${t.i}`,
        ident: t.i,
        legs: this.legs(t.l, p.i, code),
      });
      return {
        databaseId: `P${a.r}${code}${kind}${p.i}`,
        icaoCode: a.r,
        ident: p.i,
        sectionCode: SectionCode.Airport,
        subSectionCode: kind === 'sids' ? AirportSubsectionCode.SIDs : AirportSubsectionCode.STARs,
        authorisationRequired: false,
        runwayTransitions: p.rt.map((t: any) => transition(t, 'R')),
        commonLegs: this.legs(p.c, p.i, code),
        enrouteTransitions: p.et.map((t: any) => transition(t, 'E')),
      };
    });
  }

  async getDepartures(airportIdentifier: string): Promise<Departure[]> {
    return this.terminal(airportIdentifier, 'sids') as Promise<Departure[]>;
  }

  async getArrivals(airportIdentifier: string): Promise<Arrival[]> {
    return this.terminal(airportIdentifier, 'stars') as Promise<Arrival[]>;
  }

  async getApproaches(airportIdentifier: string): Promise<Approach[]> {
    await this.ready;
    const code = this.code(airportIdentifier);
    if (!code) {
      return [];
    }
    const published = (await this.published(code)).apps ?? [];
    if (!published.length) {
      return this.runwayApproaches(code);
    }
    const a = this.row(code)!;
    const kinds: Record<string, ApproachType> = {
      B: ApproachType.LocBackcourse, D: ApproachType.VorDme, F: ApproachType.Fms, G: ApproachType.Igs, I: ApproachType.Ils,
      J: ApproachType.Gls, L: ApproachType.Loc, M: ApproachType.Mls, N: ApproachType.Ndb, P: ApproachType.Gps,
      Q: ApproachType.NdbDme, R: ApproachType.Rnav, H: ApproachType.Rnav, S: ApproachType.Vortac, T: ApproachType.Tacan,
      U: ApproachType.Sdf, V: ApproachType.Vor, X: ApproachType.Lda,
    };
    return published.map((p: any) => {
      const runway = this.runwayList(code).find((r) => r.ident === p.rwy);
      return {
        databaseId: `P${a.r}${code}${p.i}`,
        icaoCode: a.r,
        ident: p.i,
        sectionCode: SectionCode.Airport,
        subSectionCode: AirportSubsectionCode.ApproachProcedures,
        runwayIdent: p.rwy,
        runwayNumber: runway?.number ?? 0,
        runwayDesignator: runway?.designator ?? RunwayDesignator.None,
        multipleIndicator: p.suffix,
        type: kinds[p.type] ?? ApproachType.Unknown,
        authorisationRequired: p.type === 'H',
        missedApproachAuthorisationRequired: false,
        transitions: p.tr.map((t: any) => ({ databaseId: `P${a.r}${code}${p.i}${t.i}`, ident: t.i, legs: this.legs(t.l, p.i, code) })),
        legs: this.legs(p.legs, p.i, code),
        missedLegs: this.legs(p.missed, p.i, code),
      } as Approach;
    });
  }

  /**
   * Where the data has no charted approaches: a straight-in approach to each runway built from the runway and
   * its localizer. It is not a published procedure.
   */
  private runwayApproaches(code: string): Approach[] {
    const a = this.row(code)!;
    const perMile = 318.4; // feet gained per nautical mile on a 3 degree path
    return this.runwayList(code)
      .filter((r) => r.length > 900)
      .map((r) => {
        const ils = a.ls.find((l) => l[0] === r.ident.slice(4));
        const name = r.ident.slice(4);
        const kind = ils ? (ils[7] ? 'I' : 'L') : 'R';
        const ident = `${kind}${name}`;
        const elevation = r.thresholdLocation.alt!;
        const course = norm(r.magneticBearing);
        const finalAltitude = Math.ceil((elevation + 2000) / 100) * 100;
        const intermediateAltitude = Math.ceil((elevation + 3000) / 100) * 100;
        const finalDistance = (finalAltitude - elevation - 50) / perMile;
        const point = (prefix: string, miles: number) => {
          const p = placeBearingDistance(r.thresholdLocation, norm(r.bearing + 180), miles);
          return this.waypoint([`${prefix}${name}`, p.lat, p.long, a.r], code);
        };
        const base = { procedureIdent: ident, overfly: false, magVar: a.m };
        const legs = [
          { ...base, type: LegType.IF, waypoint: point('CI', finalDistance + 4), altitudeDescriptor: '+', altitude1: intermediateAltitude, approachWaypointDescriptor: ApproachWaypointDescriptor.IntermediateApproachFix },
          { ...base, type: LegType.TF, waypoint: point('FI', finalDistance), altitudeDescriptor: '+', altitude1: finalAltitude, course, approachWaypointDescriptor: ApproachWaypointDescriptor.FinalApproachFix },
          { ...base, type: LegType.CF, waypoint: r, recommendedNavaid: undefined, course, length: finalDistance, verticalAngle: -3, altitudeDescriptor: '@', altitude1: Math.round(elevation + 50), overfly: true, approachWaypointDescriptor: ApproachWaypointDescriptor.MissedApproachPoint },
        ];
        const missed = [
          { ...base, type: LegType.CA, course, altitudeDescriptor: '+', altitude1: intermediateAltitude },
          { ...base, type: LegType.VM, course, waypoint: this.airport(code) },
        ];
        return {
          databaseId: `P${a.r}${code}${ident}`,
          icaoCode: a.r,
          ident,
          sectionCode: SectionCode.Airport,
          subSectionCode: AirportSubsectionCode.ApproachProcedures,
          runwayIdent: r.ident,
          runwayNumber: r.number,
          runwayDesignator: r.designator,
          multipleIndicator: '',
          type: ils ? (ils[7] ? ApproachType.Ils : ApproachType.Loc) : ApproachType.Rnav,
          authorisationRequired: false,
          missedApproachAuthorisationRequired: false,
          levelOfService: LevelOfService.Lnav,
          transitions: [],
          legs: legs as unknown as ProcedureLeg[],
          missedLegs: missed as unknown as ProcedureLeg[],
        } as Approach;
      });
  }

  // ------------------------------------------------------------------ SimBrief

  /** Takes the fixes, airway pieces, departure and arrival of a SimBrief plan into the database. */
  async addSimbriefPlan(ofp: any): Promise<void> {
    await this.ready;
    const raw = ofp?.navlog?.fix ?? ofp?.navlog ?? [];
    const navlog: any[] = (Array.isArray(raw) ? raw : [raw]).filter((f) => f && !['TOC', 'TOD'].includes(f.ident));
    const at = (f: any) => ({ ident: String(f.ident), lat: Number(f.pos_lat), lon: Number(f.pos_long) });
    for (const f of navlog) {
      const { ident, lat, lon } = at(f);
      if (f.type === 'apt' || f.type === 'ltlg' || !Number.isFinite(lat)) {
        continue;
      }
      const here = { lat, long: lon };
      const known = [
        ...(this.fixes.get(ident) ?? []).map((r) => ({ lat: r[1], long: r[2] })),
        ...(this.vhf.get(ident) ?? []).map((r) => ({ lat: r[3], long: r[4] })),
        ...(this.ndb.get(ident) ?? []).map((r) => ({ lat: r[2], long: r[3] })),
      ].some((p) => distanceTo(here, p) < 2);
      if (!known) {
        this.addFix([ident, lat, lon, this.regionNear(lat, lon)]);
      }
    }
    this.overlayAirways = {};
    this.overlayProcedures = {};
    let previous: any = ofp?.origin ? { ident: ofp.origin.icao_code, pos_lat: ofp.origin.pos_lat, pos_long: ofp.origin.pos_long } : undefined;
    let run: { name: string; nodes: any[][] } | undefined;
    const close = () => {
      if (run && run.nodes.length > 1) {
        const names = run.nodes.map((n) => n[0]);
        const covered = (this.airways[run.name] ?? []).some((c) => names.every((n) => c.slice(1).some((m: any[]) => m[0] === n)));
        if (!covered) {
          (this.overlayAirways[run.name] ??= []).push([3, ...run.nodes]);
        }
      }
      run = undefined;
    };
    for (const f of navlog) {
      const airway = String(f.via_airway ?? 'DCT');
      if (f.is_sid_star !== '1' && airway !== 'DCT' && !airway.startsWith('NAT') && previous) {
        if (run?.name !== airway) {
          close();
          const p = at(previous);
          run = { name: airway, nodes: [[p.ident, p.lat, p.lon]] };
        }
        const here = at(f);
        run!.nodes.push([here.ident, here.lat, here.lon]);
      } else {
        close();
      }
      previous = f;
    }
    close();

    const leg = (type: string, f: any) => {
      const p = at(f);
      return { t: type, f: [p.ident, p.lat, p.lon, ''] };
    };
    const procedure = (airport: any, kind: 'sids' | 'stars', fixes: any[]) => {
      const code = airport && this.code(airport.icao_code);
      if (!code || !fixes.length) {
        return;
      }
      const name = String(fixes[0].via_airway);
      // SimBrief marks only the fixes inside a procedure: the point where it joins the airway carries the
      // procedure's name (departures) or comes just before the first marked fix (arrivals)
      let own = navlog.filter((f) => f.via_airway === name && f.type !== 'apt');
      if (kind === 'stars') {
        const entry = navlog[navlog.indexOf(own[0]) - 1];
        if (entry && entry.type !== 'apt') {
          own = [entry, ...own];
        }
      }
      if (!own.length) {
        return;
      }
      const runway = this.runwayList(code).find((r) => r.ident === `${code}${airport.plan_rwy}`);
      let runwayLegs: any[] = [];
      let common: any[] = own.map((f, i) => leg(i === 0 && kind === 'stars' ? 'IF' : 'TF', f));
      if (kind === 'sids' && runway) {
        runwayLegs = [
          { t: 'CA', c: runway.magneticBearing, alt: ['+', Math.round(runway.thresholdLocation.alt! + 800), null] },
          leg('DF', own[0]),
        ];
        common = own.map((f, i) => leg(i === 0 ? 'IF' : 'TF', f));
      }
      const transitions = this.runwayList(code)
        .filter((r) => !runway || kind === 'stars' || r.ident === runway.ident)
        .map((r) => ({ i: r.ident, l: r.ident === runway?.ident ? runwayLegs : [] }));
      const slot = (this.overlayProcedures[code] ??= { sids: [], stars: [] });
      slot[kind].push({ i: name, rt: transitions, c: common, et: [] });
    };
    const home = ofp?.origin && this.code(ofp.origin.icao_code);
    if (home) {
      (globalThis as any).SimVar?.SetSimVarValue('L:A32NX_TRAINER_DEP_MAGVAR', 'number', this.row(home)!.m);
    }
    procedure(ofp.origin, 'sids', navlog.filter((f) => f.is_sid_star === '1' && f.stage === 'CLB'));
    procedure(ofp.destination, 'stars', navlog.filter((f) => f.is_sid_star === '1' && f.stage !== 'CLB'));
  }
}

class TrainerNearbyMonitor implements NearbyFacilityMonitor {
  private location?: [number, number];
  private radius = 250;
  private max = 100;
  private current: NearbyFacility[] = [];
  private readonly listeners: [NearbyFacilityMonitorAddedCallback, NearbyFacilityMonitorRemovedCallback][] = [];
  private searched = '';
  private timer?: ReturnType<typeof setInterval>;

  constructor(
    _type: NearbyFacilityType,
    private readonly search: (lat: number, lon: number, radius: number, max: number) => NearbyFacility[],
    ready: Promise<void>,
  ) {
    ready.then(() => (this.timer = setInterval(() => this.update(), 500)));
  }

  private update(): void {
    if (!this.location) {
      return;
    }
    const key = `${this.location[0].toFixed(2)} ${this.location[1].toFixed(2)} ${this.radius} ${this.max}`;
    if (key === this.searched) {
      return;
    }
    this.searched = key;
    const found = this.search(this.location[0], this.location[1], this.radius, this.max);
    const ids = new Set(found.map((f) => f.databaseId));
    const old = new Set(this.current.map((f) => f.databaseId));
    for (const id of old) {
      if (!ids.has(id)) {
        this.listeners.forEach(([, removed]) => removed(id));
      }
    }
    this.current = found;
    for (const f of found) {
      if (!old.has(f.databaseId)) {
        this.listeners.forEach(([added]) => added(f));
      }
    }
  }

  setLocation(lat: number | undefined, lon: number | undefined): void {
    this.location = lat === undefined || lon === undefined ? undefined : [lat, lon];
  }

  setRadius(radius: number): void {
    this.radius = radius;
  }

  setMaxResults(max: number): void {
    this.max = max;
  }

  addListener(added: NearbyFacilityMonitorAddedCallback, removed: NearbyFacilityMonitorRemovedCallback): void {
    this.listeners.push([added, removed]);
    this.current.forEach(added);
  }

  getCurrentFacilities(): Readonly<Readonly<NearbyFacility>[]> {
    return this.current;
  }

  destroy(): void {
    clearInterval(this.timer);
  }
}
