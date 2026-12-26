// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: the redrawn ND. FlyByWire's providers go on supplying every signal; this file puts the picture
// together from them.

import { SimVarValueType } from '@microsoft/msfs-sdk';
import { a320EfisRangeSettings, ArincEventBus, Arinc429Word, EfisNdMode, NXDataStore } from '@flybywiresim/fbw-sdk';

import { Glass, Signals } from '../glass';
import { aircraft, bugs, compass, trackLine, turnTo } from './compass';
import { courseDisplay, pointers, stations } from './radio';
import { map } from './route';
import { Scan } from './scan';
import { ARC_R, ARC_Y, course, Frame, isRoseMode, ROSE_R, ROSE_Y, X } from './shared';
import { Chronometer, crossTrack, flags, navigationMessages, nextWaypoint, speeds, trafficNotes } from './texts';
import { Runway, Traffic } from './traffic';

const RADIO = [1, 2, 3, 4].flatMap((n) => ['Ident', 'Frequency', 'HasDme', 'DmeDistance', 'RelativeBearing', 'Obs', 'RadialError', 'Available', 'StationDeclination', 'Location'].map((k) => `nav${n}${k}`));

const TOPICS = `
  elec elecFo potentiometerCaptain potentiometerFo ndMode ndRangeSetting navaidMode1 navaidMode2 efisLsActive
  heading track trueRefActive trueHeadingRaw trueTrackRaw latitude longitude groundSpeed trueAirSpeed windDirection windSpeed
  ilsCourse selectedHeading showSelectedHeading
  symbols vectorsActive vectorsActiveEosid vectorsDashed vectorsTemporary vectorsMissed vectorsAlternate vectorsSecondary traffic
  toWptIdent0 toWptIdent1 toWptBearing toWptTrueBearing toWptDistance toWptEta apprMessage0 apprMessage1
  crossTrackError rnp ndMessageFlags mrpLat mrpLong fmsFailed
  localizerValid glideSlopeValid glideSlopeDeviation
  adf1Ident adf1ActiveFrequency adf1SignalStrength adf1Radial adf2Ident adf2ActiveFrequency adf2SignalStrength adf2Radial
  fm.1.healthy_discrete fm.2.healthy_discrete fm.1.tuning_discrete_word fm.2.tuning_discrete_word fm.1.backbeam
  tcasFault tcasTaOnly egpwc.minElevation egpwc.maxElevation
`.trim().split(/\s+/).concat(RADIO);

/** How long the map stays away while it is drawn afresh, seconds. */
const REDRAW = 0.55;

export class NdPicture {
  private readonly glass: Glass;
  private readonly signals: Signals;
  private readonly chronometer = new Chronometer();
  private readonly scan = new Scan();
  private readonly traffic = new Traffic();
  private runway: Runway | null = null;
  private lookedFor: { lat: number; long: number } | null = null;
  private next = 0;
  private states = 0;
  private checkHeading = false;

  constructor(bus: ArincEventBus, mount: HTMLElement, private readonly side: 1 | 2) {
    this.signals = new Signals(bus, TOPICS);
    this.glass = new Glass(
      mount,
      768,
      Boolean(SimVar.GetSimVarValue('L:A32NX_COLD_AND_DARK_SPAWN', SimVarValueType.Bool)),
      parseInt(NXDataStore.getLegacy('CONFIG_SELF_TEST_TIME', '15')),
    );
  }

  public pushChronometer(): void {
    this.chronometer.push();
  }

  /** The closest airport's best runway: the invented traffic uses it, and the terrain picture its elevation. */
  private findRunway(position: { lat: number; long: number }): void {
    if (this.lookedFor && course(this.lookedFor, position)[0] < 40) {
      return;
    }
    this.lookedFor = position;
    fetch('navdata/airports.json')
      .then((r) => r.json())
      .then(({ airports }) => {
        let best = Infinity;
        for (const a of Object.values<any>(airports)) {
          if (!a.rw?.length || Math.abs(a.y - position.lat) > 1.5) {
            continue;
          }
          const longest = Math.max(...a.rw.map((r: number[]) => r[5]));
          // a big airport a little further on beats the strip next to it
          const d = course(position, { lat: a.y, long: a.x })[0] + (longest < 1800 ? 25 : 0);
          if (d < best) {
            best = d;
            const equipped = new Set((a.ls ?? []).map((l: any) => (Array.isArray(l) ? l[0] : l)));
            const r = [...a.rw].sort((p, q) => q[5] - p[5] || Number(equipped.has(q[0])) - Number(equipped.has(p[0])))[0];
            this.runway = { lat: r[1], long: r[2], bearing: r[4], elevation: r[3] };
          }
        }
      })
      .catch(() => (this.runway = null));
  }

