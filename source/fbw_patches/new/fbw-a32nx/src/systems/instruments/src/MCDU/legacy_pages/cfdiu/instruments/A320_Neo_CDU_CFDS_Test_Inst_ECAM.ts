// A320 Trainer: CFDS, SYSTEM REPORT/TEST, INST, ECAM-1 or ECAM-2 and GROUND SCANNING (menu layouts after
// FCOM DSC-45-20). What the scan finds is decided by the trainer's systems process. SPDX-License-Identifier: GPL-3.0

import { LegacyCfdiuPageInterface } from '../../../legacy/LegacyCfdiuPageInterface';
import { CDUCfdsTestInst } from './A320_Neo_CDU_CFDS_Test_Inst';

export class CDUCfdsTestEcam {
  static ShowPage(mcdu: any, ecam: number, page = 1) {
    mcdu.clearDisplay();
    SimVar.SetSimVarValue(`L:A32NX_TRAINER_MCDU_${mcdu.unit}_ECAM`, 'number', ecam);
    const unit = [`FWC${ecam}-SDAC${ecam}-ECB`, '', ''];
    mcdu.setTemplate(
      page === 1
        ? [
            ['ECAM', '1', '2'],
            unit,
            ['<LAST LEG REPORT[color]inop'],
            [''],
            ['<PREVIOUS LEGS REPORT[color]inop'],
            [''],
            ['<LRU IDENTIFICATION[color]inop'],
            [''],
            ['<GROUND SCANNING'],
            [''],
            ['<CLASS 3 FAULTS[color]inop'],
            [''],
            ['<RETURN[color]cyan'],
          ]
        : [
            ['ECAM', '2', '2'],
            unit,
            ['<SYSTEM CONFIGURATION[color]inop'],
            [''],
            [''],
            [''],
            [''],
            [''],
            [''],
            [''],
            [''],
            [''],
            ['<RETURN[color]cyan'],
          ],
    );
    if (page === 1) {
      mcdu.leftInputDelay[3] = () => mcdu.getDelaySwitchPage();
      mcdu.onLeftInput[3] = () => CDUCfdsTestEcam.ShowScanning(mcdu, ecam);
    }
    mcdu.leftInputDelay[5] = () => mcdu.getDelaySwitchPage();
    mcdu.onLeftInput[5] = () => CDUCfdsTestInst.ShowPage(mcdu as LegacyCfdiuPageInterface);
    mcdu.onPrevPage = () => CDUCfdsTestEcam.ShowPage(mcdu, ecam, 3 - page);
    mcdu.onNextPage = () => CDUCfdsTestEcam.ShowPage(mcdu, ecam, 3 - page);
  }

  static ShowScanning(mcdu: any, ecam: number) {
    mcdu.clearDisplay();
    SimVar.SetSimVarValue(`L:A32NX_TRAINER_MCDU_${mcdu.unit}_ECAM`, 'number', ecam);
    let shown: string | undefined;
    const draw = () => {
      const found = SimVar.GetSimVarValue(`L:A32NX_TRAINER_MCDU_${mcdu.unit}_RESULT`, 'number');
      const lines: string[] = [];
      if (found & 8) lines.push('NO RESPONSE');
      if (found & 1) lines.push(`FWC ${ecam}`);
      if (found & 2) lines.push(`SDAC ${ecam}`);
      if (found & 4) lines.push('ECP');
      if (!lines.length) lines.push('NO FAILURE');
      const text = lines.join();
      if (text === shown) return;
      shown = text;
      const row = (i: number) => [lines[i] ? `{sp}{sp}{sp}{sp}{sp}{sp}${lines[i]}` : ''];
      mcdu.setTemplate([
        [`ECAM-${ecam}`],
        ['{sp}{sp}{sp}{sp}GROUND SCANNING'],
        [''],
        [''],
        row(0),
        [''],
        row(1),
        [''],
        row(2),
        [''],
        row(3),
        [''],
        ['<RETURN[color]cyan'],
      ]);
      mcdu.leftInputDelay[5] = () => mcdu.getDelaySwitchPage();
      mcdu.onLeftInput[5] = () => CDUCfdsTestEcam.ShowPage(mcdu, ecam);
    };
    // the answer takes a moment to arrive
    mcdu.page.Current = mcdu.page.Clear;
    const ready = Date.now() + 600;
    mcdu.pageUpdate = () => {
      if (Date.now() >= ready) draw();
    };
  }
}
