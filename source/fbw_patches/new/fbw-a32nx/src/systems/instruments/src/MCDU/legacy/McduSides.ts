// A320 Trainer: two independent MCDUs on one flight management system. SPDX-License-Identifier: GPL-3.0
//
// FlyByWire's MCDU class is both the flight management system and one display unit. Each side here is a view of
// that object which keeps its own screen, scratchpad, keys, page and timers; everything else (flight plans,
// performance data, navigation) is the shared system underneath.

import { Keypad } from './A320_Neo_CDU_Keypad';

export type McduSide = any;

/** What belongs to a display unit rather than to the flight management system. */
const OWN = [
  '_title', '_titleLeft', '_pageCurrent', '_pageCount', '_labels', '_lines', 'scratchpadDisplay', '_scratchpad',
  'scratchpads', '_arrows', 'requests', 'onLeftInput', 'onRightInput', 'leftInputDelay', 'rightInputDelay',
  '_activeSystem', 'inFocus', 'lastInput', 'clrStop', 'allSelected', 'updateRequest', 'initB',
  'returnPageCallback', 'SelfPtr', 'page', '_titleElement', '_pageCurrentElement', '_pageCountElement',
  '_labelElements', '_lineElements', 'pageRedrawCallback', 'pageUpdate', 'arrowHorizontal', 'arrowVertical',
  'check_focus', 'check_clr',
];

export function createMcduSide(core: any, unit: number, root: HTMLElement): McduSide {
  const own: Record<string | symbol, any> = Object.create(null);
  const side: any = new Proxy(core, {
    get: (target, key) => (key in own ? own[key as string] : Reflect.get(target, key, side)),
    set: (target, key, value) => {
      if (key in own) {
        own[key as string] = value;
        return true;
      }
      return Reflect.set(target, key, value, side);
    },
    has: (target, key) => key in own || key in target,
  });
  const prototype = Object.getPrototypeOf(core);

  for (const key of OWN) {
    own[key] = undefined;
  }
  Object.assign(own, {
    unit,
    mcdu: side,
    _labels: [],
    _lines: [],
    _arrows: [false, false, false, false],
    requests: { AIDS: false, ATSU: false, CFDS: false, FMGC: false },
    onLeftInput: [],
    onRightInput: [],
    leftInputDelay: [],
    rightInputDelay: [],
    _activeSystem: 'FMGC',
    lastInput: new Date(0),
    clrStop: false,
    allSelected: false,
    updateRequest: false,
    initB: false,
    returnPageCallback: null,
    SelfPtr: false,
    page: { ...core.page, Current: 0 },
    getChildById: (id: string) => root.querySelector<HTMLElement>(`#${id}`),
    // the key handlers are bound to the core in the class; each side needs its own
    onLetterInput: (letter: string) => side.scratchpad.addChar(letter),
    onSp: () => side.scratchpad.addChar(' '),
    onDiv: () => side.scratchpad.addChar('/'),
    onDot: () => side.scratchpad.addChar('.'),
    onClr: () => side.scratchpad.clear(),
    onClrHeld: () => side.scratchpad.clearHeld(),
    onPlusMinus: (key = '-') => side.scratchpad.plusMinus(key),
    onOvfy: () => side.scratchpad.addChar('Δ'),
    onLeftFunction: (f: number) => side.onLsk(side.onLeftInput[f], side.leftInputDelay[f]),
    onRightFunction: (f: number) => side.onLsk(side.onRightInput[f], side.rightInputDelay[f]),
    onUnload: () => {},
    onPrevPage: () => {},
    onNextPage: () => {},
    onUp: () => {},
    onDown: () => {},
    onAirport: () => core.showAirportPage(side),
    // these are replaced on the core by functions that reach both units
    setScratchpadMessage: prototype.setScratchpadMessage,
    setScratchpadText: prototype.setScratchpadText,
    setScratchpadUserData: prototype.setScratchpadUserData,
    setRequest: prototype.setRequest,
    setTemplate: prototype.setTemplate,
    clearDisplay: prototype.clearDisplay,
    setArrows: prototype.setArrows,
    setTitle: prototype.setTitle,
  });
  own._keypad = new Keypad(side);
  return side;
}

/** A subsystem's scratchpad as the flight management system sees it: the same one on both units. */
export function createScratchpadFan(sides: McduSide[], name: string): any {
  const all = (method: string) => (...args: any[]) => sides.forEach((s) => s.scratchpads?.[name]?.[method](...args));
  const first = (method: string) => () => sides[0].scratchpads?.[name]?.[method]();
  return {
    setText: all('setText'),
    setMessage: all('setMessage'),
    removeMessage: all('removeMessage'),
    addChar: all('addChar'),
    clear: all('clear'),
    clearHeld: all('clearHeld'),
    plusMinus: all('plusMinus'),
    setUserData: all('setUserData'),
    pause: () => {},
    resume: () => {},
    getText: first('getText'),
    getColor: first('getColor'),
    isClearStop: first('isClearStop'),
  };
}