  private slow(): void {
    const knob = SimVar.GetSimVarValue('L:A32NX_ATT_HDG_SWITCHING_KNOB', SimVarValueType.Enum);
    const heading = (ir: number) => Arinc429Word.fromSimVarValue(`L:A32NX_ADIRS_IR_${ir}_HEADING`);
    const a = heading(knob === 0 ? 3 : 1);
    const b = heading(knob === 2 ? 3 : 2);
    this.checkHeading = a.isNormalOperation() && b.isNormalOperation() && Math.abs(turnTo(a.value, b.value)) >= 5;
    this.states = SimVar.GetSimVarValue('L:A32NX_TRAINER_ND_STATES', SimVarValueType.Number);
  }

  /** Signals this page reads for itself, beside those FlyByWire's ND publishes. */
  private own(): void {
    const s = this.signals;
    const one = SimVar.GetSimVarValue(`L:A32NX_RA_${this.side}_RADIO_ALTITUDE`, 'number');
    const other = SimVar.GetSimVarValue(`L:A32NX_RA_${3 - this.side}_RADIO_ALTITUDE`, 'number');
    s.put('RA', new Arinc429Word(one).isFailureWarning() ? other : one);
    s.put('pressureAltitudeRaw', SimVar.GetSimVarValue(`L:A32NX_ADIRS_ADR_${this.side}_ALTITUDE`, 'number'));
    s.put('verticalSpeedRaw', SimVar.GetSimVarValue(`L:A32NX_ADIRS_IR_${this.side}_VERTICAL_SPEED`, 'number'));
    s.put('scanBrightness', SimVar.GetSimVarValue(`LIGHT POTENTIOMETER:${93 + this.side}`, 'percent over 100'));
  }

  public update(ms: number): void {
    const s = this.signals;
    const captain = this.side === 1;
    this.next -= ms;
    if (this.next <= 0) {
      this.next = 1000;
      this.slow();
    }
    this.chronometer.step(ms / 1000);
    this.glass.tick(ms, s.on(captain ? 'elec' : 'elecFo'), s.num(captain ? 'potentiometerCaptain' : 'potentiometerFo'), false, (pen, t) => {
      this.own();
      const mode = (s.get<EfisNdMode>('ndMode') ?? EfisNdMode.ARC) as EfisNdMode;
      const plan = mode === EfisNdMode.PLAN;
      const arc = mode === EfisNdMode.ARC;
      const range = a320EfisRangeSettings[s.num('ndRangeSetting')] ?? 10;
      const heading = s.word('heading');
      const lat = s.raw('latitude');
      const long = s.raw('longitude');
      const trueHeading = s.raw('trueHeadingRaw');
      const mapped = mode === EfisNdMode.ROSE_NAV || arc || plan;
      const position = { lat: lat.value, long: long.value };
      const positionGood = lat.isNormalOperation() && long.isNormalOperation();
      const headingGood = heading.isNormalOperation();
      const y = arc ? ARC_Y : ROSE_Y;
      const r = arc ? ARC_R : ROSE_R;

      const byMode = t.changed('ndMode', mode);
      const byRange = t.changed('ndRange', range);
      const redrawing = !mapped ? null : byMode < REDRAW ? 'mode' : byRange < REDRAW ? 'range' : null;

      let chart = null;
      if (plan) {
        const middleLat = s.raw('mrpLat');
        const middleLong = s.raw('mrpLong');
        if (middleLat.isNormalOperation() && middleLong.isNormalOperation()) {
          chart = { middle: { lat: middleLat.value, long: middleLong.value }, up: 0, x: X, y: ROSE_Y, scale: ROSE_R / (range / 2) };
        }
      } else if (positionGood && trueHeading.isNormalOperation() && headingGood) {
        chart = { middle: position, up: trueHeading.value, x: X, y, scale: r / (arc ? range : range / 2) };
      }
      const f: Frame = {
        pen,
        s,
        t,
        side: this.side,
        mode,
        arc,
        rose: isRoseMode(mode),
        plan,
        mapped,
        range,
        y,
        r,
        headingGood,
        heading: heading.value,
        positionGood,
        position,
        trueHeading: trueHeading.value,
        chart,
        redrawing,
        checkHeading: this.checkHeading,
        unsourced: (state) => Boolean(this.states & (1 << state)),
      };
      const clock = Date.now() / 1000;
      // rain is looked at afresh every 20 seconds and other aircraft every second; in between the picture stands still
      this.scan.update(f, Math.floor(clock / 20) * 20, t.dt, this.runway);
      this.traffic.update(f, Math.floor(clock), t.dt, this.runway);
      const [own, demand] = this.traffic.messages();
      if (positionGood && (own || this.scan.needsRunway())) {
        this.findRunway(position);
      }

      this.scan.draw(f);
      compass(f);
      trackLine(f);
      map(f);
      this.traffic.draw(f);
      courseDisplay(f);
      pointers(f);
      bugs(f);
      aircraft(f);
      crossTrack(f);
      speeds(f);
      nextWaypoint(f);
      stations(f);
      flags(f);
      this.chronometer.draw(f);
      trafficNotes(f, own, demand);
      navigationMessages(f);
    });
  }
}
