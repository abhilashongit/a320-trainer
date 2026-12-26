// SPDX-License-Identifier: GPL-3.0
// A320 Trainer: colours of the redrawn PFD and ND.
// Read off cockpit photographs of A320 displays (balance taken from the white lettering in the same picture), not
// copied from another simulator. See docs/DISPLAYS_NOTES in the project for the measurements.

export const C = {
  black: '#05070a',
  white: '#f2f5f6',
  green: '#3fe46c',
  cyan: '#35cdf0',
  amber: '#ff9d1e',
  magenta: '#f07df2',
  yellow: '#eef03a',
  red: '#ff2b3a',
  sky: '#4394f7',
  earth: '#74402a',
  tape: '#4b5262',
  grey: '#878e99',
  dimYellow: '#7d7e26',
  dimAmber: '#8a5512',
  dimCyan: '#1c6b7e',
} as const;

export type Colour = (typeof C)[keyof typeof C];
