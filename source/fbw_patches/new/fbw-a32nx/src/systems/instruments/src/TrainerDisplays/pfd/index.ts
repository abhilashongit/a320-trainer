// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: the redrawn PFD. FlyByWire's providers go on supplying every signal; this file puts the picture
// together from them.

import { SimVarValueType } from '@microsoft/msfs-sdk';
import { A320Failure } from '@failures';
import { ArincEventBus, Arinc429Word, FailuresConsumer, NXDataStore } from '@flybywiresim/fbw-sdk';

import { Glass, Signals } from '../glass';
import { altitude } from './altitude';
import { guidance, rollScale, sphere } from './attitude';
import { deviations } from './deviation';
import { fma } from './fma';
import { heading } from './heading';
import { Frame, turnTo } from './shared';
import { speed } from './speed';
import { verticalSpeed } from './vertical';

const TOPICS = `
  elec elecFo potentiometerCaptain potentiometerFo
  pitchAr rollAr heading track trueRefActive altitudeAr speedAr mach vs vsInert chosenRa fpa da landingElevation latAcc
  leftMainGearCompressed rightMainGearCompressed noseGearCompressed engOneRunning engTwoRunning tla1 tla2
  fcdcDiscreteWord1 fcdc1DiscreteWord1 fcdc2DiscreteWord1 fcdc1DiscreteWord2 fcdc2DiscreteWord2
  fcdcCaptPitchCommand fcdcFoPitchCommand fcdcCaptRollCommand fcdcFoRollCommand
  facToUse vAlphaMax vAlphaProt vStallWarn vMax vFeNext vCTrend vMan v4 v3 vLs estimatedBeta betaTarget
  v1 vr fwcFlightPhase fmgcFlightPhase slatPosLeft autoBrakeMode autoBrakeActive autoBrakeDecel flexTemp
  fdEngaged pfdSelectedSpeed preselMach preselSpeed rollFdCommand pitchFdCommand yawFdCommand
  fmgcDiscreteWord1 fmgcDiscreteWord2 fmgcDiscreteWord3 fmgcDiscreteWord4 fmgcDiscreteWord5 fmgcDiscreteWord7
  fmgc1DiscreteWord4 fmgc2DiscreteWord4 fmgcFmAltitudeConstraint fmgcSpeedMarginHigh fmgcSpeedMarginLow
  fcuSelectedHeading fcuSelectedAltitude fcuSelectedAirspeed fcuSelectedVerticalSpeed fcuSelectedTrack fcuSelectedFpa
  fcuAtsDiscreteWord fcuAtsFmaDiscreteWord fcuEisDiscreteWord1 fcuEisDiscreteWord2 fcuEisBaro fcuEisBaroHpa
  fcuDiscreteWord1 fcuDiscreteWord2 ecu1MaintenanceWord6 ecu2MaintenanceWord6
  fmEisDiscreteWord2Raw fmMdaRaw fmDhRaw fmTransAltRaw fmTransLvlRaw fm1NavDiscrete fm1Backbeam
  setHoldSpeed tdReached checkSpeedMode linearDeviationActive verticalProfileLatched targetAltitude
  hasLoc hasDme navIdent navFreq dme navRadialError hasGlideslope glideSlopeError markerBeacon ilsCourse
  xtk vdev ldevRequestLeft ldevRequestRight
  a32nx_fwc_discrete_word_124_1 a32nx_fwc_discrete_word_124_2 a32nx_fwc_discrete_word_126_1 fwc_discrete_word_126_1
  rowRopWord1Raw oansWord1Raw
  a32nx_tcas_vertical_resolution_advisory_word a32nx_tcas_mode_word a32nx_tcas_fault_summary_word
`.trim().split(/\s+/);

export class PfdPicture {
  private readonly glass: Glass;
  private readonly signals: Signals;
  private readonly failures = new FailuresConsumer();
  private readonly failure: A320Failure;
  private unusual = false;
  private next = 0;
  private extra: Record<string, boolean> = {};
  private states = 0;

  constructor(bus: ArincEventBus, mount: HTMLElement, private readonly side: 1 | 2) {
    this.signals = new Signals(bus, TOPICS);
    this.glass = new Glass(
      mount,
      158.75,
      Boolean(SimVar.GetSimVarValue('L:A32NX_COLD_AND_DARK_SPAWN', SimVarValueType.Bool)),
      parseInt(NXDataStore.getLegacy('CONFIG_SELF_TEST_TIME', '15')),
    );
    this.failure = side === 1 ? A320Failure.LeftPfdDisplay : A320Failure.RightPfdDisplay;
    this.failures.register(this.failure);
  }

  /** The other side's attitude and heading, for the CHECK flags: FCOM compares the two displays, 5 degrees apart. */
  private compare(): void {
    const knob = SimVar.GetSimVarValue('L:A32NX_ATT_HDG_SWITCHING_KNOB', SimVarValueType.Enum);
    const left = knob === 0 ? 3 : 1;
    const right = knob === 2 ? 3 : 2;
    const get = (ir: number, name: string) => Arinc429Word.fromSimVarValue(`L:A32NX_ADIRS_IR_${ir}_${name}`);
    const apart = (name: string) => {
      const a = get(left, name);
      const b = get(right, name);
      return a.isNormalOperation() && b.isNormalOperation() && Math.abs(turnTo(a.value, b.value)) >= 5;
    };
    this.extra = { checkAttitude: apart('PITCH') || apart('ROLL'), checkHeading: apart('HEADING') };
    this.states = SimVar.GetSimVarValue('L:A32NX_TRAINER_PFD_STATES', SimVarValueType.Number);
  }

  public update(ms: number): void {
    const s = this.signals;
    this.next -= ms;
    if (this.next <= 0) {
      this.next = 1000;
      this.failures.update();
      this.compare();
    }
    const captain = this.side === 1;
    this.glass.tick(ms, s.on(captain ? 'elec' : 'elecFo'), s.num(captain ? 'potentiometerCaptain' : 'potentiometerFo'), this.failures.isActive(this.failure), (pen, t) => {
      const pitch = s.word('pitchAr');
      const roll = s.word('rollAr');
      if (pitch.isNormalOperation() && roll.isNormalOperation()) {
        // unusual beyond 25 up, 13 down or 45 of bank; normal again within 22, 10 and 40
        const limits = this.unusual ? [22, -10, 40] : [25, -13, 45];
        this.unusual = pitch.value > limits[0] || pitch.value < limits[1] || Math.abs(roll.value) > limits[2];
      }
      const f: Frame = {
        pen,
        s,
        t,
        side: this.side,
        unusual: this.unusual,
        height: t.lag('ra', s.word('chosenRa').value, 5),
        onGround: s.on('leftMainGearCompressed') || s.on('rightMainGearCompressed'),
        unsourced: (state) => Boolean(this.states & (1 << state)),
        checkAttitude: this.extra.checkAttitude,
        checkHeading: this.extra.checkHeading,
        windshear: Arinc429Word.fromSimVarValue('L:A32NX_EGPWS_ALERT_1_DISCRETE_WORD_2').bitValueOr(15, false),
      };
      sphere(f);
      rollScale(f);
      guidance(f);
      speed(f);
      altitude(f);
      verticalSpeed(f);
      heading(f);
      deviations(f);
      fma(f);
    });
  }
}
