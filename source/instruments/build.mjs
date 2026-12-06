// Builds FlyByWire instrument sources into one script + stylesheet each.
import * as esbuild from 'esbuild';
import * as sass from 'sass';
import path from 'path';
import fs from 'fs';

const repo = '/tmp/fbw_clone/aircraft';
const src = `${repo}/fbw-a32nx/src/systems/instruments/src`;
const entries = { PFD: 'instrument.tsx', FCU: 'instrument.tsx', Clock: 'instrument.tsx', RTPI: 'instrument.tsx', BAT: 'index.tsx', ISIS: 'index.tsx', RMP: 'index.tsx', ATC: 'index.tsx', EWD: 'instrument.tsx', SD: 'index.tsx', SDv2: 'instrument.tsx', SystemsHost: '../../systems-host/trainer-host.ts', MCDU: 'McduBaseInstrument.ts', ND: 'instrument.tsx', EFB: 'index.tsx' };
const wanted = process.argv.slice(2);
const missing = new Set();

// online services (charts login, crash reporting, update checks) are left out
const offline = {
  name: 'offline',
  setup(b) {
    b.onResolve({ filter: /^geolib\/es\/[A-Za-z]+$/ }, (a) => ({ path: path.resolve('node_modules', a.path + '.js') }));
    b.onResolve({ filter: /^(navigraph\/|@navigraph\/|@flybywiresim\/api-client|@sentry\/)/ }, (a) => ({ path: a.path, namespace: 'off' }));
    b.onLoad({ filter: /.*/, namespace: 'off' }, () => ({ contents: `
      const any = () => new Proxy(function () {}, { get: (t, k) => (k === 'then' || typeof k === 'symbol' ? undefined : k === 'prototype' ? t.prototype : any()), apply: () => any(), construct: () => any() });
      export const CancelToken = any(), initializeApp = any(), Scope = any(), getAuth = any(), getChartsAPI = any(), navigraphRequest = any(), Chart = any(), User = any(), DeviceFlowParams = any();
      export const ATC = any(), AtcType = any(), Atis = any(), Metar = any(), Taf = any(), Telex = any(), AircraftStatus = any(), CommitInfo = any(), GitVersions = any(), ReleaseInfo = any(), NotamClient = any(), Hoppie = any(), Mastodon = any();
      export const BrowserTracing = any(), CaptureConsole = any(), Integration = any(), init = any(), captureException = any(), captureMessage = any(), configureScope = any(), setTag = any(), setUser = any(), getCurrentHub = any();
    `, loader: 'js' }));
  },
};

const scss = {
  name: 'scss',
  setup(b) {
    b.onLoad({ filter: /\.scss$/ }, (a) => ({ contents: sass.compile(a.path, { loadPaths: [path.dirname(a.path), `${repo}/fbw-common/src/systems/instruments/src`], silenceDeprecations: ['import', 'global-builtin', 'color-functions', 'slash-div'], quietDeps: true }).css, loader: 'css', resolveDir: path.dirname(a.path) }));
    b.onResolve({ filter: /^\/(Images|Fonts|JS|Pages)\// }, (a) => ({ path: a.path, external: true }));
  },
};

for (const [name, entry] of Object.entries(entries)) {
  if (wanted.length && !wanted.includes(name)) continue;
  try {
    await esbuild.build({
      entryPoints: [entry.startsWith('../') ? `${repo}/fbw-a32nx/src/systems/systems-host/${entry.split('systems-host/')[1]}` : `${src}/${name}/${entry}`],
      outfile: `dist/${name}.js`,
      bundle: true, format: 'iife', target: 'es2020', sourcemap: false, charset: 'utf8',
      nodePaths: [path.resolve('node_modules')],
      plugins: [offline, scss],
      loader: { '.png': 'dataurl', '.jpg': 'dataurl', '.svg': 'dataurl', '.ttf': 'dataurl', '.otf': 'dataurl' },
      define: { 'process.env.NODE_ENV': '"production"', 'process.env.VITE_BUILD': 'false', 'process.env.AIRCRAFT_PROJECT_PREFIX': '"a32nx"', 'process.env.AIRCRAFT_VARIANT': '"a320-251n"' },
      banner: { js: 'var process = { env: {} };' },
      logLevel: 'silent',
    });
    console.log(name, 'built', fs.statSync(`dist/${name}.js`).size);
  } catch (e) {
    console.log(name, 'FAILED', e.errors?.length);
    for (const x of e.errors || [{ text: String(e) }]) missing.add(`${name}: ${x.text} ${x.location?.file?.split('src/').pop() ?? ''}`);
  }
}
console.log([...missing].slice(0, 40).join('\n'));
