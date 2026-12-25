/* The small slice of the Flight Simulator JavaScript environment that FlyByWire's displays use.
 * The host (native app or test harness) delivers variable values with SIM.apply() and receives
 * subscriptions and writes through window.simHost(line). */
(() => {
  const values = new Map();
  const subscribed = new Set();
  const outbox = [];
  /* Values changed here are numbered in batches. Until the systems process says it has read a batch, a
   * value it sends for one of them was written before the change arrived and must not undo it. */
  const written = new Map();
  let batch = 1;
  let acknowledged = 0;
  let unmarked = false;
  const started = performance.now();
  const send = (line) => outbox.push(line);
  setInterval(() => {
    if (unmarked) {
      outbox.push(`mark ${batch++}`);
      unmarked = false;
    }
    if (outbox.length) window.simHost(outbox.splice(0).join('\n'));
  }, 30);

  /* bridge names: L: variables lose the A32NX_ prefix, everything is case-insensitive */
  const parse = (name) => {
    let kind = 'A';
    let rest = String(name);
    if (rest.length > 1 && rest[1] === ':') {
      kind = rest[0].toUpperCase();
      rest = rest.slice(2);
    }
    rest = rest.trim();
    if (kind === 'L') rest = rest.replace(/^A32NX_/i, '');
    if (kind === 'A') rest = rest.replace(/:0$/, '');
    return [kind, rest.toUpperCase()];
  };
  const subscribe = (key) => {
    if (!subscribed.has(key)) {
      subscribed.add(key);
      send('sub ' + key);
    }
  };

  /* ---- behind the circuit breakers: what a display takes for its bus is the feed behind its breaker ----
   * FlyByWire's pages ask whether their bus is powered. The systems process works out, breakers and screens
   * included, whether each page has power (`breakers.rs`); a first officer's page keeps its own bus. */
  const PAGE = (/([^/]+)\.html$/.exec(location.pathname) || [])[1];
  const FEEDS = {
    PFD: { 'ELEC_AC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_PFD_L' },
    ND: { 'ELEC_AC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_ND_L' },
    EWD: { 'ELEC_AC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_EWD' },
    ISIS: { 'ELEC_DC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_ISIS' },
    Clock: { 'ELEC_DC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_CLOCK' },
    RMP: { 'ELEC_DC_ESS_BUS_IS_POWERED': 'TRAINER_FEED_RMP_L' },
    ATC: { 'ELEC_AC_ESS_SHED_BUS_IS_POWERED': 'TRAINER_FEED_ATC' },
    MCDU: { 'ELEC_AC_ESS_SHED_BUS_IS_POWERED': 'TRAINER_FEED_MCDU_1' },
    ECAM_SD: { 'PUSH_OVHD_OXYGEN_CREW': 'TRAINER_CREW_OXY_VALVE', 'AIRCOND_RAMAIR_TOGGLE': 'TRAINER_RAM_AIR_VALVE' },
    SystemsHost: { 'AIRCOND_RAMAIR_TOGGLE': 'TRAINER_RAM_AIR_VALVE' },
  }[PAGE] || {};
  /* The first officer's PFD shows ILS 2, on AC BUS 2 (FCOM DSC-34-NAV-20), though FlyByWire's page asks for
   * receiver 3. The NDs are crossed: the captain's shows ILS 2 (receiver 4), the first officer's ILS 1. */
  const SECOND_ILS = window.INSTRUMENT_INDEX === 2 && PAGE === 'PFD';
  const LOCALIZER = PAGE === 'ND' && window.INSTRUMENT_INDEX !== 2 ? 4 : 3;
  const behind = (key) => (Object.hasOwn(FEEDS, key) ? FEEDS[key] : key);

  const now = () => new Date();
  const environment = (name) => {
    const d = now();
    switch (name) {
      case 'ZULU TIME':
        return d.getUTCHours() * 3600 + d.getUTCMinutes() * 60 + d.getUTCSeconds();
      case 'LOCAL TIME':
        return d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds();
      case 'SIMULATION TIME':
        return (performance.now() - started) / 1000;
      case 'ABSOLUTE TIME':
        return Date.now() / 1000 + 62135596800;
      case 'ZULU DAY OF MONTH':
        return d.getUTCDate();
      case 'ZULU MONTH OF YEAR':
        return d.getUTCMonth() + 1;
      case 'ZULU DAY OF WEEK':
        return d.getUTCDay();
      case 'SIMULATION RATE':
        return 1;
      case 'ZULU YEAR':
        return d.getUTCFullYear();
      default:
        return 0;
    }
  };

  /* ---- radio navigation: what the VOR, ADF and ILS receivers pick up at the aircraft's position ----
   * The simulator normally provides this. Here it is worked out from the tuned frequency and the station
   * positions in the navigation database: nearest station on that frequency within radio line of sight. */
  const RADIO = /^(NAV (IDENT|HAS NAV|HAS DME|DME|RELATIVE BEARING TO STATION|MAGVAR|RADIAL ERROR|VOR LATLONALT)|ADF (IDENT|SIGNAL|RADIAL)):([1-4])$/;
  const RECEIVER = /^RADIO_RECEIVER_(LOC_IS_VALID|LOC_DEVIATION|GS_IS_VALID)$/;
  let stations = null;
  let loadingStations = false;
  const loadStations = () => {
    if (stations || loadingStations) return;
    loadingStations = true;
    const file = (name) => window.fetch(`navdata/${name}`).then((r) => r.json()).catch(() => null);
    Promise.all([file('navaids.json'), file('ils.json')]).then(([navaids, ils]) => {
      loadingStations = false;
      if (navaids) stations = { vhf: navaids.vhf, ndb: navaids.ndb, ils: ils || [], tuned: new Map(), heard: new Map() };
    });
  };
  const turned = (a) => ((((a % 360) + 540) % 360) - 180);
  /* distance in nautical miles and true bearing from the aircraft */
  const towards = (lat, lon) => {
    const a = (values.get('PLANE LATITUDE') || 0) * Math.PI / 180;
    const c = lat * Math.PI / 180;
    const d = (lon - (values.get('PLANE LONGITUDE') || 0)) * Math.PI / 180;
    const h = Math.sin((c - a) / 2) ** 2 + Math.cos(a) * Math.cos(c) * Math.sin(d / 2) ** 2;
    const bearing = Math.atan2(Math.sin(d) * Math.cos(c), Math.cos(a) * Math.sin(c) - Math.sin(a) * Math.cos(c) * Math.cos(d));
    return [2 * 3440.065 * Math.asin(Math.min(1, Math.sqrt(h))), (bearing * 180 / Math.PI + 360) % 360];
  };
  /* VHF carries to the radio horizon: about 1.23 times the root of each aerial's height in feet */
  const horizon = (stationFeet) => {
    const own = values.get('PLANE ALTITUDE') || 0;
    return 1.23 * (Math.sqrt(Math.max(40, stationFeet - own + 40)) + Math.sqrt(Math.max(15, own - stationFeet + 15)));
  };
  const onFrequency = (kind, frequency) => {
    const key = kind + frequency.toFixed(kind === 'ndb' ? 1 : 2);
    let list = stations.tuned.get(key);
    if (!list) {
      if (kind === 'ndb') {
        list = stations.ndb.filter((n) => Math.abs(n[4] - frequency) < 0.3).map((n) => ({ ident: n[0], lat: n[2], lon: n[3], reach: Math.min(n[5] || 50, 60) }));
      } else if (kind === 'vor') {
        list = stations.vhf.filter((v) => Math.abs(v[6] - frequency) < 0.02).map((v) => ({
          ident: v[0], lat: v[3], lon: v[4], elevation: v[5], reach: v[7] || 100, declination: v[8] || 0,
          bearing: v[2] !== 3, dme: v[2] !== 1,
        }));
      } else {
        /* [ident, MHz, localizer lat, lon, true course, aerodrome elevation, DME lat, DME lon] */
        list = stations.ils.filter((l) => Math.abs(l[1] - frequency) < 0.02).map((l) => ({
          ident: l[0], lat: l[2], lon: l[3], course: l[4], elevation: l[5], reach: 25, ils: true,
          dme: !!(l[6] || l[7]), dmeLat: l[6], dmeLon: l[7],
        }));
      }
      stations.tuned.set(key, list);
    }
    return list;
  };
  const received = (type, n) => {
    const slot = type + n;
    const old = stations.heard.get(slot);
    const at = performance.now();
    if (old && at - old.at < 500) return old.station;
    let station = null;
    const frequency = values.get(`${type} ACTIVE FREQUENCY:${n}`) || 0;
    subscribe(`${type} ACTIVE FREQUENCY:${n}`);
    /* receivers 1 and 3 (the first ILS) share one box; each radio has its own breaker overhead */
    const bus = n === 2 || n === 4 || (n === 3 && SECOND_ILS) ? 'ELEC_AC_2_BUS_IS_POWERED' : type === 'ADF' ? 'TRAINER_FEED_ADF_1' : 'TRAINER_FEED_NAV_1';
    subscribe(bus);
    ['PLANE LATITUDE', 'PLANE LONGITUDE', 'PLANE ALTITUDE', 'PLANE HEADING DEGREES TRUE'].forEach(subscribe);
    if (frequency > 0 && values.get(bus)) {
      const kind = type === 'ADF' ? 'ndb' : n > 2 ? 'ils' : 'vor';
      let nearest = Infinity;
      for (const s of onFrequency(kind, frequency)) {
        if (Math.abs(s.lat - (values.get('PLANE LATITUDE') || 0)) > 3) continue;
        const [distance, bearing] = towards(s.lat, s.lon);
        const reach = kind === 'ndb' ? s.reach : Math.min(s.reach, horizon(s.elevation || 0));
        if (distance < nearest && distance <= reach) {
          nearest = distance;
          station = { ...s, distance, trueBearing: bearing };
          if (s.dme && s.ils) station.dmeDistance = towards(s.dmeLat, s.dmeLon)[0];
          else station.dmeDistance = distance;
        }
      }
    }
    stations.heard.set(slot, { at, station });
    return station;
  };
  /* degrees the aircraft is off the selected course, positive when the course lies to the right */
  const offCourse = (s, course) => turned(s.trueBearing - (s.declination ?? window.Facilities.getMagVar(s.lat, s.lon)) - course);
  const localizer = () => {
    const s = received('NAV', LOCALIZER);
    if (!s || !s.ils) return null;
    const error = turned(s.trueBearing - s.course);
    return Math.abs(error) <= 35 ? error : null; /* inside the front beam */
  };
  const radio = (kind, key, unit) => {
    if (kind === 'L') {
      const m = RECEIVER.exec(key);
      if (!m) return undefined;
      loadStations();
      if (!stations || m[1] === 'GS_IS_VALID') return 0; /* no glide path signal on the ground */
      const error = localizer();
      if (m[1] === 'LOC_IS_VALID') return error === null ? 0 : 1;
      return error === null ? 0 : Math.max(-8, Math.min(8, error));
    }
    const m = RADIO.exec(key);
    if (!m) return undefined;
    loadStations();
    const type = key.slice(0, 3);
    const what = m[2] || m[3];
    const n = Number(m[4]);
    const text = what === 'IDENT';
    if (!stations) return text ? '' : 0;
    const s = received(type, n);
    if (what === 'VOR LATLONALT') return new window.LatLongAlt(s?.lat || 0, s?.lon || 0, 0);
    if (!s) return text ? '' : 0;
    /* the first distance interrogator serves receivers 1 and 3 */
    const secondDme = n === 2 || n === 4 || (n === 3 && SECOND_ILS);
    if (!secondDme) subscribe('TRAINER_FEED_DME_1');
    const dme = s.dme && (secondDme || !!values.get('TRAINER_FEED_DME_1'));
    const relative = (turned(s.trueBearing - (values.get('PLANE HEADING DEGREES TRUE') || 0)) + 360) % 360;
    switch (what) {
      case 'IDENT': return s.ident;
      case 'HAS NAV': return s.ils || s.bearing ? 1 : 0;
      case 'HAS DME': return dme ? 1 : 0;
      case 'DME': return dme ? s.dmeDistance : 0;
      case 'RELATIVE BEARING TO STATION': return s.bearing ? relative : 0;
      case 'MAGVAR': return s.declination || 0;
      case 'RADIAL ERROR': {
        subscribe(`NAV OBS:${n}`);
        return offCourse(s, values.get(`NAV OBS:${n}`) || 0);
      }
      case 'SIGNAL': return 100;
      case 'RADIAL': return relative;
      default: return 0;
    }
  };
  /* the flight management computer tunes the receivers with simulator key events */
  const tune = (event, value) => {
    let m = /^NAV([1-4])_RADIO_SET_HZ$/.exec(event);
    if (m) return set(`A:NAV ACTIVE FREQUENCY:${m[1]}`, 'number', Math.round(value / 10000) / 100);
    m = /^VOR([1-4])_SET$/.exec(event);
    if (m) return set(`A:NAV OBS:${m[1]}`, 'number', value);
    m = /^ADF(2?)_COMPLETE_SET$/.exec(event);
    if (m) return set(`A:ADF ACTIVE FREQUENCY:${m[1] || 1}`, 'number', parseInt((value / 0x100).toString(16), 10) / 10 || 0);
    return null;
  };

  const SATELLITE = { 'GPS POSITION LAT': 'PLANE LATITUDE', 'GPS POSITION LON': 'PLANE LONGITUDE', 'GPS POSITION ALT': 'PLANE ALTITUDE' };
  const get = (name, unit) => {
    let [kind, key] = parse(name);
    const u = String(unit || '').toLowerCase();
    if ((kind === 'A' && (key.startsWith('NAV ') || key.startsWith('ADF '))) || (kind === 'L' && key.startsWith('RADIO_RECEIVER_'))) {
      const heard = radio(kind, key, u);
      if (heard !== undefined) return typeof heard === 'string' || typeof heard === 'object' || !/^bool/.test(u) ? heard : heard ? 1 : 0;
    }
    if (/string/.test(u)) return '';
    if (/latlonalt/.test(u)) return new window.LatLongAlt(values.get('PLANE LATITUDE') || 0, values.get('PLANE LONGITUDE') || 0, 0);
    if (kind === 'E' || kind === 'P') return environment(key);
    if (kind !== 'L' && kind !== 'A') return 0;
    /* the aircraft is parked: the satellite receivers report exactly where it stands */
    if (kind === 'A' && key in SATELLITE) key = SATELLITE[key];
    if (kind === 'L') key = behind(key);
    subscribe(key);
    let v = values.get(key) || 0;
    if (kind === 'A') {
      if (key.startsWith('LIGHT POTENTIOMETER') && /over|position|number/.test(u)) v /= 100;
      else if (key.includes('DEGREE') && /radian/.test(u)) v *= Math.PI / 180;
      else if (key === 'AMBIENT PRESSURE' && /millibar|hectopascal/.test(u)) v *= 33.8639;
      // valve positions are held as a share (0..1); the FUEL page asks for them in percent
      else if (key.startsWith('FUELSYSTEM VALVE OPEN') && u === 'percent') v *= 100;
    }
    if (/^bool/.test(u)) return v ? 1 : 0;
    return v;
  };
  const set = (name, unit, value) => {
    const [kind, key] = parse(name);
    const v = Number(value);
    if (!Number.isFinite(v)) return Promise.resolve();
    if (kind === 'L' || kind === 'A') {
      if (values.get(key) !== v) {
        written.set(key, { batch, at: performance.now() });
        unmarked = true;
      }
      values.set(key, v);
      send(`set ${v} ${key}`);
    } else if (kind === 'K') {
      send(`key ${v} ${String(name).slice(2)}`);
    } else if (kind === 'H') {
      send(`h ${String(name).slice(2)}`);
    }
    return Promise.resolve();
  };

  const registry = [];
  const registryIds = new Map();
  const idOf = (name, unit) => {
    const key = name + '|' + unit;
    let id = registryIds.get(key);
    if (id === undefined) {
      id = registry.push([name, unit]) - 1;
      registryIds.set(key, id);
    }
    return id;
  };

  window.SimVar = {
    GetRegisteredId: (n, u) => idOf(n, u),
    GetSimVarValue: get,
    GetSimVarValueFastReg: (id) => get(...registry[id]),
    GetSimVarValueFastRegString: (id) => {
      const v = get(registry[id][0], 'string');
      return typeof v === 'string' ? v : '';
    },
    SetSimVarValue: set,
    GetGameVarValue: (n) => (n === 'CAMERA STATE' ? 2 : n === 'FLIGHT NAVDATA DATE RANGE' ? '' : 0),
    GetGlobalVarValue: (n, u) => environment(n),
    SetGameVarValue: () => Promise.resolve(),
    IsReady: () => true,
  };
  window.simvar = {
    getValueReg: (id) => get(...registry[id]),
    getValueReg_String: (id) => window.SimVar.GetSimVarValueFastRegString(id),
    getValue_LatLongAlt: () => ({ lat: values.get('PLANE LATITUDE') || 0, long: values.get('PLANE LONGITUDE') || 0, alt: 0 }),
    getValue_LatLongAltPBH: () => ({ lla: { lat: 0, long: 0, alt: 0 }, pbh: { pitch: 0, bank: 0, heading: 0 } }),
    getValue_PBH: () => ({ pitch: 0, bank: 0, heading: 0 }),
    getValue_PID_STRUCT: () => ({}),
    getValue_XYZ: () => ({ x: 0, y: 0, z: 0 }),
  };

  const listeners = new Map();
  window.Coherent = {
    call(name, ...a) {
      // a sound a display or computer asks the cockpit to play (triple click, crickets ...)
      if (name === 'PLAY_INSTRUMENT_SOUND') send(`play ${a[0]}`);
      if (name === 'TRIGGER_KEY_EVENT') tune(String(a[0]), Number(a[2]) || 0);
      if (name.startsWith('setValueReg')) {
        const entry = registry[a[0]];
        if (entry) set(entry[0], entry[1], a[1]);
      }
      return Promise.resolve();
    },
    on(name, fn) {
      if (!listeners.has(name)) listeners.set(name, new Set());
      listeners.get(name).add(fn);
      return { clear: () => listeners.get(name).delete(fn) };
    },
    off(name, fn) {
      listeners.get(name)?.delete(fn);
    },
    trigger(name, ...a) {
      listeners.get(name)?.forEach((fn) => fn(...a));
    },
    translate: (s) => s,
  };
  window.engine = window.Coherent;

  /* ---- what the simulator shares between views: events, stored settings and web requests ---- */
  const host = (message) => window.busHost?.(JSON.stringify(message));
  const dataListeners = new Map();
  const viewListener = () => {
    const l = {
      on: (name, fn) => window.Coherent.on(name, fn),
      off: (name, fn) => window.Coherent.off(name, fn),
      call: () => Promise.resolve(),
      trigger() {},
      triggerToAllSubscribers: (...a) => {
        /* as in the simulator it arrives after the sender has finished: clearing a flight management
           message recalls it from inside its own removal, which would otherwise never end */
        setTimeout(() => window.Coherent.trigger(...a), 0);
        host({ k: 'trigger', a });
      },
      /* the generic data listener */
      onDataReceived(key, fn) {
        if (!dataListeners.has(key)) {
          dataListeners.set(key, []);
          host({ k: 'listen', key });
        }
        dataListeners.get(key).push(fn);
      },
      send(key, data) {
        host({ k: 'data', key, data });
      },
      unregister() {},
    };
    return l;
  };
  window.RegisterViewListener = (name, callback) => {
    const l = viewListener();
    if (callback) setTimeout(callback, 0);
    return l;
  };
  window.RegisterGenericDataListener = (callback) => window.RegisterViewListener('JS_LISTENER_GENERICDATA', callback);
  window.LaunchFlowEvent = (type, ...a) => {
    if (type === 'ON_MOUSERECT_HTMLEVENT' && a[0] === 'EB_EVENTS') host({ k: 'flow', a });
  };

  /* settings persist between runs and are the same in every view */
  const stored = new Map(Object.entries({ A32NX_CONFIG_SELF_TEST_TIME: '12', ...(window.TRAINER_STORE || {}) }));
  window.GetStoredData = (k) => stored.get(k) ?? '';
  window.SetStoredData = (k, v) => {
    if (stored.get(k) !== String(v)) {
      stored.set(k, String(v));
      host({ k: 'store', key: k, value: String(v) });
    }
  };
  window.SearchStoredData = () => [];
  window.DeleteStoredData = (k) => {
    stored.delete(k);
    host({ k: 'store', key: k, value: null });
  };

  /* the only web service the cockpit talks to is SimBrief, and the host fetches it */
  const requests = new Map();
  let requestId = 0;
  const pageFetch = window.fetch?.bind(window);
  window.fetch = (input, options) => {
    const url = String(input?.url ?? input);
    if (!/^https?:/i.test(url)) return pageFetch(input, options);
    if (!/^https:\/\/www\.simbrief\.com\/api\/xml\.fetcher\.php\?/i.test(url) || !window.busHost) {
      return Promise.reject(new TypeError('offline'));
    }
    return new Promise((resolve, reject) => {
      const id = `${Date.now()}-${++requestId}`;
      requests.set(id, (status, body) => {
        if (!status) reject(new TypeError(body || 'network error'));
        else resolve(new Response(body, { status, headers: { 'Content-Type': 'application/json' } }));
      });
      host({ k: 'net', id, url });
      setTimeout(() => requests.get(id)?.(0, 'timed out'), 30000);
    });
  };

  /* a view nobody can see may be given no animation frames: make sure the callback still runs */
  const nativeFrame = window.requestAnimationFrame.bind(window);
  const nativeCancel = window.cancelAnimationFrame.bind(window);
  const pending = new Map();
  let frameId = 0;
  window.requestAnimationFrame = (callback) => {
    const id = ++frameId;
    const entry = {};
    const run = (t) => {
      if (!pending.delete(id)) return;
      clearTimeout(entry.timer);
      nativeCancel(entry.frame);
      callback(t ?? performance.now());
    };
    pending.set(id, entry);
    entry.frame = nativeFrame(run);
    entry.timer = setTimeout(() => run(), 100);
    return id;
  };
  window.cancelAnimationFrame = (id) => {
    const entry = pending.get(id);
    if (!entry) return;
    pending.delete(id);
    clearTimeout(entry.timer);
    nativeCancel(entry.frame);
  };

  const fromBus = (message) => {
    if (message.k === 'data') dataListeners.get(message.key)?.forEach((fn) => fn(message.data));
    else if (message.k === 'trigger') window.Coherent.trigger(...message.a);
    else if (message.k === 'flow') window.Coherent.trigger('OnInteractionEvent', null, message.a);
    else if (message.k === 'store') {
      if (message.value === null) stored.delete(message.key);
      else stored.set(message.key, message.value);
    } else if (message.k === 'net') {
      const done = requests.get(message.id);
      requests.delete(message.id);
      done?.(message.status, message.body);
    }
  };

  const degreesAndMinutes = (value, width) => {
    const tenths = Math.round(Math.abs(value) * 600);
    return String(Math.floor(tenths / 600)).padStart(width, '0') + ((tenths % 600) / 10).toFixed(1).padStart(4, '0');
  };
  window.LatLongAlt = class {
    constructor(a = 0, b = 0, c = 0) {
      if (typeof a === 'object') ({ lat: a = 0, long: b = 0, alt: c = 0 } = a);
      Object.assign(this, { lat: a, long: b, alt: c });
    }
    toStringFloat() {
      return `${this.lat},${this.long}`;
    }
    /* "4047.1N" and "07358.0W" */
    latToDegreeString() {
      return degreesAndMinutes(this.lat, 2) + (this.lat < 0 ? 'S' : 'N');
    }
    longToDegreeString() {
      return degreesAndMinutes(this.long, 3) + (this.long < 0 ? 'W' : 'E');
    }
    toShortDegreeString() {
      return this.latToDegreeString() + this.longToDegreeString();
    }
    toDegreeString() {
      const [a, b] = [this.latToDegreeString(), this.longToDegreeString()];
      const spell = (t, n) => `${t.slice(-1)}${t.slice(0, n)}\u00b0${t.slice(n, -1)}`;
      return `${spell(a, 2)} ${spell(b, 3)}`;
    }
  };
  window.LatLong = window.LatLongAlt;
  window.LatLongAltPBH = window.PitchBankHeading = window.XYZ = class {
    constructor(o) {
      Object.assign(this, o);
    }
  };
  /* magnetic variation from the World Magnetic Model, 5 degree grid, tenths of a degree east */
  const variation = [1406,1349,1294,1239,1186,1133,1081,1030,980,930,882,834,787,740,694,648,603,558,514,470,426,383,339,296,253,210,167,124,81,38,-6,-49,-93,-137,-181,-225,-270,-315,-360,-406,-452,-499,-546,-593,-641,-690,-739,-788,-838,-889,-940,-992,-1044,-1097,-1151,-1206,-1261,-1317,-1374,-1431,-1489,-1547,-1606,-1665,-1724,-1784,1756,1697,1638,1579,1520,1463,1406,1349,1294,1239,1186,1133,1081,1030,980,930,882,834,787,740,694,648,603,558,514,470,426,383,339,296,253,210,167,124,81,38,-6,-49,-93,-137,-181,-225,-270,-315,-360,-406,-452,-499,-546,-593,-641,-690,-739,-788,-838,-889,-940,-992,-1044,-1097,-1151,-1206,-1261,-1317,-1374,-1431,-1489,-1547,-1606,-1665,-1724,-1784,1756,1697,1638,1579,1520,1463,1284,1222,1162,1106,1052,1000,951,903,857,813,769,727,686,645,605,565,526,487,449,411,373,335,298,260,223,185,148,111,73,36,-2,-41,-79,-118,-158,-198,-239,-280,-323,-365,-409,-452,-497,-542,-588,-634,-681,-728,-777,-826,-876,-926,-978,-1032,-1086,-1142,-1200,-1260,-1322,-1387,-1453,-1522,-1593,-1666,-1741,1784,1708,1633,1559,1487,1416,1349,1097,1036,982,932,886,843,802,764,728,692,658,624,591,558,525,492,459,425,392,358,325,291,258,225,192,159,126,93,60,27,-6,-40,-74,-109,-145,-182,-220,-259,-298,-339,-381,-423,-466,-509,-553,-597,-641,-686,-731,-777,-823,-870,-918,-968,-1020,-1073,-1130,-1190,-1255,-1325,-1400,-1483,-1574,-1671,-1775,1718,1611,1507,1409,1319,1237,1163,859,816,779,745,713,685,658,632,607,583,559,535,510,485,459,432,404,375,345,315,284,253,222,191,160,130,100,71,42,13,-16,-45,-75,-107,-139,-173,-209,-246,-284,-324,-364,-405,-447,-489,-531,-572,-614,-655,-696,-737,-777,-818,-860,-902,-946,-991,-1040,-1093,-1152,-1220,-1301,-1400,-1524,-1681,1735,1543,1371,1231,1121,1035,965,908,642,621,602,584,567,551,535,520,506,491,476,461,444,426,406,385,361,336,309,280,250,220,189,158,128,99,71,44,18,-7,-31,-56,-82,-110,-139,-170,-204,-239,-277,-316,-356,-396,-437,-477,-517,-556,-594,-631,-667,-701,-734,-767,-798,-829,-860,-890,-921,-952,-986,-1024,-1070,-1136,-1266,-1718,1126,916,833,782,745,715,688,664,489,482,474,465,456,448,439,431,424,416,408,399,390,378,364,347,328,305,280,252,222,191,158,126,95,65,38,12,-11,-33,-53,-74,-95,-118,-144,-172,-203,-237,-274,-312,-352,-392,-432,-471,-508,-544,-578,-609,-639,-665,-690,-711,-730,-746,-758,-766,-767,-760,-741,-698,-615,-452,-173,122,306,402,453,479,493,498,498,495,388,387,384,381,376,371,367,362,359,355,352,348,343,336,327,315,299,279,255,228,197,164,129,94,61,29,0,-25,-47,-66,-82,-98,-114,-132,-153,-177,-205,-238,-273,-311,-350,-389,-428,-465,-499,-531,-560,-586,-608,-626,-639,-649,-653,-652,-643,-625,-594,-548,-481,-389,-272,-138,-6,106,193,258,304,336,359,373,382,387,319,321,321,319,317,314,311,308,306,304,303,302,300,297,292,284,271,254,232,205,173,137,100,61,24,-11,-41,-67,-88,-104,-117,-129,-139,-151,-166,-185,-209,-238,-272,-309,-347,-385,-422,-456,-487,-514,-538,-556,-570,-578,-581,-578,-568,-549,-521,-483,-432,-369,-294,-212,-127,-45,30,95,149,194,230,259,280,296,307,315,269,272,273,273,271,269,267,265,263,262,262,261,261,260,258,252,243,228,207,180,147,109,68,26,-15,-52,-84,-110,-130,-145,-155,-163,-169,-175,-183,-196,-214,-238,-269,-303,-339,-375,-409,-440,-467,-489,-506,-517,-522,-521,-514,-499,-476,-445,-405,-356,-301,-240,-178,-118,-60,-7,41,84,123,156,185,209,228,244,255,263,230,233,235,235,235,234,232,230,228,227,226,226,226,225,224,220,213,200,180,153,120,80,36,-9,-52,-91,-124,-150,-169,-183,-191,-196,-199,-201,-203,-208,-218,-235,-259,-289,-321,-353,-384,-411,-433,-450,-461,-465,-463,-453,-437,-413,-383,-345,-301,-253,-203,-154,-107,-64,-25,11,44,75,103,129,153,173,191,205,216,224,198,202,204,205,205,204,203,201,199,197,195,194,194,193,192,189,183,171,152,126,91,50,4,-43,-87,-126,-158,-183,-201,-212,-220,-224,-225,-223,-220,-217,-217,-224,-239,-260,-287,-314,-341,-363,-382,-394,-400,-399,-392,-377,-356,-328,-295,-258,-217,-174,-133,-95,-61,-32,-5,19,42,65,88,109,129,146,162,175,185,193,173,176,178,179,179,179,178,176,174,172,170,168,166,165,164,161,155,144,125,98,63,21,-26,-73,-116,-154,-184,-207,-222,-232,-238,-240,-240,-235,-226,-215,-205,-200,-203,-214,-232,-253,-276,-296,-312,-323,-327,-325,-315,-299,-277,-251,-220,-186,-151,-116,-83,-55,-31,-12,6,22,39,57,75,93,110,125,140,152,161,168,152,154,156,157,157,157,157,156,154,151,148,146,143,141,140,137,130,119,100,73,37,-5,-51,-97,-139,-175,-202,-222,-234,-242,-245,-244,-240,-231,-217,-199,-180,-164,-155,-155,-163,-178,-197,-216,-233,-244,-250,-249,-241,-227,-209,-186,-160,-132,-103,-75,-49,-28,-12,0,11,22,34,49,64,79,95,109,122,133,142,148,135,137,138,138,139,139,138,138,136,133,130,127,124,122,120,116,110,98,78,51,15,-28,-72,-116,-155,-188,-212,-228,-238,-241,-240,-235,-226,-212,-193,-170,-146,-124,-107,-98,-99,-107,-122,-139,-157,-171,-179,-181,-177,-167,-153,-135,-115,-92,-69,-46,-26,-11,0,7,13,20,29,41,54,69,83,96,108,118,126,132,122,123,123,123,123,123,123,122,121,118,115,112,109,107,104,100,93,80,60,32,-4,-45,-88,-129,-165,-194,-215,-228,-233,-232,-226,-216,-201,-183,-160,-136,-111,-87,-68,-55,-50,-53,-63,-78,-95,-110,-121,-126,-125,-120,-110,-98,-82,-65,-46,-28,-12,-1,6,9,12,16,23,33,46,59,73,86,97,107,114,120,112,113,112,111,110,110,110,109,108,106,103,100,97,95,92,87,80,66,45,16,-19,-59,-99,-137,-170,-196,-213,-222,-223,-217,-206,-190,-171,-150,-127,-103,-80,-59,-41,-27,-18,-17,-23,-35,-50,-65,-77,-84,-86,-84,-79,-70,-59,-46,-31,-16,-4,4,8,9,9,11,16,26,38,51,64,77,88,98,105,110,105,105,103,102,101,100,100,100,99,97,94,91,89,86,83,78,69,54,32,3,-31,-69,-107,-141,-171,-193,-207,-212,-209,-199,-183,-164,-142,-119,-97,-76,-56,-38,-22,-8,1,5,2,-7,-20,-34,-46,-54,-57,-58,-55,-50,-43,-33,-21,-10,0,5,7,6,4,5,9,18,30,43,56,69,81,91,98,103,100,99,97,95,94,93,93,93,93,91,89,86,83,80,76,70,60,44,22,-7,-41,-76,-111,-143,-169,-188,-198,-199,-193,-179,-161,-139,-116,-94,-73,-54,-38,-23,-9,3,13,18,17,10,-1,-13,-24,-32,-36,-38,-38,-35,-31,-24,-16,-7,0,4,3,1,-2,-3,1,9,21,34,48,61,74,84,93,98,96,96,94,92,90,89,90,90,90,89,87,84,81,77,72,65,53,36,12,-16,-49,-82,-115,-143,-166,-181,-188,-186,-176,-161,-141,-119,-96,-74,-55,-38,-24,-11,0,11,20,25,26,21,12,2,-8,-16,-21,-24,-25,-24,-22,-18,-12,-6,-2,0,-2,-6,-10,-11,-8,0,11,24,38,52,65,77,87,93,91,92,91,90,89,88,89,90,91,90,88,85,81,77,71,61,48,29,4,-24,-56,-88,-117,-143,-162,-173,-177,-172,-161,-144,-124,-102,-80,-59,-41,-25,-13,-2,7,17,25,31,32,29,21,12,3,-4,-9,-12,-14,-15,-15,-13,-10,-6,-4,-5,-8,-13,-18,-20,-18,-11,-1,13,27,42,56,69,80,87,86,89,90,89,89,90,92,93,95,94,93,90,85,79,71,60,44,23,-3,-32,-63,-93,-120,-142,-157,-165,-166,-159,-147,-130,-110,-89,-67,-47,-30,-16,-5,5,13,22,29,34,36,34,28,20,12,5,0,-3,-5,-7,-8,-8,-8,-7,-7,-10,-15,-21,-27,-31,-29,-24,-14,-1,13,29,44,58,71,80,80,85,88,89,91,93,96,99,101,101,100,97,91,84,74,60,42,19,-8,-38,-69,-97,-122,-141,-153,-158,-156,-148,-134,-118,-99,-78,-58,-39,-22,-9,2,11,19,26,33,38,40,38,33,26,19,14,9,6,3,0,-2,-4,-5,-7,-10,-15,-22,-30,-37,-42,-42,-37,-28,-16,-2,14,30,46,60,71,71,79,85,89,93,98,102,106,109,110,109,106,100,91,79,63,42,16,-13,-44,-74,-102,-125,-141,-150,-152,-148,-138,-125,-108,-90,-71,-51,-33,-17,-3,8,16,23,30,36,41,43,42,39,33,27,22,18,15,12,8,5,1,-2,-7,-13,-20,-30,-40,-48,-54,-56,-52,-44,-33,-18,-3,14,31,47,60,61,72,82,89,96,103,109,114,118,120,119,116,109,99,85,66,43,15,-16,-49,-80,-107,-128,-142,-149,-149,-143,-132,-119,-102,-85,-66,-47,-29,-13,1,12,21,28,34,40,45,47,48,45,41,37,33,29,26,22,18,13,8,1,-6,-15,-26,-38,-50,-60,-67,-70,-67,-60,-50,-36,-20,-3,15,32,48,50,64,77,88,98,107,116,123,128,130,130,126,119,107,91,71,44,14,-20,-53,-85,-112,-132,-145,-150,-149,-142,-130,-116,-100,-83,-64,-46,-28,-11,3,15,24,32,39,45,49,53,54,54,51,49,46,42,39,35,30,23,15,6,-5,-18,-31,-46,-60,-72,-81,-84,-83,-77,-66,-53,-37,-19,-1,17,34,39,56,72,86,100,112,122,131,137,140,140,136,128,116,98,75,46,13,-23,-59,-92,-119,-139,-151,-155,-153,-145,-133,-118,-102,-84,-66,-47,-29,-12,3,16,27,35,43,50,55,60,63,65,65,64,62,60,56,51,44,35,24,12,-3,-20,-37,-55,-72,-85,-95,-99,-98,-93,-82,-69,-53,-35,-17,2,21,29,48,67,84,101,115,128,138,146,150,151,147,138,125,105,80,48,12,-27,-65,-100,-128,-148,-160,-163,-161,-152,-140,-125,-108,-90,-71,-51,-33,-15,1,16,28,38,48,56,63,70,75,79,82,83,83,81,78,71,63,51,36,19,-1,-22,-44,-65,-84,-99,-109,-114,-113,-107,-97,-84,-68,-50,-31,-11,9,20,42,62,82,101,118,133,145,154,160,161,158,149,134,113,84,49,9,-34,-75,-112,-141,-162,-173,-177,-174,-165,-152,-137,-119,-100,-80,-60,-40,-20,-3,14,28,41,53,64,74,83,91,98,104,108,109,108,104,97,85,70,51,29,3,-23,-50,-75,-96,-113,-124,-129,-128,-122,-111,-97,-81,-62,-43,-22,-1,13,35,58,80,100,119,136,151,162,169,172,169,160,144,120,88,49,4,-44,-89,-129,-160,-181,-193,-196,-192,-183,-170,-153,-135,-114,-93,-71,-50,-29,-9,10,28,44,60,74,88,100,112,122,131,137,141,141,137,129,115,96,71,43,11,-23,-55,-84,-109,-127,-138,-143,-142,-135,-124,-110,-93,-74,-53,-32,-10,6,30,53,77,99,120,139,155,168,177,181,179,171,153,127,91,45,-7,-61,-111,-154,-187,-208,-219,-222,-218,-207,-193,-175,-155,-133,-110,-86,-63,-39,-16,6,27,48,68,87,105,122,137,152,164,173,179,181,178,169,153,130,100,64,24,-18,-57,-92,-120,-141,-153,-158,-156,-149,-137,-122,-105,-85,-64,-41,-18,-3,22,47,72,96,118,139,157,172,182,188,187,178,159,129,87,33,-27,-89,-146,-191,-224,-245,-255,-256,-249,-237,-220,-201,-178,-154,-129,-103,-76,-50,-23,3,29,54,78,102,125,146,167,186,202,215,225,229,228,220,204,178,143,99,48,-4,-54,-96,-130,-154,-168,-173,-172,-164,-152,-136,-118,-98,-75,-52,-28,-15,11,37,63,88,111,133,152,168,180,186,185,174,152,116,65,2,-69,-138,-198,-244,-275,-292,-298,-295,-285,-269,-250,-227,-202,-175,-147,-118,-88,-58,-28,3,33,62,92,120,148,175,200,224,245,263,278,287,291,287,273,249,211,160,98,31,-35,-91,-134,-165,-182,-190,-190,-182,-170,-154,-135,-114,-91,-66,-41,-36,-9,18,44,69,93,114,133,148,158,162,157,140,110,63,0,-75,-152,-221,-276,-314,-336,-345,-344,-335,-320,-300,-276,-250,-221,-191,-160,-127,-94,-60,-26,8,42,76,110,143,175,207,237,266,293,318,339,356,368,373,369,354,322,273,203,117,26,-56,-122,-167,-195,-209,-211,-206,-195,-179,-159,-137,-114,-88,-62,-81,-54,-29,-5,18,39,57,70,78,79,71,51,17,-32,-96,-168,-239,-300,-347,-378,-395,-400,-396,-384,-367,-345,-320,-292,-261,-229,-195,-161,-125,-89,-52,-15,23,60,98,135,173,210,246,282,316,350,382,412,440,465,485,500,507,502,481,437,360,247,108,-25,-125,-189,-224,-240,-242,-234,-221,-202,-181,-158,-133,-107,-303,-284,-268,-257,-250,-250,-256,-269,-290,-319,-353,-390,-426,-459,-485,-503,-513,-516,-511,-501,-486,-466,-443,-417,-388,-357,-324,-290,-255,-218,-181,-143,-104,-64,-24,16,57,98,140,181,223,264,306,348,390,431,473,514,555,596,637,677,716,755,792,829,863,894,921,938,933,849,245,-357,-442,-451,-439,-419,-395,-371,-347,-324,-303,-284,-268,-257,-250,-250,-256,-269,-290,-319,-353,-390,-426,-459,-485,-503,-513,-516,-511,-501,-486,-466,-443,-417,-388,-357,-324,-290,-255,-218,-181,-143,-104,-64,-24,16,57,98,140,181,223,264,306,348,390,431,473,514,555,596,637,677,716,755,792,829,863,894,921,938,933,849,245,-357,-442,-451,-439,-419,-395,-371,-347,-324];
  window.Facilities = {
    getMagVar(lat, lon) {
      const y = Math.min(Math.max((Number(lat) + 90) / 5, 0), 35.999);
      const x = (((Number(lon) + 180) % 360) + 360) % 360 / 5;
      const [i, j] = [Math.floor(y), Math.floor(x)];
      const at = (row, col) => variation[row * 72 + (col % 72)];
      const near = at(i, j);
      const turn = (v) => near + ((((v - near + 1800) % 3600) + 3600) % 3600) - 1800;
      const [fy, fx] = [y - i, x - j];
      const low = near + (turn(at(i, j + 1)) - near) * fx;
      const high = turn(at(i + 1, j)) + (turn(at(i + 1, j + 1)) - turn(at(i + 1, j))) * fx;
      const v = (low + (high - low) * fy) / 10;
      return ((v + 540) % 360) - 180;
    },
  };
  window.Utils = {
    leadingZeros: (v, n) => String(Math.trunc(v)).padStart(n, '0'),
    Clamp: (v, a, b) => Math.min(Math.max(v, a), b),
    Translate: (s) => s,
    RemoveAllChildren: (e) => e.replaceChildren(),
    generateGUID: () => crypto.randomUUID(),
  };
  const rad = Math.PI / 180;
  const EARTH_NM = 3440.065;
  /* positions as {lat, long} or as two numbers each */
  const pair = (a, b, c, d) =>
    typeof a === 'object' ? [a.lat, a.long ?? a.lon, b.lat, b.long ?? b.lon] : [a, b, c, d];
  window.Avionics = {
    Utils: {
      DEG2RAD: rad,
      RAD2DEG: 180 / Math.PI,
      diffAngle: (a, b) => ((((b - a) % 360) + 540) % 360) - 180,
      clampAngle: (a) => ((a % 360) + 360) % 360,
      formatRunway: (text) => String(text).trim().replace(/^(\d)(\D|$)/, '0$1$2'),
      make_adf_bcd32: (hz) => parseInt(String(Math.round(hz / 100)), 16) * 0x100,
      computeGreatCircleDistance(...p) {
        const [a, b, c, d] = pair(...p).map((v) => v * rad);
        const h = Math.sin((c - a) / 2) ** 2 + Math.cos(a) * Math.cos(c) * Math.sin((d - b) / 2) ** 2;
        return 2 * EARTH_NM * Math.asin(Math.min(1, Math.sqrt(h)));
      },
      computeGreatCircleHeading(...p) {
        const [a, b, c, d] = pair(...p).map((v) => v * rad);
        const h = Math.atan2(Math.sin(d - b) * Math.cos(c), Math.cos(a) * Math.sin(c) - Math.sin(a) * Math.cos(c) * Math.cos(d - b));
        return (h / rad + 360) % 360;
      },
      bearingDistanceToCoordinates(bearing, distance, lat, lon) {
        const [t, r, a, b] = [bearing * rad, distance / EARTH_NM, lat * rad, lon * rad];
        const c = Math.asin(Math.sin(a) * Math.cos(r) + Math.cos(a) * Math.sin(r) * Math.cos(t));
        const d = b + Math.atan2(Math.sin(t) * Math.sin(r) * Math.cos(a), Math.cos(r) - Math.sin(a) * Math.sin(c));
        return new window.LatLongAlt(c / rad, ((d / rad + 540) % 360) - 180);
      },
      lerpAngle: (a, b, t) => a + (((b - a + 540) % 360) - 180) * t,
      diffAndSet: (e, v) => {
        if (e && e.textContent !== v) e.textContent = v;
      },
      diffAndSetAttribute: (e, n, v) => {
        if (e && e.getAttribute(n) !== v + '') e.setAttribute(n, v);
      },
    },
    SVG: { NS: 'http://www.w3.org/2000/svg' },
    /* a curve through points, interpolated between neighbours */
    Curve: class {
      constructor() {
        this.points = [];
        this.interpolationFunction = (a, b, t) => a + (b - a) * t;
      }
      add(k, v) {
        this.points.push([k, v]);
        this.points.sort((a, b) => a[0] - b[0]);
      }
      evaluate(k) {
        const p = this.points;
        if (!p.length) return 0;
        if (k <= p[0][0]) return p[0][1];
        for (let i = 1; i < p.length; i++) {
          if (k <= p[i][0]) return this.interpolationFunction(p[i - 1][1], p[i][1], (k - p[i - 1][0]) / (p[i][0] - p[i - 1][0]));
        }
        return p[p.length - 1][1];
      }
    },
    CurveTool: { NumberInterpolation: (a, b, t) => a + (b - a) * t },
  };
  const read = (name, unit = 'number') => window.SimVar.GetSimVarValue(name, unit);
  window.Simplane = new Proxy(
    {
      getIsGrounded: () => true,
      getEngineCount: () => 2,
      getAltitude: () => read('INDICATED ALTITUDE', 'feet'),
      getAmbientTemperature: () => read('AMBIENT TEMPERATURE', 'celsius'),
      getGroundSpeed: () => read('GPS GROUND SPEED', 'knots'),
      getPressureValue: (unit) => {
        const hpa = read('KOHLSMAN SETTING MB:1', 'millibars') || 1013.25;
        return /inch|inhg/i.test(unit || '') ? hpa / 33.8639 : hpa;
      },
      getPressureSelectedMode: () => 'QNH',
      getAutoPilotSelectedAltitudeLockValue: () => read('L:A32NX_TRAINER_FCU_ALT'),
      getAutoPilotDisplayedAltitudeLockValue: () => read('L:A32NX_TRAINER_FCU_ALT'),
      getAutoPilotAirspeedManaged: () => !read('L:A32NX_TRAINER_FCU_SPD_SELECTED', 'bool'),
      getAutoPilotAirspeedSelected: () => !!read('L:A32NX_TRAINER_FCU_SPD_SELECTED', 'bool'),
      getAutoPilotAirspeedHoldValue: () => read('L:A32NX_TRAINER_FCU_SPD'),
    },
    { get: (t, k) => t[k] || (() => 0) },
  );
  const names = (list) => Object.fromEntries(list.flatMap((n, i) => [[n, i], [i, n]]));
  window.RunwayDesignator = names(['RUNWAY_DESIGNATOR_NONE', 'RUNWAY_DESIGNATOR_LEFT', 'RUNWAY_DESIGNATOR_RIGHT', 'RUNWAY_DESIGNATOR_CENTER', 'RUNWAY_DESIGNATOR_WATER', 'RUNWAY_DESIGNATOR_A', 'RUNWAY_DESIGNATOR_B']);
  window.GameState = { mainmenu: 0, loading: 1, briefing: 2, ingame: 3 };
  window.Aircraft = { A320_NEO: 1 };
  window.EmptyCallback = { Void() {}, Boolean() {} };

  const frames = [];
  window.BaseInstrument = class extends HTMLElement {
    constructor() {
      super();
      this.deltaTime = 16;
      // which of a pair this is: 1 captain's side, 2 first officer's
      this.instrumentIndex = Number(window.INSTRUMENT_INDEX || 1);
    }
    connectedCallback() {
      const mount = this.templateID.replace('A32NX_', '') + '_CONTENT';
      if (!document.getElementById(mount)) {
        const e = document.createElement('div');
        e.id = mount;
        e.innerHTML = '<h1></h1>';
        this.appendChild(e);
      }
      frames.push(this);
    }
    Update() {}
    getGameState() {
      return 3;
    }
    getChildById(id) {
      return this.querySelector('#' + id);
    }
  };
  window.registerInstrument = (tag, cls) => {
    customElements.define(tag, cls);
    const panel = document.querySelector('vcockpit-panel');
    const e = document.createElement(tag);
    e.setAttribute('url', `instrument.html?Index=${window.INSTRUMENT_INDEX || 1}`);
    panel.appendChild(e);
  };

  let last = performance.now();
  const loop = () => {
    const t = performance.now();
    const delta = t - last;
    last = t;
    for (const f of frames) {
      f.deltaTime = delta;
      try {
        f.Update();
      } catch (e) {
        report(e);
      }
    }
    document.getElementById('MSFS_REACT_MOUNT')?.parentElement.dispatchEvent(new CustomEvent('update'));
  };
  setInterval(loop, 50);

  const errors = new Map();
  function report(e) {
    const m = String((e && (e.stack || e.message)) || e).slice(0, 400);
    errors.set(m, (errors.get(m) || 0) + 1);
  }
  window.addEventListener('error', (e) => report(e.error || e.message));
  window.addEventListener('unhandledrejection', (e) => report(e.reason));

  /* a screen whose display computer is lost shows one diagonal line (FCOM DSC-31-05-50); its colour is an estimate */
  const LOST = window.INSTRUMENT_INDEX === 2 ? undefined
    : { PFD: 'TRAINER_DMC_CAPT_LOST', ND: 'TRAINER_DMC_CAPT_LOST', EWD: 'TRAINER_DMC_EWD_LOST' }[PAGE];
  if (LOST) {
    subscribe(LOST);
    const feed = FEEDS['ELEC_AC_ESS_BUS_IS_POWERED'];
    subscribe(feed);
    let line = null;
    setInterval(() => {
      const lost = !!values.get(LOST) && !!values.get(feed);
      if (lost && !line) {
        line = document.createElement('div');
        line.style.cssText = 'position:fixed;inset:0;z-index:9999;background:#000';
        line.innerHTML = '<svg viewBox="0 0 768 768" width="100%" height="100%"><path d="M40 728 728 40" stroke="#fff" stroke-width="4"/></svg>';
        document.body.appendChild(line);
      }
      if (line) line.style.display = lost ? 'block' : 'none';
    }, 200);
  }

  /* FlyByWire's standby instrument keeps its picture for ten seconds without power; a dark glass goes dark at once */
  if (PAGE === 'ISIS') {
    subscribe('TRAINER_FEED_ISIS');
    setInterval(() => {
      document.body.style.visibility = values.has('TRAINER_FEED_ISIS') && !values.get('TRAINER_FEED_ISIS') ? 'hidden' : '';
    }, 100);
  }

  /* ---- touches and typing on the EFB's glass ---- */
  let pressed = null;
  const pointer = (element, type, x, y, buttons) => {
    const Kind = type.startsWith('pointer') ? PointerEvent : MouseEvent;
    element.dispatchEvent(new Kind(type, { bubbles: true, cancelable: true, composed: true, view: window, clientX: x,
      clientY: y, button: 0, buttons, pointerId: 1, pointerType: 'mouse', isPrimary: true }));
  };
  const editable = (e) => e && (e.tagName === 'INPUT' || e.tagName === 'TEXTAREA');
  const type = (key) => {
    const target = document.activeElement && document.activeElement !== document.body ? document.activeElement : document.body;
    const init = { key, bubbles: true, cancelable: true, keyCode: key === 'Enter' ? 13 : key === 'Backspace' ? 8 : key.toUpperCase().charCodeAt(0) };
    const wanted = target.dispatchEvent(new KeyboardEvent('keydown', init));
    if (editable(target) && wanted) {
      if (key.length === 1) target.dispatchEvent(new KeyboardEvent('keypress', { ...init, charCode: key.charCodeAt(0), keyCode: key.charCodeAt(0) }));
      let value = target.value;
      if (key.length === 1) value += key;
      else if (key === 'Backspace') value = value.slice(0, -1);
      if (value !== target.value && !(target.maxLength > 0 && value.length > target.maxLength)) {
        const proto = target.tagName === 'INPUT' ? HTMLInputElement.prototype : HTMLTextAreaElement.prototype;
        Object.getOwnPropertyDescriptor(proto, 'value').set.call(target, value);
        target.dispatchEvent(new Event('input', { bubbles: true }));
      }
      if (key === 'Enter' || key === 'Escape') target.blur();
    }
    target.dispatchEvent(new KeyboardEvent('keyup', init));
  };
  const input = (m) => {
    if (m.type === 'key') return type(String(m.key));
    const x = Number(m.x);
    const y = Number(m.y);
    const element = pressed && m.type !== 'down' ? pressed.element : document.elementFromPoint(x, y);
    if (!element) return;
    if (m.type === 'down') {
      pressed = { element, x, y };
      pointer(element, 'pointerdown', x, y, 1);
      pointer(element, 'mousedown', x, y, 1);
      const field = element.closest?.('input, textarea');
      if (field) field.focus();
      else if (editable(document.activeElement)) document.activeElement.blur();
    } else if (m.type === 'move') {
      const under = document.elementFromPoint(x, y) || element;
      pointer(pressed ? element : under, 'pointermove', x, y, pressed ? 1 : 0);
      pointer(pressed ? element : under, 'mousemove', x, y, pressed ? 1 : 0);
    } else if (m.type === 'up') {
      pointer(element, 'pointerup', x, y, 0);
      pointer(element, 'mouseup', x, y, 0);
      const under = document.elementFromPoint(x, y);
      if (pressed && under && (element === under || element.contains(under) || under.contains(element))) {
        pointer(element.contains(under) ? under : element, 'click', x, y, 0);
      }
      pressed = null;
    } else if (m.type === 'wheel') {
      for (let e = element; e; e = e.parentElement) {
        if (e.scrollHeight > e.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(e).overflowY)) {
          e.scrollTop += Number(m.delta);
          break;
        }
      }
    }
  };

  /* while a box on the EFB has the cursor, the cockpit sends the keyboard there */
  if (/\/EFB\.html$/.test(location.pathname)) {
    let typing = -1;
    setInterval(() => {
      const now = editable(document.activeElement) ? 1 : 0;
      if (now !== typing) set('L:A32NX_TRAINER_EFB_TYPING', 'number', (typing = now));
    }, 150);
  }

  /* ---- an imported SimBrief plan moves the aircraft to its departure airport and sets that weather ---- */
  window.TRAINER_SIMBRIEF = (plan) => {
    const origin = plan?.origin;
    if (!origin || !Number.isFinite(Number(origin.pos_lat))) return;
    const metar = String(plan.weather?.orig_metar || '');
    const wind = /\b(\d{3}|VRB)(\d{2,3})(?:G\d+)?(KT|MPS)\b/.exec(metar);
    const temperature = /\s(M?\d{2})\/(M?\d{2})?(?=\s|$)/.exec(metar);
    const hpa = /\bQ(\d{4})\b/.exec(metar);
    const inches = /\bA(\d{4})\b/.exec(metar);
    const put = (name, value) => set(`L:A32NX_TRAINER_${name}`, 'number', value);
    put('DEP_LAT', Number(origin.pos_lat));
    put('DEP_LON', Number(origin.pos_long));
    put('DEP_ELEV', Number(origin.elevation) || 0);
    put('DEP_HDG', (parseInt(origin.plan_rwy, 10) || 0) * 10);
    put('DEP_WIND_DIR', wind && wind[1] !== 'VRB' ? Number(wind[1]) : 0);
    put('DEP_WIND_KT', wind ? Number(wind[2]) * (wind[3] === 'MPS' ? 1.944 : 1) : 0);
    put('DEP_TEMP', temperature ? Number(temperature[1].replace('M', '-')) : 15);
    put('DEP_QNH', hpa ? Number(hpa[1]) : inches ? Number(inches[1]) * 0.338639 : 1013);
    /* the sky as reported now (not the forecast part): 1 clear, 2 scattered, 3 broken, 4 overcast, 0 unknown */
    const present = metar.split(/\s(?:TEMPO|BECMG|RMK)\b/)[0];
    const reported = (codes) => new RegExp(`(?:^|\\s)(?:${codes})(?=\\s|\\d|/|=|$)`).test(present);
    put('DEP_SKY', reported('OVC|VV') ? 4 : reported('BKN') ? 3 : reported('FEW|SCT') ? 2
      : reported('CAVOK|SKC|CLR|NSC|NCD') ? 1 : 0);
    /* rain reported now at the aerodrome: 1 light (or drizzle), 2 moderate, 3 heavy, 0 none. "VC" (near) does not count */
    const falling = /(?:^|\s)([+-])?(?:SH|TS|FZ)?(?:RA|DZ)[A-Z]{0,4}(?=\s|=|$)/.exec(present);
    put('DEP_RAIN', !falling ? 0 : /DZ/.test(falling[0]) ? 1 : falling[1] === '+' ? 3 : falling[1] === '-' ? 1 : 2);
    put('PLAN_OTHER_TYPE', /^(A320|A20N)$/.test(plan.aircraft?.icaocode || '') ? 0 : 1);
    put('DEP_SEQUENCE', 1 + (Date.now() % 1000000));
  };

  window.SIM = {
    errors,
    subscribed,
    values,
    input,
    /* messages from the other views and from the host, one JSON array at a time */
    bus(text) {
      for (const message of JSON.parse(text)) {
        try {
          fromBus(message);
        } catch (e) {
          report(e);
        }
      }
    },
    /* load the display only after the aircraft's current state has arrived */
    start(script) {
      let loaded = false;
      const load = () => {
        if (loaded) return;
        loaded = true;
        clearInterval(ask);
        for (const src of [].concat(script)) {
          const e = document.createElement('script');
          e.src = src;
          e.async = false;
          document.body.appendChild(e);
        }
      };
      this.ready = load;
      const ask = setInterval(() => send('snapshot'), 250);
      send('snapshot');
      setTimeout(load, 8000);
    },
    /* text lines exactly as the systems process sends them */
    apply(text) {
      for (const line of text.split('\n')) {
        if (!line) continue;
        if (line[0] === '@') {
          const [kind, name] = line.split('\t');
          if (kind === '@K') acknowledged = Number(name);
          if (kind === '@R') window.SIM.ready?.();
          if (kind === '@H') {
            for (const f of frames) f.onInteractionEvent?.([name]);
            const root = document.getElementById('MSFS_REACT_MOUNT')?.parentElement;
            root?.dispatchEvent(new CustomEvent(name, { detail: name }));
            window.Coherent.trigger('OnInteractionEvent', null, [name]);
          }
          continue;
        }
        const tab = line.indexOf('\t');
        const key = line.slice(tab + 1);
        const own = written.get(key);
        if (own) {
          // the time limit covers a lost message
          if (own.batch > acknowledged && performance.now() - own.at < 3000) continue;
          written.delete(key);
        }
        values.set(key, Number(line.slice(0, tab)));
      }
    },
    resubscribe() {
      for (const k of subscribed) send('sub ' + k);
    },
  };
})();
