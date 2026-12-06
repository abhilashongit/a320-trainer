// Runs Tailwind over the tablet's stylesheet, with FlyByWire's own configuration.
const fs = require('fs'), path = require('path');
const here = __dirname, repo = '/tmp/fbw_clone/aircraft';
const postcss = require('postcss');
const tailwind = require('tailwindcss');
const color = require('postcss-color-functional-notation');
const inset = require('postcss-inset');
const css = fs.readFileSync(`${here}/dist/EFB.css`, 'utf8');
process.chdir(`${repo}/fbw-a32nx`);
if (!fs.existsSync(`${repo}/node_modules`)) fs.symlinkSync(`${here}/node_modules`, `${repo}/node_modules`);
postcss([tailwind(`${repo}/fbw-common/src/systems/instruments/src/EFB/tailwind.config.js`), color(), inset()])
  .process(css, { from: undefined })
  .then((r) => { fs.writeFileSync(`${here}/dist/EFB.css`, r.css); console.log('EFB.css', r.css.length); });
