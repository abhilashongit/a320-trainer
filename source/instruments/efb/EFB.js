
(() => {
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const screens = ['off', 'boot', 'id', 'import', 'welcome', 'app'];
  const hint = $('#hint'), vid = $('#vid'), reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const KEY = { 'efb-simbrief-id': 'A32NX_CONFIG_OVERRIDE_SIMBRIEF_USERID', 'efb-name': 'TRAINER_EFB_NAME', 'efb-theme': 'TRAINER_EFB_THEME', 'efb-focus': 'TRAINER_EFB_FOCUS', 'efb-bri': 'TRAINER_EFB_BRIGHTNESS', 'efb-colour': 'TRAINER_EFB_COLOUR', 'efb-nits': 'TRAINER_EFB_NITS_PREF', 'efb-smudge': 'TRAINER_EFB_SMUDGE_PREF', 'efb-autofill': 'TRAINER_EFB_AUTOFILL' };
  const store = {
    get(k) { try { if (window.GetStoredData && KEY[k]) { const v = window.GetStoredData(KEY[k]); return v === '' ? null : v; } return localStorage.getItem(k); } catch { return null; } },
    set(k, v) { try { if (window.SetStoredData && KEY[k]) { if (v == null) window.DeleteStoredData(KEY[k]); else window.SetStoredData(KEY[k], String(v)); } else v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch {} }
  };
  const S = { screen: 'off', booted: false, plan: false, id: (v => /^\d{6}$/.test(String(v)) ? String(v) : null)(store.get('efb-simbrief-id')), src: 'sample', refCtl: null, name: store.get('efb-name'), fail: false, failNext: false, timers: [], tt: [], refreshing: false, refreshN: 0, cfg: 1, pax: 138, edited: false };
  const later = (fn, ms) => { const t = setTimeout(fn, ms); S.timers.push(t); return t; };
  const clearTimers = () => { S.timers.forEach(clearTimeout); S.timers = []; };
  const tlater = (fn, ms) => { const t = setTimeout(fn, ms); S.tt.push(t); return t; };
  const p2 = n => String(n).padStart(2, '0'), p3 = n => String(n).padStart(3, '0');
  const fmt = n => Number(n).toLocaleString('en-US');
  const ready = () => !!(S.id && S.name);
  const BAT = 82; /* sample level: a WKWebView has no battery API */


  /* ---------- touch sliders ---------- */
  const clampN = (v, a, b) => Math.max(a, Math.min(b, v));
  function mkSld(el, o) {
    el.classList.add('sld'); el.setAttribute('role', 'slider'); el.tabIndex = 0; el.innerHTML = '<b class="trk"><i></i></b><u></u>';
    const draw = () => {
      const v = o.get(), f = (v - o.min) / (o.max - o.min);
      el.style.setProperty('--v', (f * 100).toFixed(2));
      el.setAttribute('aria-valuemin', o.min); el.setAttribute('aria-valuemax', o.max); el.setAttribute('aria-valuenow', v);
      if (o.text) el.setAttribute('aria-valuetext', o.text(v));
    };
    const at = x => {
      const r = el.getBoundingClientRect(), k = r.width / (el.offsetWidth || r.width), pad = (el.classList.contains('flat') ? 0 : 14) * k;
      const f = clampN((x - r.left - pad) / Math.max(1, r.width - 2 * pad), 0, 1);
      return clampN(Math.round((o.min + f * (o.max - o.min)) / o.step) * o.step, o.min, o.max);
    };
    let drag = false;
    el.addEventListener('pointerdown', e => { drag = true; o.set(at(e.clientX), false); });
    document.addEventListener('pointermove', e => { if (drag) o.set(at(e.clientX), false); });
    document.addEventListener('pointerup', e => { if (drag) { drag = false; o.set(at(e.clientX), true); } });
    el.addEventListener('keydown', e => {
      const d = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 10, PageDown: -10 }[e.key];
      if (d == null) { if (e.key === 'Home' || e.key === 'End') { e.preventDefault(); o.set(e.key === 'Home' ? o.min : o.max, true); } return; }
      e.preventDefault(); o.set(clampN(o.get() + d * o.step, o.min, o.max), true);
    });
    el.draw = draw; draw(); return el;
  }

  /* ---------- own colours: accent, vividness, surface tint ---------- */
  const PRESETS = [['default', 'Default', null], ['teal', 'Teal', 185], ['green', 'Green', 150], ['amber', 'Amber', 85], ['orange', 'Orange', 50], ['rose', 'Rose', 5], ['violet', 'Violet', 300], ['indigo', 'Indigo', 265], ['graphite', 'Graphite', 255]];
  const TINTS = { cool: [255, 1], neutral: [255, 0], warm: [70, 1.15], green: [160, 1], violet: [300, 1] };
  const COL0 = { p: 'default', hue: 215, viv: 100, tint: 'cool' };
  let COL = { ...COL0 };
  try { const c = JSON.parse(store.get('efb-colour') || '{}'); if (c && typeof c === 'object') COL = { ...COL0, ...c }; } catch {}
  COL.hue = clampN(Math.round(+COL.hue) || 215, 0, 360); COL.viv = clampN(Math.round(+COL.viv) || 100, 20, 160);
  if (!(COL.tint in TINTS)) COL.tint = 'cool';
  if (!PRESETS.some(p => p[0] === COL.p) && COL.p !== 'custom') COL.p = 'default';
  const hexToOk = hex => {
    const [r, g, b] = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(c => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4);
    const l = Math.cbrt(.4122214708 * r + .5363325363 * g + .0514459929 * b), m = Math.cbrt(.2119034982 * r + .6806995451 * g + .1073969566 * b), s = Math.cbrt(.0883024619 * r + .2817188376 * g + .6299787005 * b);
    const A = 1.9779984951 * l - 2.428592205 * m + .4505937099 * s, B = .0259040371 * l + .7827717662 * m - .808675766 * s;
    return { C: Math.hypot(A, B), h: (Math.atan2(B, A) * 180 / Math.PI + 360) % 360 };
  };
  const BASE = { dark: { acc: [.84, .10], hi: [.89, .09], on: [.18, .03], f2: [.70, .10], f3: [.57, .08] }, light: { acc: [.50, .15], hi: [.44, .15], on: null, f2: [.62, .12], f3: [.72, .08] } };
  const ok3 = (l, c, h) => `oklch(${l} ${(Math.min(c, .2)).toFixed(4)} ${h})`;
  const accentSet = (dark, hue, viv) => {
    const B = BASE[dark ? 'dark' : 'light'], k = viv / 100, f = x => ok3(x[0], x[1] * k, hue);
    return { '--accent': f(B.acc), '--accent-hi': f(B.hi), '--on-accent': B.on ? ok3(B.on[0], B.on[1] * k, (hue + 25) % 360) : 'oklch(1 0 0)', '--f2': f(B.f2), '--f3': f(B.f3) };
  };
  const defHue = dark => dark ? 215 : 240;
  const swatches = $('#sw-acc');
  function applyColours() {
    const root = document.documentElement, st = root.style, dark = root.dataset.theme === 'dark';
    const props = accentSet(dark, 0, 100);
    for (const k of Object.keys(props)) st.removeProperty(k);
    st.removeProperty('--nh'); st.removeProperty('--nk');
    if (COL.p !== 'default') {
      const preset = PRESETS.find(q => q[0] === COL.p), custom = COL.p === 'custom';
      const hue = custom ? COL.hue : preset[2], viv = custom ? COL.viv : COL.p === 'graphite' ? 12 : 100;
      for (const [k, v] of Object.entries(accentSet(dark, hue, viv))) st.setProperty(k, v);
    }
    const [nh, nk] = TINTS[COL.tint]; if (COL.tint !== 'cool') { st.setProperty('--nh', nh); st.setProperty('--nk', nk); }
    swatches.innerHTML = PRESETS.map(([id, name, h]) => {
      const c = id === 'default' ? ok3(BASE[dark ? 'dark' : 'light'].acc[0], BASE[dark ? 'dark' : 'light'].acc[1], defHue(dark)) : id === 'graphite' ? ok3(BASE[dark ? 'dark' : 'light'].acc[0], .012, 255) : ok3(BASE[dark ? 'dark' : 'light'].acc[0], BASE[dark ? 'dark' : 'light'].acc[1], h);
      return `<button role="radio" aria-checked="${COL.p === id}" aria-label="${name}" data-p="${id}" style="--sw:${c};--on-sw:${dark ? '#06141a' : '#fff'}"></button>`;
    }).join('') + `<button role="radio" class="cu" aria-checked="${COL.p === 'custom'}" aria-label="Custom colour" data-p="custom" style="--on-sw:#000"></button>`;
    $$('#seg-tint button').forEach(b => b.setAttribute('aria-checked', b.dataset.tint === COL.tint));
    $('#hx-p').style.background = 'var(--accent)';
    if (sH) { sH.draw(); sV.draw(); }
    $('#v-hue').textContent = COL.p === 'default' ? 'Default' : COL.p === 'graphite' ? 'Grey' : COL.hue + '°';
    $('#v-viv').textContent = COL.viv + '%';
  }
  const saveCol = () => store.set('efb-colour', JSON.stringify(COL));
  const sH = mkSld($('#s-hue'), { min: 0, max: 360, step: 1, get: () => COL.p === 'default' ? defHue(document.documentElement.dataset.theme === 'dark') : (COL.p === 'custom' ? COL.hue : ((PRESETS.find(p => p[0] === COL.p) || [])[2] ?? COL.hue)), text: v => v + ' degrees', set: (v, c) => { COL.p = 'custom'; COL.hue = v; $('#hex').value = ''; applyColours(); if (c) saveCol(); } });
  const sV = mkSld($('#s-viv'), { min: 20, max: 160, step: 5, get: () => COL.p === 'graphite' ? 12 : COL.viv, text: v => v + ' percent', set: (v, c) => { if (COL.p === 'default' || COL.p === 'graphite') { COL.hue = COL.p === 'default' ? defHue(document.documentElement.dataset.theme === 'dark') : 255; } else if (COL.p !== 'custom') { COL.hue = (PRESETS.find(p => p[0] === COL.p) || [0, 0, COL.hue])[2]; } COL.p = 'custom'; COL.viv = v; applyColours(); if (c) saveCol(); } });
  swatches.addEventListener('click', e => { const b = e.target.closest('[data-p]'); if (!b) return; const id = b.dataset.p; $('#hex').value = ''; $('#hex').removeAttribute('aria-invalid'); if (id === 'custom') { if (COL.p !== 'custom') { COL.hue = COL.p === 'default' ? defHue(document.documentElement.dataset.theme === 'dark') : ((PRESETS.find(p => p[0] === COL.p) || [])[2] ?? COL.hue); } COL.p = 'custom'; } else { COL.p = id; if (id !== 'default' && id !== 'graphite') { COL.hue = PRESETS.find(p => p[0] === id)[2]; COL.viv = 100; } } applyColours(); saveCol(); });
  $('#seg-tint').addEventListener('click', e => { const b = e.target.closest('[data-tint]'); if (!b) return; COL.tint = b.dataset.tint; applyColours(); saveCol(); });
  $('#hex').addEventListener('input', e => {
    const raw = e.target.value.trim(), v = (raw[0] === '#' ? raw : '#' + raw);
    if (/^#[0-9a-f]{6}$/i.test(v)) {
      const o = hexToOk(v); e.target.removeAttribute('aria-invalid');
      COL.p = 'custom'; COL.hue = Math.round(o.h); COL.viv = clampN(Math.round(o.C / .13 * 100 / 5) * 5, 20, 160);
      if (o.C < .02) { COL.p = 'graphite'; }
      applyColours(); saveCol();
    } else if (raw.length >= 6) e.target.setAttribute('aria-invalid', 'true'); else e.target.removeAttribute('aria-invalid');
  });
  $('#col-reset').addEventListener('click', () => { COL = { ...COL0 }; $('#hex').value = ''; $('#hex').removeAttribute('aria-invalid'); applyColours(); saveCol(); });

  /* ---------- appearance: auto | light | dark ---------- */
  const mq = matchMedia('(prefers-color-scheme: light)');
  let pref = store.get('efb-theme') || 'dark';
  function applyTheme() {
    const r = pref === 'auto' ? (mq.matches ? 'light' : 'dark') : pref;
    document.documentElement.dataset.theme = r;
    $$('[data-theme-opt]').forEach(b => b.setAttribute('aria-checked', b.dataset.themeOpt === pref));
    applyColours();
  }
  mq.addEventListener('change', applyTheme);
  document.addEventListener('click', e => { const o = e.target.closest('[data-theme-opt]'); if (!o) return; pref = o.dataset.themeOpt; store.set('efb-theme', pref); applyTheme(); });
  applyTheme();

  /* ---------- scale the 1430 × 1000 glass to the window ---------- */
  const fit = () => {
    const v = $('#view'), s = Math.min((v.clientWidth - 32) / 1430, (v.clientHeight - 16) / 1000, 1.4);
    const f = $('#fit'); f.style.transform = `scale(${s}) translate(-50%,-50%)`;
  };
  addEventListener('resize', fit); fit();

  /* ---------- status bar: Zulu / local, date, battery ---------- */
  const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  function tickClock() {
    const d = new Date();
    $('#zt').textContent = p2(d.getUTCHours()) + p2(d.getUTCMinutes()) + 'Z';
    $('#lt').textContent = p2(d.getHours()) + p2(d.getMinutes()) + 'L';
    $('#dt').textContent = `${DAYS[d.getDay()]} ${d.getDate()} ${MONTHS[d.getMonth()]}`;
  }
  tickClock(); setInterval(tickClock, 1000);
  $('#bf').setAttribute('width', (20.5 * BAT / 100).toFixed(1));
  $('#bp').textContent = BAT + '%';
  $('#batt').setAttribute('aria-label', `Battery ${BAT} percent`);
  $('#batt').dataset.low = BAT <= 20;

  /* ---------- SimBrief: the latest OFP from the Navigraph / SimBrief fetcher, mapped to this app's plan ---------- */
  const FIX = {"A":{"fetch":{"userid":"0","static_id":"","status":"Success","time":"0.0010"},"params":{"request_id":"90000101","sequence_id":"a90000101","static_id":"","user_id":"0","time_generated":"2026-12-08T02:35:00Z","xml_file":"","ofp_layout":"LIDO","airac":"2612","units":"kgs"},"general":{"release":"1","icao_airline":"TRN","flight_number":"101","is_etops":"0","dx_rmk":["SAMPLE PLAN IN LIDO LAYOUT, FOR TRAINING ONLY. NOT FOR OPERATIONAL USE."],"sys_rmk":[],"costindex":"20","cont_rule":"5%","initial_altitude":"37000","route_distance":"641","air_distance":"641","gc_distance":"641","cruise_mach":".78","passengers":"138","route":"DCT ROBUK UL607 TIMUS UL607 LANAK UL607 DEKUR UL607 OXVAN DCT","sid_ident":"","star_ident":""},"origin":{"icao_code":"LJLJ","iata_code":"","faa_code":"","icao_region":"LJ","elevation":"1273","pos_lat":"0","pos_long":"0","name":"LJUBLJANA JOZE PUCNIK","timezone":"0","plan_rwy":"30","trans_alt":"5000","trans_level":"60","metar":"LJLJ 080320Z 33005KT CAVOK 04/02 Q1021 NOSIG","metar_time":"2026-12-08T03:15:00Z","metar_category":"vfr","metar_visibility":"9999","metar_ceiling":"","taf":"LJLJ 080500Z 0806/0912 33005KT 9999 NSC TEMPO 0809/0812 VRB03KT BECMG 0900/0902 BR","taf_time":"2026-12-08T01:25:00Z","atis":[],"notam":[{"notam_id":"A0412/26","location_icao":"LJLJ","notam_text":"TWY C CLSD BTN C1 AND C2","date_effective":"2026-12-07T18:00:00Z","date_expire":"2026-12-08T22:00:00Z"}]},"destination":{"icao_code":"EGLL","iata_code":"","faa_code":"","icao_region":"EG","elevation":"83","pos_lat":"0","pos_long":"0","name":"LONDON HEATHROW","timezone":"0","plan_rwy":"27L","trans_alt":"5000","trans_level":"60","metar":"EGLL 080320Z 24012KT 9999 BKN012 09/06 Q1008 NOSIG","metar_time":"2026-12-08T03:15:00Z","metar_category":"mvfr","metar_visibility":"9999","metar_ceiling":"","taf":"EGLL 080500Z 0806/0912 24012KT 9999 BKN012 BECMG 0810/0812 25008KT SCT025 PROB30 TEMPO 0900/0906 4000 BR","taf_time":"2026-12-08T01:25:00Z","atis":[],"notam":[{"notam_id":"A2216/26","location_icao":"EGLL","notam_text":"RWY 09L/27R CLSD FOR MAINT","date_effective":"2026-12-08T23:00:00Z","date_expire":"2026-12-09T04:30:00Z"}]},"alternate":[{"icao_code":"EGKK","iata_code":"","faa_code":"","icao_region":"EG","elevation":"203","pos_lat":"0","pos_long":"0","name":"LONDON GATWICK","timezone":"0","plan_rwy":"26L","trans_alt":"5000","trans_level":"60","metar":"EGKK 080320Z 23010KT 9999 BKN040 09/06 Q1008 NOSIG","metar_time":"2026-12-08T03:15:00Z","metar_category":"vfr","metar_visibility":"9999","metar_ceiling":"","taf":"EGKK 080500Z 0806/0912 23010KT 9999 BKN040 BECMG 0810/0812 24006KT SCT025 PROB30 TEMPO 0900/0906 4000 BR","taf_time":"2026-12-08T01:25:00Z","atis":[],"notam":[{"notam_id":"A1873/26","location_icao":"EGKK","notam_text":"STAND 106 UNAVBL","date_effective":"2026-12-08T00:00:00Z","date_expire":"2026-12-08T23:59:00Z"}],"cruise_altitude":"6000","distance":"38","gc_distance":"38","track_mag":"158","avg_wind_comp":"M008","ete":"00:20:00","burn":"620","route":"DCT"}],"navlog":[{"ident":"LJLJ","name":"LJLJ","type":"apt","icao_region":"","stage":"CLB","via_airway":"","is_sid_star":"0","distance":"0","track_true":"303","track_mag":"303","altitude_feet":"0","true_airspeed":"0","mach":"0.00","wind_component":"0","groundspeed":"0","time_leg":"00:00:00","time_total":"00:00:00","fuel_leg":"0","fuel_totalused":"0","fuel_plan_onboard":"4840","oat":"0","oat_isa_dev":"0","wind_dir":"0","wind_spd":"0","mora":"0","pos_lat":"46.223700","pos_long":"14.457600","ground_height":"0"},{"ident":"ROBUK","name":"ROBUK","type":"wpt","icao_region":"","stage":"CLB","via_airway":"SID","is_sid_star":"0","distance":"38","track_true":"303","track_mag":"303","altitude_feet":"15000","true_airspeed":"335","mach":"0.56","wind_component":"-35","groundspeed":"300","time_leg":"00:07:36","time_total":"00:07:36","fuel_leg":"330","fuel_totalused":"330","fuel_plan_onboard":"4510","oat":"-16","oat_isa_dev":"-1","wind_dir":"320","wind_spd":"38","mora":"12600","pos_lat":"46.585332","pos_long":"13.659997","ground_height":"0"},{"ident":"TOC","name":"TOC","type":"wpt","icao_region":"","stage":"CLB","via_airway":"","is_sid_star":"0","distance":"57","track_true":"302","track_mag":"302","altitude_feet":"37000","true_airspeed":"335","mach":"0.56","wind_component":"-35","groundspeed":"300","time_leg":"00:11:24","time_total":"00:19:00","fuel_leg":"496","fuel_totalused":"826","fuel_plan_onboard":"4014","oat":"-56","oat_isa_dev":"0","wind_dir":"320","wind_spd":"36","mora":"11800","pos_lat":"47.117201","pos_long":"12.443630","ground_height":"0"},{"ident":"TIMUS","name":"TIMUS","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"DCT","is_sid_star":"0","distance":"26","track_true":"301","track_mag":"301","altitude_feet":"37000","true_airspeed":"447","mach":"0.74","wind_component":"-33","groundspeed":"414","time_leg":"00:03:46","time_total":"00:22:46","fuel_leg":"112","fuel_totalused":"938","fuel_plan_onboard":"3902","oat":"-56","oat_isa_dev":"1","wind_dir":"320","wind_spd":"37","mora":"11800","pos_lat":"47.355477","pos_long":"11.880759","ground_height":"0"},{"ident":"LANAK","name":"LANAK","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"UL607","is_sid_star":"0","distance":"125","track_true":"299","track_mag":"299","altitude_feet":"37000","true_airspeed":"447","mach":"0.74","wind_component":"-33","groundspeed":"414","time_leg":"00:18:08","time_total":"00:40:54","fuel_leg":"538","fuel_totalused":"1476","fuel_plan_onboard":"3364","oat":"-54","oat_isa_dev":"2","wind_dir":"320","wind_spd":"33","mora":"9600","pos_lat":"48.461355","pos_long":"9.103334","ground_height":"0"},{"ident":"DEKUR","name":"DEKUR","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"UL607","is_sid_star":"0","distance":"142","track_true":"297","track_mag":"297","altitude_feet":"37000","true_airspeed":"447","mach":"0.74","wind_component":"-33","groundspeed":"414","time_leg":"00:20:36","time_total":"01:01:30","fuel_leg":"611","fuel_totalused":"2087","fuel_plan_onboard":"2753","oat":"-56","oat_isa_dev":"1","wind_dir":"320","wind_spd":"35","mora":"5800","pos_lat":"49.632711","pos_long":"5.802886","ground_height":"0"},{"ident":"TOD","name":"TOD","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"","is_sid_star":"0","distance":"132","track_true":"294","track_mag":"294","altitude_feet":"37000","true_airspeed":"447","mach":"0.74","wind_component":"-33","groundspeed":"414","time_leg":"00:19:09","time_total":"01:20:39","fuel_leg":"568","fuel_totalused":"2655","fuel_plan_onboard":"2185","oat":"-56","oat_isa_dev":"0","wind_dir":"310","wind_spd":"36","mora":"5800","pos_lat":"50.633584","pos_long":"2.595292","ground_height":"0"},{"ident":"OXVAN","name":"OXVAN","type":"wpt","icao_region":"","stage":"DSC","via_airway":"UL607","is_sid_star":"0","distance":"77","track_true":"293","track_mag":"293","altitude_feet":"13000","true_airspeed":"365","mach":"0.61","wind_component":"-25","groundspeed":"340","time_leg":"00:13:35","time_total":"01:34:14","fuel_leg":"188","fuel_totalused":"2843","fuel_plan_onboard":"1997","oat":"-12","oat_isa_dev":"-1","wind_dir":"310","wind_spd":"27","mora":"4100","pos_lat":"51.175485","pos_long":"0.662578","ground_height":"0"},{"ident":"EGLL","name":"EGLL","type":"apt","icao_region":"","stage":"DSC","via_airway":"STAR","is_sid_star":"0","distance":"44","track_true":"293","track_mag":"293","altitude_feet":"0","true_airspeed":"365","mach":"0.61","wind_component":"-25","groundspeed":"340","time_leg":"00:07:46","time_total":"01:42:00","fuel_leg":"107","fuel_totalused":"2950","fuel_plan_onboard":"1890","oat":"0","oat_isa_dev":"0","wind_dir":"0","wind_spd":"0","mora":"0","pos_lat":"51.470600","pos_long":"-0.461900","ground_height":"0"}],"fuel":{"taxi":"160","enroute_burn":"2950","contingency":"150","alternate_burn":"620","reserve":"560","etops":"0","extra":"560","min_takeoff":"4280","plan_takeoff":"4840","plan_ramp":"5000","plan_landing":"1890"},"times":{"est_time_enroute":"01:42:00","sched_time_enroute":"01:42:00","sched_out":"2026-12-08T05:45:00Z","sched_off":"2026-12-08T05:57:00Z","sched_on":"2026-12-08T07:39:00Z","sched_in":"2026-12-08T07:44:00Z","est_out":"2026-12-08T05:45:00Z","est_off":"2026-12-08T05:57:00Z","est_on":"2026-12-08T07:39:00Z","est_in":"2026-12-08T07:44:00Z","taxi_out":"00:12:00","taxi_in":"00:05:00","reserve_time":"00:30:00","contfuel_time":"00:05:00","etopsfuel_time":"00:00:00","extrafuel_time":"00:30:00"},"weights":{"oew":"45700","pax_count":"138","pax_weight":"84","cargo":"2508","payload":"14100","est_zfw":"59800","max_zfw":"64300","est_tow":"64640","max_tow":"79000","est_ldw":"61690","max_ldw":"67400","est_ramp":"64800"},"aircraft":{"icaocode":"A20N","icao_code":"A20N","name":"AIRBUS A320-251N","engines":"LEAP-1A26","reg":"TRNR"},"atc":{"flightplan_text":"(FPL-TRN101-IS\n-A20N/M-SDE3FGHIRWY/LB1\n-LJLJ0557\n-N0447F370 DCT ROBUK UL607 TIMUS UL607 LANAK UL607 DEKUR UL607 OXVAN DCT\n-EGLL0142 EGKK\n-PBN/A1B1C1D1O1S2 DOF/261208 RMK/SAMPLE)","callsign":"TRN101"},"impacts":{"minus_6000ft":[],"minus_4000ft":[],"minus_2000ft":{"time_enroute":"01:43:00","time_difference":"+00:01:00","enroute_burn":"2997","burn_difference":"+47","ramp_fuel":"5047","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"plus_2000ft":{"time_enroute":"01:41:00","time_difference":"-00:01:00","enroute_burn":"2909","burn_difference":"-41","ramp_fuel":"4959","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"plus_4000ft":[],"plus_6000ft":[],"higher_ci":{"time_enroute":"01:40:00","time_difference":"-00:02:00","enroute_burn":"3021","burn_difference":"+71","ramp_fuel":"5071","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"lower_ci":{"time_enroute":"01:44:00","time_difference":"+00:02:00","enroute_burn":"2888","burn_difference":"-62","ramp_fuel":"4938","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"zfw_plus_1000":{"time_enroute":"01:42:00","time_difference":"+00:00:00","enroute_burn":"2982","burn_difference":"+32","ramp_fuel":"5032","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"zfw_minus_1000":{"time_enroute":"01:42:00","time_difference":"+00:00:00","enroute_burn":"2919","burn_difference":"-31","ramp_fuel":"4969","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"}},"weather":{"orig_metar":"LJLJ 080320Z 33005KT CAVOK 04/02 Q1021 NOSIG","orig_taf":"LJLJ 080500Z 0806/0912 33005KT 9999 NSC TEMPO 0809/0812 VRB03KT BECMG 0900/0902 BR","dest_metar":"EGLL 080320Z 24012KT 9999 BKN012 09/06 Q1008 NOSIG","dest_taf":"EGLL 080500Z 0806/0912 24012KT 9999 BKN012 BECMG 0810/0812 25008KT SCT025 PROB30 TEMPO 0900/0906 4000 BR","altn_metar":["EGKK 080320Z 23010KT 9999 BKN040 09/06 Q1008 NOSIG"],"altn_taf":["EGKK 080500Z 0806/0912 23010KT 9999 BKN040 BECMG 0810/0812 24006KT SCT025 PROB30 TEMPO 0900/0906 4000 BR"]}},"B":{"fetch":{"userid":"0","static_id":"","status":"Success","time":"0.0010"},"params":{"request_id":"90000102","sequence_id":"a90000102","static_id":"","user_id":"0","time_generated":"2026-12-08T03:20:00Z","xml_file":"","ofp_layout":"LIDO","airac":"2612","units":"kgs"},"general":{"release":"1","icao_airline":"TRN","flight_number":"102","is_etops":"0","dx_rmk":["SAMPLE PLAN IN LIDO LAYOUT, FOR TRAINING ONLY. NOT FOR OPERATIONAL USE."],"sys_rmk":[],"costindex":"20","cont_rule":"5%","initial_altitude":"38000","route_distance":"648","air_distance":"648","gc_distance":"648","cruise_mach":".78","passengers":"151","route":"DCT ROBUK UL607 TIMUS UL607 LANAK UL607 ABESI UL607 OXVAN DCT","sid_ident":"","star_ident":""},"origin":{"icao_code":"LJLJ","iata_code":"","faa_code":"","icao_region":"LJ","elevation":"1273","pos_lat":"0","pos_long":"0","name":"LJUBLJANA JOZE PUCNIK","timezone":"0","plan_rwy":"30","trans_alt":"5000","trans_level":"60","metar":"LJLJ 080520Z 32008KT 9999 FEW045 03/01 Q1019 NOSIG","metar_time":"2026-12-08T04:00:00Z","metar_category":"vfr","metar_visibility":"9999","metar_ceiling":"","taf":"LJLJ 080500Z 0806/0912 32008KT 9999 FEW045 TEMPO 0809/0812 VRB03KT BECMG 0900/0902 BR","taf_time":"2026-12-08T02:10:00Z","atis":[],"notam":[{"notam_id":"A0412/26","location_icao":"LJLJ","notam_text":"TWY C CLSD BTN C1 AND C2","date_effective":"2026-12-07T18:00:00Z","date_expire":"2026-12-08T22:00:00Z"}]},"destination":{"icao_code":"EGLL","iata_code":"","faa_code":"","icao_region":"EG","elevation":"83","pos_lat":"0","pos_long":"0","name":"LONDON HEATHROW","timezone":"0","plan_rwy":"27L","trans_alt":"5000","trans_level":"60","metar":"EGLL 080520Z 25009KT 9999 SCT025 10/07 Q1010 NOSIG","metar_time":"2026-12-08T04:00:00Z","metar_category":"vfr","metar_visibility":"9999","metar_ceiling":"","taf":"EGLL 080500Z 0806/0912 25009KT 9999 SCT025 BECMG 0810/0812 26006KT FEW030","taf_time":"2026-12-08T02:10:00Z","atis":[],"notam":[{"notam_id":"A2216/26","location_icao":"EGLL","notam_text":"RWY 09L/27R CLSD FOR MAINT","date_effective":"2026-12-08T23:00:00Z","date_expire":"2026-12-09T04:30:00Z"}]},"alternate":[{"icao_code":"EGKK","iata_code":"","faa_code":"","icao_region":"EG","elevation":"203","pos_lat":"0","pos_long":"0","name":"LONDON GATWICK","timezone":"0","plan_rwy":"26L","trans_alt":"5000","trans_level":"60","metar":"EGKK 080520Z 24008KT 9999 SCT035 10/07 Q1010 NOSIG","metar_time":"2026-12-08T04:00:00Z","metar_category":"vfr","metar_visibility":"9999","metar_ceiling":"","taf":"EGKK 080500Z 0806/0912 24008KT 9999 SCT035 BECMG 0810/0812 25006KT FEW030","taf_time":"2026-12-08T02:10:00Z","atis":[],"notam":[{"notam_id":"A1873/26","location_icao":"EGKK","notam_text":"STAND 106 UNAVBL","date_effective":"2026-12-08T00:00:00Z","date_expire":"2026-12-08T23:59:00Z"}],"cruise_altitude":"6000","distance":"38","gc_distance":"38","track_mag":"158","avg_wind_comp":"M008","ete":"00:21:00","burn":"640","route":"DCT"}],"navlog":[{"ident":"LJLJ","name":"LJLJ","type":"apt","icao_region":"","stage":"CLB","via_airway":"","is_sid_star":"0","distance":"0","track_true":"303","track_mag":"303","altitude_feet":"0","true_airspeed":"0","mach":"0.00","wind_component":"0","groundspeed":"0","time_leg":"00:00:00","time_total":"00:00:00","fuel_leg":"0","fuel_totalused":"0","fuel_plan_onboard":"5140","oat":"0","oat_isa_dev":"1","wind_dir":"0","wind_spd":"0","mora":"0","pos_lat":"46.223700","pos_long":"14.457600","ground_height":"0"},{"ident":"ROBUK","name":"ROBUK","type":"wpt","icao_region":"","stage":"CLB","via_airway":"SID","is_sid_star":"0","distance":"38","track_true":"303","track_mag":"303","altitude_feet":"15000","true_airspeed":"335","mach":"0.56","wind_component":"-35","groundspeed":"300","time_leg":"00:07:36","time_total":"00:07:36","fuel_leg":"356","fuel_totalused":"356","fuel_plan_onboard":"4784","oat":"-15","oat_isa_dev":"0","wind_dir":"320","wind_spd":"36","mora":"12600","pos_lat":"46.581455","pos_long":"13.668669","ground_height":"0"},{"ident":"TOC","name":"TOC","type":"wpt","icao_region":"","stage":"CLB","via_airway":"","is_sid_star":"0","distance":"57","track_true":"302","track_mag":"302","altitude_feet":"38000","true_airspeed":"335","mach":"0.56","wind_component":"-35","groundspeed":"300","time_leg":"00:11:24","time_total":"00:19:00","fuel_leg":"534","fuel_totalused":"890","fuel_plan_onboard":"4250","oat":"-56","oat_isa_dev":"1","wind_dir":"320","wind_spd":"38","mora":"11800","pos_lat":"47.107740","pos_long":"12.465743","ground_height":"0"},{"ident":"TIMUS","name":"TIMUS","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"DCT","is_sid_star":"0","distance":"26","track_true":"301","track_mag":"301","altitude_feet":"38000","true_airspeed":"447","mach":"0.74","wind_component":"-40","groundspeed":"407","time_leg":"00:03:50","time_total":"00:22:50","fuel_leg":"119","fuel_totalused":"1009","fuel_plan_onboard":"4131","oat":"-54","oat_isa_dev":"2","wind_dir":"320","wind_spd":"42","mora":"11800","pos_lat":"47.343564","pos_long":"11.909178","ground_height":"0"},{"ident":"LANAK","name":"LANAK","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"UL607","is_sid_star":"0","distance":"125","track_true":"299","track_mag":"299","altitude_feet":"38000","true_airspeed":"447","mach":"0.74","wind_component":"-40","groundspeed":"407","time_leg":"00:18:25","time_total":"00:41:15","fuel_leg":"570","fuel_totalused":"1580","fuel_plan_onboard":"3560","oat":"-54","oat_isa_dev":"3","wind_dir":"320","wind_spd":"44","mora":"9600","pos_lat":"48.438551","pos_long":"9.163619","ground_height":"0"},{"ident":"ABESI","name":"ABESI","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"UL607","is_sid_star":"0","distance":"149","track_true":"297","track_mag":"297","altitude_feet":"38000","true_airspeed":"447","mach":"0.74","wind_component":"-40","groundspeed":"407","time_leg":"00:21:57","time_total":"01:03:12","fuel_leg":"680","fuel_totalused":"2260","fuel_plan_onboard":"2880","oat":"-54","oat_isa_dev":"2","wind_dir":"320","wind_spd":"41","mora":"6400","pos_lat":"49.654318","pos_long":"5.737836","ground_height":"0"},{"ident":"TOD","name":"TOD","type":"wpt","icao_region":"","stage":"CRZ","via_airway":"","is_sid_star":"0","distance":"132","track_true":"294","track_mag":"294","altitude_feet":"38000","true_airspeed":"447","mach":"0.74","wind_component":"-40","groundspeed":"407","time_leg":"00:19:27","time_total":"01:22:39","fuel_leg":"602","fuel_totalused":"2862","fuel_plan_onboard":"2278","oat":"-56","oat_isa_dev":"1","wind_dir":"310","wind_spd":"42","mora":"6400","pos_lat":"50.643047","pos_long":"2.562860","ground_height":"0"},{"ident":"OXVAN","name":"OXVAN","type":"wpt","icao_region":"","stage":"DSC","via_airway":"UL607","is_sid_star":"0","distance":"77","track_true":"293","track_mag":"293","altitude_feet":"14000","true_airspeed":"365","mach":"0.61","wind_component":"-25","groundspeed":"340","time_leg":"00:13:35","time_total":"01:36:14","fuel_leg":"202","fuel_totalused":"3064","fuel_plan_onboard":"2076","oat":"-13","oat_isa_dev":"0","wind_dir":"310","wind_spd":"27","mora":"4300","pos_lat":"51.178731","pos_long":"0.650509","ground_height":"0"},{"ident":"EGLL","name":"EGLL","type":"apt","icao_region":"","stage":"DSC","via_airway":"STAR","is_sid_star":"0","distance":"44","track_true":"293","track_mag":"293","altitude_feet":"0","true_airspeed":"365","mach":"0.61","wind_component":"-25","groundspeed":"340","time_leg":"00:07:46","time_total":"01:44:00","fuel_leg":"116","fuel_totalused":"3180","fuel_plan_onboard":"1960","oat":"0","oat_isa_dev":"1","wind_dir":"0","wind_spd":"0","mora":"0","pos_lat":"51.470600","pos_long":"-0.461900","ground_height":"0"}],"fuel":{"taxi":"160","enroute_burn":"3180","contingency":"160","alternate_burn":"640","reserve":"560","etops":"0","extra":"600","min_takeoff":"4540","plan_takeoff":"5140","plan_ramp":"5300","plan_landing":"1960"},"times":{"est_time_enroute":"01:44:00","sched_time_enroute":"01:44:00","sched_out":"2026-12-08T06:30:00Z","sched_off":"2026-12-08T06:42:00Z","sched_on":"2026-12-08T08:26:00Z","sched_in":"2026-12-08T08:31:00Z","est_out":"2026-12-08T06:30:00Z","est_off":"2026-12-08T06:42:00Z","est_on":"2026-12-08T08:26:00Z","est_in":"2026-12-08T08:31:00Z","taxi_out":"00:12:00","taxi_in":"00:05:00","reserve_time":"00:30:00","contfuel_time":"00:05:00","etopsfuel_time":"00:00:00","extrafuel_time":"00:32:00"},"weights":{"oew":"45700","pax_count":"151","pax_weight":"84","cargo":"2816","payload":"15500","est_zfw":"61200","max_zfw":"64300","est_tow":"66340","max_tow":"79000","est_ldw":"63160","max_ldw":"67400","est_ramp":"66500"},"aircraft":{"icaocode":"A20N","icao_code":"A20N","name":"AIRBUS A320-251N","engines":"LEAP-1A26","reg":"TRNR"},"atc":{"flightplan_text":"(FPL-TRN102-IS\n-A20N/M-SDE3FGHIRWY/LB1\n-LJLJ0642\n-N0447F380 DCT ROBUK UL607 TIMUS UL607 LANAK UL607 ABESI UL607 OXVAN DCT\n-EGLL0144 EGKK\n-PBN/A1B1C1D1O1S2 DOF/261208 RMK/SAMPLE)","callsign":"TRN102"},"impacts":{"minus_6000ft":[],"minus_4000ft":[],"minus_2000ft":{"time_enroute":"01:45:00","time_difference":"+00:01:00","enroute_burn":"3231","burn_difference":"+51","ramp_fuel":"5351","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"plus_2000ft":{"time_enroute":"01:43:00","time_difference":"-00:01:00","enroute_burn":"3135","burn_difference":"-45","ramp_fuel":"5255","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"plus_4000ft":[],"plus_6000ft":[],"higher_ci":{"time_enroute":"01:42:00","time_difference":"-00:02:00","enroute_burn":"3256","burn_difference":"+76","ramp_fuel":"5376","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"lower_ci":{"time_enroute":"01:46:00","time_difference":"+00:02:00","enroute_burn":"3113","burn_difference":"-67","ramp_fuel":"5233","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"zfw_plus_1000":{"time_enroute":"01:44:00","time_difference":"+00:00:00","enroute_burn":"3215","burn_difference":"+35","ramp_fuel":"5335","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"},"zfw_minus_1000":{"time_enroute":"01:44:00","time_difference":"+00:00:00","enroute_burn":"3147","burn_difference":"-33","ramp_fuel":"5267","initial_fl":"","initial_tas":"","initial_mach":".78","cost_index":"20"}},"weather":{"orig_metar":"LJLJ 080520Z 32008KT 9999 FEW045 03/01 Q1019 NOSIG","orig_taf":"LJLJ 080500Z 0806/0912 32008KT 9999 FEW045 TEMPO 0809/0812 VRB03KT BECMG 0900/0902 BR","dest_metar":"EGLL 080520Z 25009KT 9999 SCT025 10/07 Q1010 NOSIG","dest_taf":"EGLL 080500Z 0806/0912 25009KT 9999 SCT025 BECMG 0810/0812 26006KT FEW030","altn_metar":["EGKK 080520Z 24008KT 9999 SCT035 10/07 Q1010 NOSIG"],"altn_taf":["EGKK 080500Z 0806/0912 24008KT 9999 SCT035 BECMG 0810/0812 25006KT FEW030"]}}};
  const SB = (() => {
    const rad = x => x * Math.PI / 180;
    const BASE = 'https://www.simbrief.com/api/xml.fetcher.php', CLIENT = 'A320Trainer';
    class SBError extends Error { constructor(kind, message, more) { super(message); this.kind = kind; Object.assign(this, more); } }
    const api = { timeoutMs: 15000, SBError, CLIENT };
    api.url = id => `${BASE}?userid=${encodeURIComponent(id)}&json=v2&client=${CLIENT}`;
    /* a page that may not open web connections (the hosted preview) reports it as a policy violation, not as a network error */
    let blocked = false;
    document.addEventListener('securitypolicyviolation', e => { if (/connect-src/.test(e.violatedDirective) && /simbrief\.com/.test(e.blockedURI)) blocked = true; });

    /* GET the pilot's latest plan. Throws SBError with kind: badid | blocked | network | timeout | aborted | noplan | rejected | server | badresponse */
    api.fetchLatest = async (id, signal) => {
      if (!/^\d{6}$/.test(String(id))) throw new SBError('badid', 'A Pilot ID is 6 digits.');
      const ctl = new AbortController(); let timedOut = false; blocked = false;
      const timer = setTimeout(() => { timedOut = true; ctl.abort(); }, api.timeoutMs);
      const onAbort = () => ctl.abort(); if (signal) signal.addEventListener('abort', onAbort);
      try {
        let res;
        try { res = await Promise.race([fetch(api.url(id), { cache: 'no-store', credentials: 'omit', signal: ctl.signal }), new Promise((_, no) => ctl.signal.addEventListener('abort', () => no(new Error('aborted'))))]); }
        catch (e) {
          if (signal && signal.aborted) throw new SBError('aborted', 'Cancelled');
          if (timedOut) throw new SBError('timeout', 'SimBrief took too long to answer.');
          await new Promise(r => setTimeout(r, 0)); /* the policy-violation event is queued just after the rejection */
          throw new SBError(blocked ? 'blocked' : 'network', blocked ? 'This page may not open web connections.' : "Couldn't reach SimBrief.");
        }
        let json = null; try { json = await res.json(); } catch (e) { /* not JSON */ }
        const st = json && json.fetch && json.fetch.status;
        if (!res.ok || (st && st !== 'Success')) {
          if (/no flight plan/i.test(st || '')) throw new SBError('noplan', 'No flight plan on file for this Pilot ID.', { status: res.status, detail: st });
          if (res.status >= 500 || res.status === 429) throw new SBError('server', 'SimBrief is busy right now.', { status: res.status, detail: st });
          throw new SBError('rejected', 'SimBrief did not accept this Pilot ID.', { status: res.status, detail: st });
        }
        if (!json || !json.origin || !json.destination || !json.navlog) throw new SBError('badresponse', 'SimBrief sent a plan this app cannot read.');
        return json;
      } finally { clearTimeout(timer); if (signal) signal.removeEventListener('abort', onAbort); }
    };

    /* ---- small readers ---- */
    const nv = v => { if (v == null || v === '') return null; const n = parseFloat(String(v).replace(/^M(?=\d)/, '-')); return Number.isFinite(n) ? n : null; };
    const hmsMin = h => { const m = /^(\d+):(\d{2})(?::(\d{2}))?$/.exec(h || ''); return m ? +m[1] * 60 + +m[2] + (+m[3] || 0) / 60 : 0; };
    const isoMin = t => { const d = new Date(t); return t && !isNaN(d) ? d.getUTCHours() * 60 + d.getUTCMinutes() : null; };
    const z2 = n => String(n).padStart(2, '0');
    const zt = m => `${z2(Math.floor(((m % 1440) + 1440) % 1440 / 60))}:${z2(Math.round(((m % 1440) + 1440) % 1440 % 60))}Z`;
    const title = s => String(s || '').toLowerCase().replace(/(^|[\s\-/(])([a-zà-ž])/g, (m, a, b) => a + b.toUpperCase());
    const list = x => Array.isArray(x) ? x : x && typeof x === 'object' ? (Object.keys(x).length ? [x] : []) : [];

    /* ---- METAR reader: wind, visibility, cloud, temperature, pressure, present weather; ICAO and US formats ---- */
    api.parseMetar = metar => {
      const o = { dir: null, spd: null, gust: null, vrb: false, visKm: null, clouds: [], temp: null, dew: null, qnh: null, wx: [], cavok: false };
      if (!metar) return o;
      const body = String(metar).replace(/\s+(RMK|TEMPO|BECMG|NOSIG)\b.*$/, '').replace(/\b(\d) (\d\/\d+SM)\b/, '$1+$2').trim().split(/\s+/);
      for (let i = 1; i < body.length; i++) {
        const t = body[i]; let r;
        if ((r = /^(VRB|\d{3})(\d{2,3})(?:G(\d{2,3}))?(KT|MPS|KMH)$/.exec(t))) {
          const f = r[4] === 'KT' ? 1 : r[4] === 'MPS' ? 1.94384 : .539957;
          o.vrb = r[1] === 'VRB'; o.dir = o.vrb ? null : +r[1]; o.spd = Math.round(+r[2] * f); o.gust = r[3] ? Math.round(+r[3] * f) : null;
        } else if (t === 'CAVOK') { o.cavok = true; o.visKm = 10; }
        else if ((r = /^(\d{4})$/.exec(t)) && o.visKm == null) o.visKm = +r[1] >= 9999 ? 10 : +r[1] / 1000;
        else if ((r = /^([MP])?(\d+)(?:\+(\d+)\/(\d+))?SM$/.exec(t))) o.visKm = r[1] === 'P' ? 10 : (+r[2] + (r[3] ? +r[3] / +r[4] : 0)) * 1.609344;
        else if ((r = /^([MP])?(\d+)\/(\d+)SM$/.exec(t))) o.visKm = +r[2] / +r[3] * 1.609344;
        else if ((r = /^(FEW|SCT|BKN|OVC|VV)(\d{3})(?:CB|TCU)?$/.exec(t))) o.clouds.push({ cov: r[1], ft: +r[2] * 100 });
        else if ((r = /^(M?\d{2})\/(M?\d{2})?$/.exec(t))) { o.temp = nv(r[1]); o.dew = nv(r[2]); }
        else if ((r = /^Q(\d{4})$/.exec(t))) o.qnh = +r[1];
        else if ((r = /^A(\d{4})$/.exec(t))) o.qnh = Math.round(+r[1] / 100 * 33.8639);
        else if (/^[-+]?(VC)?(MI|BC|PR|DR|BL|SH|TS|FZ)?(DZ|RA|SN|SG|IC|PL|GR|GS|UP|BR|FG|FU|VA|DU|SA|HZ|PY|SQ|FC|SS|DS)+$/.test(t)) o.wx.push(t);
      }
      return o;
    };
    const COV = { FEW: 'Few', SCT: 'Scattered', BKN: 'Broken', OVC: 'Overcast', VV: 'Overcast' };
    const category = (m, given) => {
      const g = String(given || '').toUpperCase(); if (['VFR', 'MVFR', 'IFR', 'LIFR'].includes(g)) return g;
      const ceil = Math.min(...m.clouds.filter(c => c.cov === 'BKN' || c.cov === 'OVC' || c.cov === 'VV').map(c => c.ft), Infinity), v = m.visKm == null ? 10 : m.visKm;
      return v < 1.6 || ceil < 500 ? 'LIFR' : v < 4.8 || ceil < 1000 ? 'IFR' : v < 8 || ceil < 3000 ? 'MVFR' : 'VFR';
    };
    const rwyHdg = r => { const n = parseInt(r, 10); return Number.isFinite(n) && n >= 1 && n <= 36 ? n * 10 : null; };
    const windText = m => m.spd == null ? '—' : m.spd < 1 ? 'Calm' : m.vrb ? `Variable · ${m.spd} kt` : `${String(m.dir).padStart(3, '0')}° · ${m.spd} kt`;
    const cloudText = m => {
      if (!m.clouds.length) return 'Clear';
      const ceil = m.clouds.filter(c => c.cov !== 'FEW' && c.cov !== 'SCT').sort((a, b) => a.ft - b.ft)[0] || m.clouds.slice().sort((a, b) => a.ft - b.ft)[0];
      return `${COV[ceil.cov]} ${ceil.ft.toLocaleString('en-US')} ft`;
    };
    const visText = m => m.visKm == null ? '—' : m.visKm >= 9.7 ? '10 km +' : `${+m.visKm.toFixed(1)} km`;
    const tqText = m => `${m.temp == null ? '—' : m.temp + '°C'} · ${m.qnh == null ? '—' : m.qnh}`;
    const skyWord = m => m.clouds.length ? COV[['OVC', 'VV', 'BKN', 'SCT', 'FEW'].find(c => m.clouds.some(x => x.cov === c))] : 'Clear';
    const rainWord = m => m.wx.some(w => /TS/.test(w)) ? 'Thunderstorm' : m.wx.some(w => /SN|SG|PL|IC|GR|GS/.test(w)) ? 'Snow' : m.wx.some(w => /RA|DZ/.test(w)) ? 'Rain' : 'None';
    api.cardOf = (metar, cat) => { const m = api.parseMetar(metar); return { cat: category(m, cat), wind: windText(m), cloud: cloudText(m), vis: visText(m), tq: tqText(m) }; };
    api.depOf = (metar, cat, rwy) => {
      const m = api.parseMetar(metar), hdg = rwyHdg(rwy), from = m.dir != null ? m.dir : hdg != null ? hdg : 0, rel = rad(from - (hdg != null ? hdg : from)), spd = m.spd || 0;
      const rnd = x => Math.round(+x.toFixed(6)), head = rnd(spd * Math.cos(rel)), cross = rnd(Math.abs(spd * Math.sin(rel)));
      return { kt: spd, gust: m.gust, from, vrb: m.vrb, head, cross, side: Math.sin(rel) >= 0 ? 'right' : 'left', temp: m.temp, dew: m.dew, qnh: m.qnh, sky: skyWord(m), vis: m.visKm == null ? '—' : m.visKm >= 9.7 ? '10' : String(+m.visKm.toFixed(1)), visPlus: m.visKm != null && m.visKm >= 9.7, rain: rainWord(m), cat: category(m, cat), metar: metar || '', hdg };
    };

    /* ---- SimBrief JSON (v2) to the plan the screens draw ---- */
    const A32 = /^A(318|319|320|321|19N|20N|21N)$/;
    const ACNAME = { A20N: 'A320neo', A320: 'A320ceo', A21N: 'A321neo', A321: 'A321ceo', A19N: 'A319neo', A319: 'A319ceo', A318: 'A318' };
    api.map = (j, src = 'simbrief') => {
      if (!j || !j.origin || !j.destination) throw new SBError('badresponse', 'SimBrief sent a plan this app cannot read.');
      const g = j.general || {}, tm = j.times || {}, fu = j.fuel || {}, wt = j.weights || {}, wx = j.weather || {}, ac = j.aircraft || {}, atc = j.atc || {}, units = (j.params && j.params.units) || 'kgs';
      const k = units === 'lbs' ? 0.45359237 : 1, W = v => Math.round((nv(v) || 0) * k);
      const navRaw = Array.isArray(j.navlog) ? j.navlog : list(j.navlog && j.navlog.fix);
      if (navRaw.length < 2 || fu.plan_ramp == null) throw new SBError('badresponse', 'SimBrief sent a plan this app cannot read.');
      /* navigation log */
      let cum = 0;
      const nav = navRaw.map((r, i) => {
        const ground = r.type === 'apt' || i === 0 || i === navRaw.length - 1, id = r.ident === 'TOC' ? 'T/C' : r.ident === 'TOD' ? 'T/D' : (r.ident || r.name || '—');
        const dis = nv(r.distance) || 0; cum += dis;
        return { id, awy: i ? (r.via_airway || '') : '', wp: !/^T\/[CD]$/.test(id), apt: ground, cum, dis, fl: ground ? null : Math.round((nv(r.altitude_feet) || 0) / 100), mora: Math.round((nv(r.mora) || 0) / 100),
          wd: ground ? null : Math.round(nv(r.wind_dir) || 0), ws: ground ? null : Math.round(nv(r.wind_spd) || 0), oat: ground ? null : nv(r.oat), dev: nv(r.oat_isa_dev) || 0, gs: nv(r.groundspeed) || 0, tas: nv(r.true_airspeed) || 0,
          eet: hmsMin(r.time_total), efob: W(r.fuel_plan_onboard) / 1000, ll: [nv(r.pos_lat) || 0, nv(r.pos_long) || 0] };
      });
      const total = cum, nm = Math.round(nv(g.route_distance) || total), fl = Math.max(...nav.map(r => r.fl || 0));
      /* the seven labels on the overview chain: from, up to five fixes along the way, to */
      const mids = nav.filter(r => r.wp && !r.apt), pick = [];
      if (mids.length <= 5) pick.push(...mids);
      else for (let n = 1; n <= 5; n++) { const tgt = n / 6 * total; const c = mids.filter(r => !pick.includes(r)).sort((a, b) => Math.abs(a.cum - tgt) - Math.abs(b.cum - tgt))[0]; pick.push(c); pick.sort((a, b) => a.cum - b.cum); }
      const route = [(j.origin && j.origin.icao_code) || nav[0].id, ...pick.map(r => r.id), (j.destination && j.destination.icao_code) || nav[nav.length - 1].id];
      /* times */
      const out = isoMin(tm.est_out || tm.sched_out) ?? 0, T = { out, off: isoMin(tm.est_off || tm.sched_off) ?? out + 12, on: isoMin(tm.est_on || tm.sched_on), in: isoMin(tm.est_in || tm.sched_in), taxiOut: Math.round(hmsMin(tm.taxi_out)), taxiIn: Math.round(hmsMin(tm.taxi_in)) };
      const durMin = Math.round(hmsMin(tm.est_time_enroute)); if (T.on == null) T.on = T.off + durMin; if (T.in == null) T.in = T.on + T.taxiIn;
      const dayStart = Date.parse(tm.est_out || tm.sched_out || (j.params && j.params.time_generated) || ''), when = isNaN(dayStart) ? new Date() : new Date(dayStart);
      /* fuel (kg), the six legs on the bar sum to the block fuel */
      const blk = W(fu.plan_ramp), trip = W(fu.enroute_burn), fin = W(fu.reserve), alt = W(fu.alternate_burn), cont = W(fu.contingency), taxi = W(fu.taxi), extra = Math.max(0, blk - (trip + fin + alt + cont + taxi));
      /* weights */
      const zfwKg = W(wt.est_zfw), towKg = W(wt.est_tow), ldwKg = W(wt.est_ldw), pax = Math.round(nv(wt.pax_count) || nv(g.passengers) || 0), payload = W(wt.payload);
      /* airports */
      const apt = (a, m, t) => a && a.icao_code ? { icao: a.icao_code, name: title(a.name || a.icao_code), rwy: a.plan_rwy || '', metar: m || a.metar || '', taf: t || a.taf || '', cat: String(a.metar_category || '').toUpperCase(), notam: list(a.notam) } : null;
      const altn = list(j.alternate)[0], o = apt(j.origin, wx.orig_metar, wx.orig_taf), d = apt(j.destination, wx.dest_metar, wx.dest_taf), a = apt(altn, list(wx.altn_metar)[0], list(wx.altn_taf)[0]);
      /* impacts: change in trip fuel and time for each what-if */
      const sg = s => String(s || '').startsWith('-') ? -1 : 1;
      const imp = key => { const x = list(j.impacts && j.impacts[key])[0]; return x ? { burn: sg(x.burn_difference) * Math.round(Math.abs(nv(x.burn_difference) || 0) * k), min: sg(x.time_difference) * Math.round(hmsMin(String(x.time_difference).replace(/^[-+]/, ''))) } : null; };
      const typ = ac.icaocode || ac.icao_code || ac.base_type || '';
      return {
        src, rid: String((j.params && j.params.request_id) || ''), cs: atc.callsign || ((g.icao_airline || '') + (g.flight_number || '')) || '—',
        ac: { icao: typ, name: ACNAME[typ] || title(ac.name || typ), full: ac.name || typ, engines: ac.engines || '', reg: ac.reg || '', a32: A32.test(typ) },
        o, d, a, dur: `${Math.floor(durMin / 60)} h ${z2(durMin % 60)}`, durMin, nm, off: zt(T.out), on: zt(T.in), oew: W(wt.oew),
        fuel: [trip, fin, alt, cont, taxi, extra], blk, pax, zfw: (zfwKg / 1000).toFixed(1), tow: (towKg / 1000).toFixed(1), mtow: W(wt.max_tow) / 1000,
        fl: 'FL' + String(fl).padStart(3, '0'), mach: String(g.cruise_mach || '').replace(/^0(?=\.)/, ''),
        route, nav, dep: api.depOf(o && o.metar, o && o.cat, o && o.rwy), dest: api.cardOf(d && d.metar, d && d.cat), alt: a ? api.cardOf(a.metar, a.cat) : null,
        json: j,
        raw: {
          when: when.getTime(), airac: (j.params && j.params.airac) || '', generated: (j.params && j.params.time_generated) || '', units, rmk: list(g.dx_rmk).filter(x => x && x !== 'NONE'), fpl: atc.flightplan_text || '', rule: g.cont_rule || '', ci: g.costindex || '', release: g.release || '1', route: g.route || '', sid: g.sid_ident || '', star: g.star_ident || '', paxWt: Math.round((nv(wt.pax_weight) || 0) * k),
          T, minTof: W(fu.min_takeoff), tof: W(fu.plan_takeoff), contT: Math.round(hmsMin(tm.contfuel_time)), finT: Math.round(hmsMin(tm.reserve_time)) || 30, xT: Math.round(hmsMin(tm.extrafuel_time)), altT: altn ? Math.round(hmsMin(altn.ete)) : 0,
          zfwKg, towKg, ldwKg, payload, paxW: Math.round(pax * (nv(wt.pax_weight) || 0) * k), mzfw: W(wt.max_zfw), mtow: W(wt.max_tow), mldw: W(wt.max_ldw), sched: { out: isoMin(tm.sched_out), off: isoMin(tm.sched_off), on: isoMin(tm.sched_on), in: isoMin(tm.sched_in) },
          altn: altn ? { trk: nv(altn.track_mag), dist: Math.round(nv(altn.distance) || 0), via: String(altn.route || 'DCT').split(' ')[0], fl: Math.round((nv(altn.cruise_altitude) || 0) / 100), wc: altn.avg_wind_comp || '', ete: Math.round(hmsMin(altn.ete)), burn: alt } : null,
          impacts: { zp: imp('zfw_plus_1000'), zm: imp('zfw_minus_1000'), up: imp('plus_2000ft'), dn: imp('minus_2000ft'), hi: imp('higher_ci'), lo: imp('lower_ci') }
        }
      };
    };
    return api;
  })();
  const FIXP = { A: SB.map(FIX.A, 'sample'), B: SB.map(FIX.B, 'sample') };
  const PLANS = FIXP;
  const SEQ = ['B', 'B', 'A', 'A']; /* sample mode only: a changed plan, then "already up to date", and back */
  let plan = PLANS.A;
  const block = p => p.blk;
  const MSG = {
    blocked: ["This preview can't reach SimBrief", "Web connections are switched off on this hosted page, so your live plan can't load here. The Mac app can. You can carry on with a sample plan to explore the screens.", "This preview can't reach SimBrief"],
    network: ["Couldn't reach SimBrief", 'Check the internet connection and try again. Nothing has been changed in the simulator.', "Couldn't reach SimBrief"],
    timeout: ['SimBrief is taking too long', "It didn't answer in time. Try again in a moment.", 'SimBrief is taking too long'],
    noplan: ['No flight plan found', id => `SimBrief has no plan for Pilot ID ${id} yet. Create one in SimBrief, then try again.`, 'No plan on file for this ID'],
    rejected: ["SimBrief didn't accept this ID", 'Check the 6 digits under SimBrief › Account Settings, then try again.', "SimBrief didn't accept this ID"],
    server: ['SimBrief is busy', 'Wait a moment, then try again.', 'SimBrief is busy'],
    badresponse: ["That plan couldn't be read", 'The plan is missing details this app needs. Generate it again in SimBrief, then try again.', "Couldn't read the new plan"]
  };
  const msgOf = e => { const m = MSG[e && e.kind] || MSG.badresponse; return { h: m[0], p: typeof m[1] === 'function' ? m[1](S.id) : m[1], t: m[2] }; };

  function setK(k, html, anim) {
    $$(`[data-k="${k}"]`).forEach(el => {
      if (el.innerHTML === html) return;
      el.innerHTML = html;
      if (anim) { el.classList.remove('chg'); void el.offsetWidth; el.classList.add('chg'); }
    });
  }
  function chipK(k, cat, anim) {
    $$(`[data-k="${k}"]`).forEach(el => {
      if (el.dataset.cat === cat) return;
      el.dataset.cat = cat; el.className = 'chip ' + cat.toLowerCase(); el.textContent = cat;
      if (anim) { el.classList.remove('chg'); void el.offsetWidth; el.classList.add('chg'); }
    });
  }
  function renderPlan(p, anim) {
    const d = p.dep, tot = block(p), O = p.o.icao, D = p.d.icao, rwy = p.o.rwy;
    setK('cs', esc(p.cs), anim);
    setK('actype', esc(p.ac.a32 ? p.ac.name : `${p.ac.name} · not an A320`), anim);
    setK('src', p.src === 'sample' ? 'Sample plan' : 'SimBrief plan', anim);
    setK('o-icao', esc(O), anim); setK('o-city', esc(p.o.name), anim); setK('d-icao', esc(D), anim); setK('d-city', esc(p.d.name), anim);
    $('#dep').textContent = 'Departure · ' + O;
    setK('flt', `<b>${p.dur}</b> flight · ${p.nm} NM`, anim);
    setK('blocks', `Off blocks ${p.off} · On blocks ${p.on}`, anim);
    setK('d-kt', `${p2(d.kt)}<small>kt</small>`, anim);
    setK('d-from', d.vrb ? 'variable' : `from ${d.from}°` + (d.gust ? ` · gusts ${d.gust} kt` : ''), anim);
    setK('d-head', `<b>${Math.abs(d.head)} kt</b> ${d.head < 0 ? 'tailwind' : 'headwind'}`, anim);
    setK('d-cross', `<b>${d.cross} kt</b> crosswind${d.cross ? ', ' + d.side : ''}`, anim);
    $$('.warr').forEach(g => g.style.setProperty('--rot', d.from + 'deg'));
    const hdg = d.hdg != null ? d.hdg : d.from;
    $('.rwy').setAttribute('transform', `rotate(${hdg} 100 100)`); $('.rwy g').setAttribute('transform', `translate(100 68) rotate(${-hdg})`); $('.rwy g text').textContent = rwy.replace(/^0/, '');
    $('.rose').setAttribute('aria-label', `Wind from ${d.from} degrees${rwy ? ', runway ' + rwy : ''}`);
    setK('d-temp', `${d.temp == null ? '—' : d.temp}<small>°C</small>`, anim); setK('d-dew', `${d.dew == null ? '—' : d.dew}<small>°C</small>`, anim);
    setK('d-qnh', `${d.qnh == null ? '—' : d.qnh}<small>hPa</small>`, anim); setK('d-sky', d.sky, anim);
    setK('d-vis', `${d.vis}<small>${d.visPlus ? 'km +' : 'km'}</small>`, anim); setK('d-rain', d.rain, anim); setK('d-metar', esc(d.metar), anim);
    chipK('d-cat', d.cat, anim);
    setK('dst-code', esc(D), anim); setK('alt-code', esc(p.a ? p.a.icao : ''), anim);
    $('#alt-sect').hidden = !p.a;
    for (const who of ['dest', 'alt']) {
      const a = p[who]; if (!a) continue;
      setK(who + '-wind', a.wind, anim); setK(who + '-cloud', a.cloud, anim); setK(who + '-vis', a.vis, anim); setK(who + '-tq', a.tq, anim);
      chipK(who + '-cat', a.cat, anim);
    }
    setK('f-tot', `${fmt(tot)}<small>kg block</small>`, anim);
    $$('#fbar i').forEach((el, i) => el.style.flex = p.fuel[i]);
    p.fuel.forEach((v, i) => setK('leg' + i, fmt(v), anim));
    const nm = ['trip', 'final reserve', 'alternate', 'contingency', 'taxi', 'extra'];
    $('#fbar').setAttribute('aria-label', 'Fuel split: ' + p.fuel.map((v, i) => `${nm[i]} ${fmt(v)}`).join(', ') + ' kilograms');
    setK('zfw', `${p.zfw}<small>t</small>`, anim); setK('tow', `${p.tow}<small>t</small>`, anim);
    setK('mtow', `MTOW ${p.mtow.toFixed(1)} t`, anim);
    $('#gauge i').style.width = Math.min(100, parseFloat(p.tow) / p.mtow * 100).toFixed(1) + '%';
    $('#gauge').setAttribute('aria-label', `Take-off weight ${p.tow} of ${p.mtow.toFixed(1)} tonnes maximum`);
    setK('fl', p.fl, anim); setK('mach', p.mach || '—', anim); setK('dist', p.nm + ' NM', anim);
    const n = p.route.length;
    $$('.chain .wp').forEach((w, i) => { w.style.display = i < n ? '' : 'none'; if (i < n) { w.style.setProperty('--i', (n < 2 ? 0 : i * 6 / (n - 1)).toFixed(3)); setK('wp' + i, esc(p.route[i]), anim); } });
    $('.chain').setAttribute('aria-label', 'Route: ' + p.route.join(', '));
    setK('latest', `${esc(p.cs)} · ${O} to ${D}`, anim);
    $('#wel-plan').textContent = `${p.cs} · ${O} to ${D} · ${p.dur}`;
    $('#applied-t').textContent = `Aircraft placed at ${O}${rwy ? ', runway ' + rwy : ''}. Weather set from the plan.`;
    $('#plan-pax').textContent = p.pax;
    $('#cap-src').textContent = p.src === 'sample' ? 'sample data' : 'SimBrief plan';
    $('#ix-note').textContent = p.src === 'sample' ? 'Sample plan in the LIDO layout. Weather and NOTAMs come with the SimBrief plan.' : `SimBrief plan · AIRAC ${p.raw.airac || '—'}. Weather and NOTAMs are from when it was generated.`;
    hints.app = p.src === 'sample' ? 'Sample data · tap anything' : 'SimBrief plan · tap anything'; if (S.screen === 'app') hint.textContent = hints.app;
    plan = p;
    renderBrief(p, anim);
  }
/* the sim: an imported SimBrief plan moves the aircraft to its departure airport and sets that weather (shim.js provides this inside the app) */
function simPlan(p) { if (p && p.src === 'simbrief' && p.json && typeof window.TRAINER_SIMBRIEF === 'function') { try { window.TRAINER_SIMBRIEF(p.json); } catch (e) { /* the page keeps working */ } } }
  /* ---------- briefing: LIDO-style OFP, built from the current plan ---------- */
  const rad = x => x * Math.PI / 180, deg = x => x * 180 / Math.PI;
  const dm = v => { const t = Math.round(Math.abs(v) * 600), d = Math.floor(t / 600), r = t % 600; return [d, p2(Math.floor(r / 10)) + '.' + (r % 10)]; };
  const fLat = v => { const [d, m] = dm(v); return (v < 0 ? 'S' : 'N') + p2(d) + m; };
  const fLon = v => { const [d, m] = dm(v); return (v < 0 ? 'W' : 'E') + String(d).padStart(3, '0') + m; };
  const hm = min => `${Math.floor(min / 60)}:${p2(Math.round(min % 60))}`;
  const hhmm = min => { const t = ((Math.round(min) % 1440) + 1440) % 1440; return p2(Math.floor(t / 60)) + p2(t % 60); };
  const zmin = s => +s.slice(0, 2) * 60 + +s.slice(3, 5);
  const isaT = fl => fl <= 360 ? 15 - 1.98 * fl / 10 : -56.5;
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;');

  function ofp(p) {
    const R = p.raw, T = R.T, trip = p.fuel[0], fin = p.fuel[1], alt = p.fuel[2], cont = p.fuel[3], taxi = p.fuel[4], xtra = p.fuel[5], blk = p.blk, tof = R.tof || blk - taxi;
    const total = p.nav[p.nav.length - 1].cum;
    const rows = p.nav.map(q => ({ q: { id: q.id, awy: q.awy, cum: q.cum, mora: q.mora, wp: q.wp, apt: q.apt }, fl: q.fl, ll: q.ll, gs: q.gs, tas: q.tas, wd: q.wd, ws: q.ws, oat: q.oat, dev: q.dev, dis: q.dis, rdis: Math.max(0, Math.round(total - q.cum)), eet: Math.round(q.eet), eto: T.off + q.eet, efob: q.efob }));
    const legs = rows.filter(r => r.q.wp && !r.q.apt);
    const worst = legs.length ? legs.reduce((a, b) => b.q.mora > a.q.mora ? b : a).q : { id: '—', mora: 0 };
    const sg = n => (n > 0 ? '+' : n < 0 ? '−' : '') + Math.abs(n);
    const U = R.units === 'lbs' ? 'LB' : 'KG', f20 = +p.fl.slice(2), I = R.impacts;
    const imp = [[`ZFW +1000 ${U}`, I.zp], [`ZFW −1000 ${U}`, I.zm], [`FL ${f20 + 20} (+2000 FT)`, I.up], [`FL ${f20 - 20} (−2000 FT)`, I.dn], ['HIGHER COST INDEX', I.hi], ['LOWER COST INDEX', I.lo]].filter(r => r[1]).map(r => [r[0], r[1].burn, r[1].min]);
    const wx = [[p.o.icao, 'DEP', { metar: p.o.metar, taf: p.o.taf, cat: p.dep.cat }], [p.d.icao, 'DEST', { metar: p.d.metar, taf: p.d.taf, cat: p.dest.cat }]];
    if (p.a) wx.push([p.a.icao, 'ALTN', { metar: p.a.metar, taf: p.a.taf, cat: p.alt.cat }]);
    return { trip, fin, alt, cont, taxi, xtra, blk, tof, minTof: R.minTof || trip + cont + alt + fin, altT: R.altT, contT: R.contT, finT: R.finT, xT: R.xT, T, rows, worst, zfw: R.zfwKg, tow: R.towKg, ldw: R.ldwKg, payload: R.payload, paxW: R.paxW, cargo: R.payload - R.paxW, imp, sg, wx, total };
  }
  const tb = (head, body, cls = '') => `<table class="ot ${cls}"><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table>`;
  const th = (t, c = '') => `<th scope="col" class="${c}">${t}</th>`;
  const td_ = (t, c = '') => `<td class="${c}">${t}</td>`;
  const SEC = [['o-hdr', 'Header'], ['o-fuel', 'Planned fuel'], ['o-alt', 'Alternate route'], ['o-rte', 'Routing'], ['o-imp', 'Operational impacts'], ['o-time', 'Times'], ['o-wt', 'Weights'], ['o-nav', 'Navlog'], ['o-wind', 'Wind information'], ['o-fpl', 'ATC flight plan'], ['o-wx', 'Airport weather'], ['o-ntm', 'NOTAMs']];
  const MON = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  const ddhhmm = s => { const d = new Date(s); return isNaN(d) ? '' : p2(d.getUTCDate()) + p2(d.getUTCHours()) + p2(d.getUTCMinutes()); };
  function renderBrief(p, anim) {
    const o = ofp(p), R = p.raw, name = (S.name || 'Ricardo').toUpperCase(), T = o.T, S_ = o.sg, O = esc(p.o.icao), D = esc(p.d.icao), AL = p.a ? esc(p.a.icao) : '';
    const dt = new Date(R.when), date = `${p2(dt.getUTCDate())}${MON[dt.getUTCMonth()]}${String(dt.getUTCFullYear()).slice(2)}`;
    const sec = (id, t, inner, note = '') => `<section class="o-sec" id="${id}"><h3>${t}${note ? `<small>${note}</small>` : ''}</h3>${inner}</section>`;
    const wxT = (p.o.metar.split(' ')[1] || '').slice(2, 6), sample = p.src === 'sample', rw = a => a.rwy ? '/' + esc(a.rwy) : '';
    let h = '';
    h += sec('o-hdr', 'Operational flight plan', `<div class="o-hd"><div class="o-id"><b>${esc(p.cs)}</b><span>${O} <i>→</i> ${D}</span></div>
      <dl class="o-kv"><dt>Date</dt><dd>${date}</dd><dt>Aircraft</dt><dd>${esc(p.ac.full)}${p.ac.engines ? ' · ' + esc(p.ac.engines) : ''}</dd><dt>Release</dt><dd>${esc(R.release)}</dd><dt>Cost index</dt><dd>${esc(R.ci || '—')}</dd><dt>Cruise</dt><dd>${p.fl}${p.mach ? ' · M' + p.mach : ''}</dd><dt>Distance</dt><dd>${p.nm} NM</dd><dt>Flight time</dt><dd>${hm(p.durMin)}</dd><dt>Alternate</dt><dd>${AL || '—'}</dd></dl></div>
      <div class="o-rm"><b>DISP RMKS</b>${(R.rmk.length ? R.rmk : ['NONE']).map(x => `<p>${esc(x)}</p>`).join('')}<p>${wxT ? `WX VALID AT ${wxT}Z. ` : ''}FUEL POLICY: ${esc(R.rule || '—')} CONT, ${o.finT} MIN FINAL RESERVE.${R.units === 'lbs' ? ' PLAN IN POUNDS, SHOWN HERE IN KG.' : ''}</p></div>
      <div class="o-conf"><div><span>Dispatcher</span><b>SIMBRIEF</b></div><div><span>PIC</span><b>${esc(name)}</b></div><div><span>Signature</span><i></i></div></div>`);
    const tAll = p.durMin + o.contT + o.altT + o.finT;
    h += sec('o-fuel', 'Planned fuel', tb(th('') + th('Fuel (kg)', 'r') + th('Airport') + th('Time', 'r'),
      [['Trip', o.trip, D, hm(p.durMin)], [('Cont ' + esc(R.rule || '')).trim(), o.cont, '', hm(o.contT)], ['Altn', o.alt, AL, hm(o.altT)], ['Final reserve', o.fin, '', hm(o.finT)], ['Min take-off fuel', o.minTof, '', hm(tAll), 'sum'], ['Extra', o.xtra, '', hm(o.xT)], ['Take-off fuel', o.tof, '', hm(tAll + o.xT), 'sum'], ['Taxi', o.taxi, '', hm(T.taxiOut + T.taxiIn)], ['Block fuel', o.blk, '', hm(tAll + o.xT + T.taxiOut + T.taxiIn), 'tot']]
        .map(r => `<tr class="${r[4] || ''}">${td_(r[0])}${td_(r[1], 'r')}${td_(r[2])}${td_(r[3], 'r')}</tr>`).join('')));
    h += sec('o-alt', 'Alternate route', R.altn ? tb(['Apt', 'Trk', 'Dist', 'Via', 'FL', 'WC', 'Time', 'Fuel'].map((x, i) => th(x, i > 0 && i !== 3 ? 'r' : '')).join(''),
      `<tr>${td_(AL)}${td_(R.altn.trk == null ? '—' : p3(Math.round(R.altn.trk)), 'r')}${td_(R.altn.dist, 'r')}${td_(esc(R.altn.via))}${td_(p3(R.altn.fl), 'r')}${td_(esc(R.altn.wc || '—'), 'r')}${td_(hm(R.altn.ete), 'r')}${td_(R.altn.burn, 'r')}</tr>`) : '<p class="o-sub">No alternate in this plan.</p>');
    h += sec('o-rte', 'Routing', `<p class="o-mono">${O}${rw(p.o)} ${R.sid ? 'SID ' + esc(R.sid) + ' ' : ''}${esc(R.route)} ${R.star ? 'STAR ' + esc(R.star) + ' ' : ''}${D}${rw(p.d)}</p><p class="o-sub">${p.nm} NM · ${sample ? 'sample route' : 'AIRAC ' + esc(R.airac || '—') + ' · generated ' + esc((R.generated || '').slice(0, 16).replace('T', ' ')) + 'Z'}</p>`);
    h += sec('o-imp', 'Operational impacts', o.imp.length ? tb(th('Change') + th('Trip (kg)', 'r') + th('Time (min)', 'r'), o.imp.map(r => `<tr>${td_(r[0])}${td_(S_(r[1]), 'r')}${td_(S_(r[2]), 'r')}</tr>`).join('')) : '<p class="o-sub">SimBrief did not include impacts for this plan.</p>', sample ? 'Sample estimates' : '');
    const sk = R.sched, sv = (a, b) => a == null ? b : a;
    h += sec('o-time', 'Times', tb(th('') + th('Estimated', 'r') + th('Sked', 'r') + th('Actual', 'r'),
      [['Out', T.out, sk.out], ['Off', T.off, sk.off], ['On', T.on, sk.on], ['In', T.in, sk.in]].map(r => `<tr>${td_(r[0])}${td_(hhmm(r[1]) + 'Z', 'r')}${td_(hhmm(sv(r[2], r[1])) + 'Z', 'r')}${td_('<i class="blank"></i>', 'r')}</tr>`).join('') +
      `<tr class="sum">${td_('Block time')}${td_(hm(T.in - T.out), 'r')}${td_(hm(sv(sk.in, T.in) - sv(sk.out, T.out)), 'r')}${td_('<i class="blank"></i>', 'r')}</tr><tr>${td_('Air time')}${td_(hm(p.durMin), 'r')}${td_(hm(p.durMin), 'r')}${td_('<i class="blank"></i>', 'r')}</tr>`));
    h += sec('o-wt', 'Weights', tb(th('') + th('Est (kg)', 'r') + th('Max (kg)', 'r') + th('Actual', 'r'),
      [[`Pax (${p.pax} × ${R.paxWt})`, o.paxW, ''], ['Cargo', o.cargo, ''], ['Payload', o.payload, Math.max(0, R.mzfw - p.oew)], ['Zero fuel', o.zfw, R.mzfw], ['Fuel', o.tof, ''], ['Take-off', o.tow, R.mtow], ['Landing', o.ldw, R.mldw]]
        .map((r, i) => `<tr class="${[2, 3, 5, 6].includes(i) ? 'sum' : ''}">${td_(r[0])}${td_(r[1], 'r')}${td_(r[2], 'r')}${td_('<i class="blank"></i>', 'r')}</tr>`).join('')));
    const head = ['Position', 'Awy', 'FL', 'MORA', 'Wind', 'OAT', 'TAS', 'GS', 'Dis', 'Rdis', 'EET', 'ETO', 'EFOB', 'Lat', 'Long'].map((x, i) => th(x, i > 1 && i < 13 ? 'r' : '')).join('');
    const body = o.rows.map(r => `<tr class="${r.q.wp ? '' : 'pt'}">${td_(esc(r.q.id), r.q.wp ? 'id' : 'id dim')}${td_(esc(r.q.awy))}${td_(r.fl == null ? '—' : p3(r.fl), 'r')}${td_(r.q.wp && !r.q.apt ? r.q.mora : r.q.wp ? '—' : '', 'r')}${td_(r.wd == null ? '' : p3(r.wd) + '/' + p3(r.ws), 'r')}${td_(r.oat == null ? '' : (r.oat > 0 ? '+' : r.oat < 0 ? '−' : '') + Math.abs(r.oat), 'r')}${td_(r.tas || '', 'r')}${td_(r.gs ? Math.round(r.gs) : '', 'r')}${td_(r.dis ? Math.round(r.dis) : '', 'r')}${td_(r.rdis, 'r')}${td_(hhmm(r.eet), 'r')}${td_(hhmm(r.eto), 'r')}${td_(r.efob.toFixed(1), 'r')}${td_(fLat(r.ll[0]), 'dim')}${td_(fLon(r.ll[1]), 'dim')}</tr>`).join('');
    h += sec('o-nav', 'Navlog', `<p class="o-sub">${o.worst.mora ? `Most critical MORA ${o.worst.mora} (${(o.worst.mora * 100).toLocaleString('en-US')} FT) at ${esc(o.worst.id)}` : 'MORA not given in this plan'}</p><div class="o-sc"><table class="ot nav" aria-label="Navigation log"><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table></div>`);
    const wp = o.rows.filter(r => r.q.wp && !r.q.apt), pick = [[wp[0], 'Climb'], [o.rows.find(r => r.q.id === 'T/C'), 'Top of climb'], [o.rows.find(r => r.q.id === 'T/D'), 'Top of descent'], [wp[wp.length - 1], 'Descent']].filter(x => x[0] && x[0].fl != null).filter((x, i, a) => a.findIndex(y => y[0] === x[0]) === i);
    h += sec('o-wind', 'Wind information', tb(th('') + th('Point') + th('FL', 'r') + th('Wind', 'r') + th('Temp dev', 'r'),
      pick.map(([r, lab]) => `<tr>${td_(lab)}${td_(esc(r.q.id))}${td_(p3(r.fl), 'r')}${td_(p3(r.wd) + '/' + p3(r.ws), 'r')}${td_((r.dev >= 0 ? 'P' : 'M') + Math.abs(r.dev), 'r')}</tr>`).join('')));
    h += sec('o-fpl', 'ATC flight plan', `<pre class="o-fpl">${esc(R.fpl || 'No ATC flight plan in this plan.')}</pre>`);
    h += sec('o-wx', 'Airport weather', o.wx.map(([ic, role, w]) => `<div class="o-wx"><div class="o-wh"><b>${esc(ic)}</b><span>${role}</span><span class="chip ${w.cat.toLowerCase()}" data-cat="${w.cat}">${w.cat}</span></div><p class="o-mono"><em>METAR</em> ${esc(w.metar || 'Not available')}</p><p class="o-mono"><em>TAF</em> ${esc(w.taf || 'Not available')}</p></div>`).join(''));
    const nt = a => { if (!a) return ''; const L = a.notam || [], MAX = 6, one = n => `<li><b>${esc(a.icao)}</b><span>${esc(((n.notam_id || '') + ' ' + String(n.notam_text || '').replace(/\s+/g, ' ').trim()).trim())}</span><em>${esc(ddhhmm(n.date_effective))}–${esc(ddhhmm(n.date_expire))}</em></li>`; return L.slice(0, MAX).map(one).join('') + (L.length > MAX ? `<li><b>${esc(a.icao)}</b><span>+ ${L.length - MAX} more in the SimBrief plan</span><em></em></li>` : ''); };
    const ntm = nt(p.o) + nt(p.d) + nt(p.a);
    h += sec('o-ntm', 'NOTAMs', ntm ? `<ul class="o-nt">${ntm}</ul>` : '<p class="o-sub">No NOTAMs in this plan.</p>', sample ? 'Sample' : '');
    const sc = $('#ofp-sc'), top = sc.scrollTop;
    sc.innerHTML = h; sc.scrollTop = top;
    $('#brf-cs').textContent = p.cs; $('#brf-rt').textContent = `${p.o.icao} to ${p.d.icao} · ${hm(p.durMin)} · ${p.nm} NM`;
    if (anim && !reduce) { sc.classList.remove('fresh'); void sc.offsetWidth; sc.classList.add('fresh'); }
    onOfpScroll();
  }
  $('#ofp-ix').innerHTML = SEC.map(([id, t], i) => `<button class="ix" data-sec="${id}" aria-current="${i === 0}"><span class="n">${p2(i + 1)}</span>${t}</button>`).join('');
  function onOfpScroll() {
    const sc = $('#ofp-sc'); let cur = SEC[0][0];
    if (!sc.clientHeight) return;
    for (const [id] of SEC) { const e = document.getElementById(id); if (e && e.offsetTop - sc.offsetTop <= sc.scrollTop + 48) cur = id; }
    if (sc.scrollTop + sc.clientHeight >= sc.scrollHeight - 2) cur = SEC[SEC.length - 1][0];
    $$('#ofp-ix .ix').forEach(b => b.setAttribute('aria-current', b.dataset.sec === cur));
  }
  $('#ofp-sc').addEventListener('scroll', onOfpScroll, { passive: true });
  $('#ofp-ix').addEventListener('click', e => {
    const b = e.target.closest('.ix'); if (!b) return; const sc = $('#ofp-sc'), el = document.getElementById(b.dataset.sec);
    sc.scrollTo({ top: el.offsetTop - sc.offsetTop - 8, behavior: reduce ? 'auto' : 'smooth' });
    $$('#ofp-ix .ix').forEach(x => x.setAttribute('aria-current', x === b));
  });

  /* ---------- screens ---------- */
  const hints = {
    off: 'Click the dark screen to power on',
    boot: 'Power-on animation · click to skip',
    id: 'First run only: name and ID are saved after this',
    import: 'Importing…',
    welcome: 'Welcome · click to continue',
    app: 'Sample data · tap anything'
  };
  function killToast() { if (S.refCtl) S.refCtl.abort(); S.tt.forEach(clearTimeout); S.tt = []; S.refreshing = false; $('#toast').classList.remove('on'); $$('[data-refresh]').forEach(b => { b.removeAttribute('aria-busy'); const t = $('.rf-t', b); if (t) t.textContent = b.dataset.rl || (b.id === 'refresh' ? 'Refresh plan' : 'Import again'); }); }
  function go(name) {
    clearTimers(); vid.pause();
    if (name !== 'app') { killToast(); if (typeof closeCC === 'function') closeCC(false); }
    S.screen = name;
    screens.forEach(n => { const el = $('#s-' + n); el.hidden = n !== name; });
    hint.textContent = hints[name];
    if (name === 'boot') { vid.currentTime = 0; S.booted = true; later(afterBoot, 1800); /* the sim has no video: the A320 mark is shown instead */ if (reduce) { vid.pause(); vid.currentTime = 7; later(afterBoot, 1400); } }
    if (name === 'id') { later(() => (S.name ? $('#pid') : $('#nm')).focus({ preventScroll: true }), 400); }
    if (name === 'import') runImport();
    if (name === 'welcome') showWelcome();
    if (name === 'app') { $('#sid').textContent = S.id || '—'; $('#snm').textContent = S.name || '—'; }
  }
  const afterBoot = () => { if (S.screen !== 'boot') return; ready() ? go('import') : go('id'); };

  $('#s-off').addEventListener('click', () => { if (!S.booted) go('boot'); else S.plan ? go('welcome') : (ready() ? go('import') : go('id')); });
  $('#s-boot').addEventListener('click', afterBoot);
  $('#sleep').addEventListener('click', () => go('off'));

  /* ---------- welcome ---------- */
  function showWelcome() {
    const n = S.name || 'Ricardo', el = $('#wel-nm');
    el.textContent = n; el.classList.toggle('long', n.length > 12);
    later(() => { if (S.screen === 'welcome') go('app'); }, 3600);
  }
  $('#s-welcome').addEventListener('click', () => go('app'));

  /* ---------- name and SimBrief ID ---------- */
  const pid = $('#pid'), phint = $('#phint'), inbox = $('#inbox'), nm = $('#nm'), nhint = $('#nhint'), nmbox = $('#nmbox');
  const PH = 'Your 6-digit Pilot ID, from SimBrief › Account Settings.', NH = 'We will greet you with it each time the tablet starts.';
  const setHint = (msg, bad) => { phint.textContent = msg; phint.dataset.bad = !!bad; inbox.dataset.bad = !!bad; };
  const setNHint = (msg, bad) => { nhint.textContent = msg; nhint.dataset.bad = !!bad; nmbox.dataset.bad = !!bad; };
  const resetFields = () => { pid.value = ''; nm.value = S.name || ''; setHint(PH, false); setNHint(NH, false); };
  const digits = s => String(s).replace(/\D/g, '').slice(0, 6);
  pid.addEventListener('input', () => { const d = digits(pid.value); if (pid.value !== d) pid.value = d; setHint(PH, false); });
  pid.addEventListener('paste', e => { e.preventDefault(); const d = digits((e.clipboardData || window.clipboardData).getData('text')); pid.value = d; pid.setSelectionRange(d.length, d.length); setHint(PH, false); });
  nm.addEventListener('input', () => setNHint(NH, false));
  nm.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); const clean = nm.value.replace(/\s+/g, ' ').trim(); if (clean) pid.focus(); else submitId(); } });
  pid.addEventListener('keydown', e => { if (e.key === 'Enter') submitId(); });
  $('#go-import').addEventListener('click', submitId);
  function submitId() {
    const clean = nm.value.replace(/\s+/g, ' ').trim(), id = digits(pid.value);
    let bad = false;
    if (!clean) { setNHint('Please enter a name, up to 20 characters.', true); bad = true; }
    if (!/^\d{6}$/.test(id)) { setHint(id.length ? `A Pilot ID is 6 digits. You have entered ${id.length}.` : 'Please enter your 6-digit Pilot ID.', true); bad = true; }
    if (bad) { (clean ? pid : nm).focus(); return; }
    S.name = clean; S.id = id; store.set('efb-name', S.name); store.set('efb-simbrief-id', S.id); S.fail = false; go('import');
  }

  /* ---------- first import (full screen): the real pull ---------- */
  let impCtl = null;
  const impRows = () => $$('#stages li');
  const impStage = (i, msg) => { const rows = impRows(); $('#imp-s').textContent = msg; rows[i].dataset.s = 'active'; if (i) rows[i - 1].dataset.s = 'done'; };
  function runImport() {
    const imp = $('#imp'); imp.classList.remove('done', 'failed');
    $('#imp-h').textContent = 'Importing your flight plan';
    impRows().forEach(r => r.dataset.s = 'pending');
    impStage(0, 'Contacting SimBrief…');
    if (impCtl) impCtl.abort(); const mine = impCtl = new AbortController();
    const fail = e => { if (mine.signal.aborted) return; failImport(e); };
    if (S.fail) { later(() => fail(new SB.SBError('network', 'demo')), 1200); return; }
    if (S.demo) { S.demo = false; later(() => finishImport(PLANS.A), 1400); return; } /* controls bar: the animation on the sample plan, no network */
    SB.fetchLatest(S.id, mine.signal).then(json => {
      if (mine.signal.aborted) return;
      let p; try { p = SB.map(json); } catch (e) { return fail(e); }
      finishImport(p);
    }).catch(fail);
  }
  function failImport(e) {
    const m = msgOf(e), imp = $('#imp'); imp.classList.add('failed');
    $('#fail-h').textContent = m.h; $('#fail-p').textContent = m.p;
    $('#sample').hidden = !['blocked', 'network', 'timeout', 'server'].includes(e && e.kind);
    hint.textContent = 'Import failed · ' + m.h;
  }
  /* the remaining stages play quickly once the plan is in hand, naming what was actually read */
  function finishImport(p) {
    const imp = $('#imp'); imp.classList.remove('failed');
    const steps = [[1, `Reading ${p.cs}: route, fuel and weights…`], [2, `Setting the weather at ${p.o.icao}…`], [3, `Placing the aircraft${p.o.rwy ? ' on runway ' + p.o.rwy : ''}…`]];
    let t = 150;
    impRows()[0].dataset.s = 'done';
    steps.forEach(([i, msg]) => { later(() => impStage(i, msg), t); t += reduce ? 200 : 650; });
    later(() => {
      impRows()[3].dataset.s = 'done'; imp.classList.add('done');
      $('#imp-h').textContent = 'Flight plan ready';
      $('#imp-s').textContent = `${p.o.icao} to ${p.d.icao}${p.o.rwy ? ' · runway ' + p.o.rwy : ''}${p.ac.a32 ? '' : ' · ' + p.ac.name + ', not an A320'}`;
    }, t);
    later(() => { S.plan = true; S.src = p.src; renderPlan(p, false); simPlan(p); S.pax = p.pax; S.edited = false; renderCabin(); renderCL(); go('welcome'); }, t + 1300);
  }
  $('#retry').addEventListener('click', () => { S.fail = false; go('import'); });
  $('#sample').addEventListener('click', () => { S.fail = false; impRows().forEach(r => r.dataset.s = 'pending'); finishImport(PLANS.A); });
  $('#chid').addEventListener('click', () => { resetFields(); go('id'); });
  $('#set-chid').addEventListener('click', () => { resetFields(); go('id'); });

  /* ---------- refresh: a notification, then the new plan replaces the old one ---------- */
  const toast = $('#toast');
  function toastState(s, h, sub) { toast.dataset.s = s; $('#t-h').textContent = h; $('#t-s').textContent = sub; }
  function busy(on) {
    $$('[data-refresh]').forEach(b => { on ? b.setAttribute('aria-busy', 'true') : b.removeAttribute('aria-busy'); const t = $('.rf-t', b); if (t) t.textContent = on ? 'Refreshing…' : (b.dataset.rl || (b.id === 'refresh' ? 'Refresh plan' : 'Import again')); });
  }
  function refreshPlan() {
    if (S.refreshing || S.screen !== 'app') return;
    S.refreshing = true; busy(true);
    toastState('busy', 'Refreshing plan', 'Contacting SimBrief…'); toast.classList.add('on');
    const finish = (next, anim) => {
      busy(false);
      if (next.rid && next.rid === plan.rid && next.src === plan.src || next === plan) toastState('ok', 'Plan is up to date', `${plan.cs} · ${plan.o.icao} to ${plan.d.icao}`);
      else {
        toastState('ok', 'Plan updated', `${next.cs} · ${next.o.icao} to ${next.d.icao}`);
        tlater(() => { renderPlan(next, true); simPlan(next); S.pax = next.pax; S.edited = false; renderCabin(true); renderCL(); }, 450);
      }
      tlater(() => { toast.classList.remove('on'); S.refreshing = false; }, 2600);
    };
    const failed = e => {
      busy(false); const m = msgOf(e);
      toastState('err', m.t, 'Your current plan is unchanged.');
      tlater(() => { toast.classList.remove('on'); S.refreshing = false; }, 3200);
    };
    if (S.failNext) { S.failNext = false; tlater(() => failed(new SB.SBError('network', 'demo')), 1400); return; }
    if (S.src === 'sample') { /* sample mode, as the hosted preview runs: a changed plan, then "already up to date" */
      const msgs = ['Reading route, fuel and weights…', 'Setting the weather…', 'Placing the aircraft…'];
      msgs.forEach((m, i) => tlater(() => $('#t-s').textContent = m, (i + 1) * 800));
      tlater(() => finish(PLANS[SEQ[S.refreshN++ % SEQ.length]]), (msgs.length + 1) * 800 + 100);
      return;
    }
    if (S.refCtl) S.refCtl.abort(); const mine = S.refCtl = new AbortController();
    SB.fetchLatest(S.id, mine.signal).then(json => {
      if (mine.signal.aborted) return;
      let next; try { next = SB.map(json); } catch (e) { return failed(e); }
      $('#t-s').textContent = 'Reading route, fuel and weights…'; tlater(() => finish(next), 600);
    }).catch(e => { if (!mine.signal.aborted) failed(e); });
  }
  $$('[data-refresh]').forEach(b => b.addEventListener('click', refreshPlan));

  /* ---------- tabs ---------- */
  const PG = { overview: 'Overview', briefing: 'Briefing', cabin: 'Cabin', checklists: 'Checklists', setup: 'Setup' };
  function tab(name) {
    $('#sb-pg').textContent = PG[name] || name;
    $$('.tab').forEach(b => b.setAttribute('aria-selected', b.dataset.tab === name));
    $$('.pane').forEach(p => p.classList.toggle('on', p.id === 'p-' + name));
    if (name === 'briefing') onOfpScroll();
  }
  $$('.tab').forEach(b => b.addEventListener('click', () => tab(b.dataset.tab)));
  $$('[data-go]').forEach(b => b.addEventListener('click', () => tab(b.dataset.go)));
  $('#begin').addEventListener('click', () => { tab('checklists'); });

  /* ---------- menu bar + Control Centre ---------- */
  const ccEl = $('#cc'), ccScrim = $('#cc-scrim'), ccBtn = $('#sb-cc'), tabletEl = $('#tablet');
  const FM = {
    dnd: { name: 'Do Not Disturb', icon: '<path class="fl" d="M20 14.2A8 8 0 0 1 9.8 4a8 8 0 1 0 10.2 10.2z"/>' },
    focus: { name: 'Focus', icon: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3.6"/><circle class="fl" cx="12" cy="12" r="1.1"/>' }
  };
  const CC = { open: false, wifi: true, bt: true, mode: store.get('efb-focus') || null, opts: false, t: 0 };
  if (!FM[CC.mode]) CC.mode = null;
  let lastMode = CC.mode || 'dnd';
  function renderCC() {
    const m = CC.mode, f = FM[m || lastMode];
    $('#c-focus').setAttribute('aria-pressed', !!m);
    $('#c-ft').textContent = m ? f.name : 'Focus';
    $('#c-fs').textContent = m ? 'On' : 'Off';
    $('#c-fi').innerHTML = f.icon;
    $$('.co').forEach(b => b.setAttribute('aria-checked', b.dataset.fm === m));
    const mb = $('#sb-f'); mb.hidden = !m;
    if (m) { $('#sb-fi').innerHTML = f.icon; mb.setAttribute('aria-label', f.name + ' is on'); }
    $('#c-wifi').setAttribute('aria-pressed', CC.wifi); $('#c-wifi-s').textContent = CC.wifi ? 'Trainer LAN' : 'Off';
    $('#c-bt').setAttribute('aria-pressed', CC.bt); $('#c-bt-s').textContent = CC.bt ? 'On' : 'Off';
    const w = $('#sb-w'); w.setAttribute('aria-label', CC.wifi ? 'Wi-Fi connected' : 'Wi-Fi off');
    $$('path:not(.sl)', w).forEach(x => x.classList.toggle('dim', !CC.wifi)); $('.sl', w).style.display = CC.wifi ? 'none' : '';
    $('#c-opts').dataset.open = CC.opts; $('#c-fchev').setAttribute('aria-expanded', CC.opts);
  }
  const setMode = m => { CC.mode = m; if (m) lastMode = m; store.set('efb-focus', m); renderCC(); };
  function openCC(withOpts) {
    if (S.screen !== 'app') return;
    clearTimeout(CC.t); CC.open = true;
    if (withOpts) CC.opts = true;
    renderCC();
    ccEl.classList.add('on'); ccScrim.classList.add('on');
    ccEl.removeAttribute('inert'); ccEl.setAttribute('aria-hidden', 'false'); ccBtn.setAttribute('aria-expanded', 'true');
    requestAnimationFrame(() => $('#c-wifi').focus({ preventScroll: true }));
  }
  function closeCC(ret = true) {
    if (!CC.open) return;
    CC.open = false;
    ccEl.classList.remove('on'); ccScrim.classList.remove('on');
    ccEl.setAttribute('inert', ''); ccEl.setAttribute('aria-hidden', 'true'); ccBtn.setAttribute('aria-expanded', 'false');
    if (ret) ccBtn.focus({ preventScroll: true });
    CC.t = setTimeout(() => { if (!CC.open) { CC.opts = false; renderCC(); } }, 650);
  }
  ccBtn.addEventListener('click', () => CC.open ? closeCC() : openCC());
  $('#sb-f').addEventListener('click', () => CC.open ? closeCC() : openCC(true));
  ccScrim.addEventListener('click', () => closeCC());
  addEventListener('keydown', e => {
    if (!CC.open) return;
    if (e.key === 'Escape') { e.preventDefault(); closeCC(); return; }
    if (e.key !== 'Tab') return;
    const f = [ccBtn, ...$$('button,input', ccEl).filter(x => x.offsetParent !== null && getComputedStyle(x).visibility !== 'hidden')];
    const i = f.indexOf(document.activeElement);
    if (e.shiftKey && i <= 0) { e.preventDefault(); f[f.length - 1].focus(); }
    else if (!e.shiftKey && i === f.length - 1) { e.preventDefault(); f[0].focus(); }
  });
  $('#c-wifi').addEventListener('click', () => { CC.wifi = !CC.wifi; renderCC(); });
  $('#c-bt').addEventListener('click', () => { CC.bt = !CC.bt; renderCC(); });
  $('#c-focus').addEventListener('click', () => setMode(CC.mode ? null : lastMode));
  $('#c-fchev').addEventListener('click', () => { CC.opts = !CC.opts; renderCC(); });
  $$('.co').forEach(b => b.addEventListener('click', () => setMode(CC.mode === b.dataset.fm ? null : b.dataset.fm)));
  /* brightness in nits: 1,800 is what the glass gave before; above that is sunlight boost. The cockpit turns the number into light. */
  const NITS = { min: 100, max: 3200, def: 1800, step: 50 }, IS_DEV = document.documentElement.classList.contains('device');
  let nits = (v => Number.isFinite(v) && v >= NITS.min && v <= NITS.max ? Math.round(v / NITS.step) * NITS.step : NITS.def)(parseInt(store.get('efb-nits'), 10));
  let smudge = (v => v >= 1 && v <= 4 ? v : 2)(parseInt(store.get('efb-smudge'), 10));
  const nitsText = v => v.toLocaleString('en-US') + ' nits';
  const showNits = () => {
    $('#c-nits').textContent = nitsText(nits); $('#v-bri').textContent = nitsText(nits);
    if (!IS_DEV) tabletEl.style.filter = nits === NITS.def ? '' : nits < NITS.def ? `brightness(${(0.35 + 0.65 * (nits - NITS.min) / (NITS.def - NITS.min)).toFixed(3)})` : `brightness(${(1 + 0.3 * (nits - NITS.def) / (NITS.max - NITS.def)).toFixed(3)})`;
    $$('#seg-smu button').forEach(b => b.setAttribute('aria-checked', +b.dataset.smu === smudge));
  };
  const writeDisplay = () => { try { SimVar.SetSimVarValue('L:A32NX_TRAINER_EFB_NITS', 'number', nits); SimVar.SetSimVarValue('L:A32NX_TRAINER_EFB_SMUDGE', 'number', smudge); } catch {} };
  const setNits = (v, commit) => { nits = v; showNits(); sB.draw(); sS.draw(); writeDisplay(); if (commit) store.set('efb-nits', nits); };
  const nitsO = { min: NITS.min, max: NITS.max, step: NITS.step, get: () => nits, text: nitsText, set: setNits };
  const sB = mkSld($('#c-bri'), nitsO); sB.classList.add('flat');
  const sS = mkSld($('#s-bri'), nitsO);
  let volume = 55;
  const sVol = mkSld($('#c-vol'), { min: 0, max: 100, step: 1, get: () => volume, text: v => v + ' percent', set: v => { volume = v; sVol.draw(); } }); sVol.classList.add('flat');
  $('#seg-smu').addEventListener('click', e => { const b = e.target.closest('[data-smu]'); if (!b) return; smudge = +b.dataset.smu; store.set('efb-smudge', smudge); showNits(); writeDisplay(); });
  showNits();
  $('#cbf').setAttribute('width', (20.5 * BAT / 100).toFixed(1)); $('#cbp').textContent = BAT + '%'; $('.c-bat').dataset.low = BAT <= 20;
  renderCC();

  /* ---------- SimConnect layer ----------
     The page only ever talks to FlyByWire's SimVar API: SimVar.GetSimVarValue(name, unit) and SimVar.SetSimVarValue(name, unit, value).
     In the app that API is served by shim.js and the bridge; here, when it is missing, a mock sim stands in so the screens can be seen working.
     COM1: 'COM ACTIVE FREQUENCY:1' and 'COM STANDBY FREQUENCY:1' in Hz, event 'K:COM1_RADIO_SWAP'. */
  const mockSim = (() => {
    const COCKPIT0 = { 'L:A32NX_OVHD_ELEC_BAT_1_PB_IS_AUTO': 0, 'L:A32NX_OVHD_ELEC_BAT_2_PB_IS_AUTO': 0, 'L:A32NX_OVHD_ELEC_EXT_PWR_PB_IS_ON': 0, 'L:A32NX_OVHD_ADIRS_IR_1_MODE_SELECTOR_KNOB': 0, 'L:A32NX_OVHD_ADIRS_IR_2_MODE_SELECTOR_KNOB': 0, 'L:A32NX_OVHD_ADIRS_IR_3_MODE_SELECTOR_KNOB': 0, 'L:A32NX_PARK_BRAKE_LEVER_POS': 1, 'CABIN SEATBELTS ALERT SWITCH': 0, 'LIGHT BEACON': 0, 'L:A32NX_AUTOTHRUST_TLA:1': 0, 'L:A32NX_AUTOTHRUST_TLA:2': 0, 'TRANSPONDER STATE:1': 1 };
    const v = { 'COM ACTIVE FREQUENCY:1': 118700000, 'COM STANDBY FREQUENCY:1': 121500000, ...COCKPIT0 };
    const STEPS = [['L:A32NX_OVHD_ELEC_BAT_1_PB_IS_AUTO', 1], ['L:A32NX_OVHD_ELEC_BAT_2_PB_IS_AUTO', 1], ['L:A32NX_OVHD_ELEC_EXT_PWR_PB_IS_ON', 1], ['L:A32NX_OVHD_ADIRS_IR_1_MODE_SELECTOR_KNOB', 1], ['L:A32NX_OVHD_ADIRS_IR_2_MODE_SELECTOR_KNOB', 1], ['L:A32NX_OVHD_ADIRS_IR_3_MODE_SELECTOR_KNOB', 1], ['CABIN SEATBELTS ALERT SWITCH', 1], ['LIGHT BEACON', 1], ['TRANSPONDER STATE:1', 4]]; let cs = 0;
    const NEXT = [121700000, 118700000, 119250000, 121500000]; let n = 0, up = true;
    return {
      up: () => up,
      get: name => (up && name in v ? v[name] : 0),
      has: name => name in v,
      set(name, value) {
        if (!up) return false;
        if (name in COCKPIT0) { v[name] = value; return true; }
        if ((name === 'COM ACTIVE FREQUENCY:1' || name === 'COM STANDBY FREQUENCY:1') && value >= 118000000 && value <= 136975000) v[name] = Math.round(value);
        return true;
      },
      tune() { v['COM STANDBY FREQUENCY:1'] = NEXT[n++ % NEXT.length]; },
      cockpit() { if (cs < STEPS.length) { const [k, x] = STEPS[cs++]; v[k] = x; } return cs; },
      cockreset() { Object.assign(v, COCKPIT0); cs = 0; },
      toggle() { up = !up; return up; }
    };
  })();
  if (!window.SimVar) window.SimVar = { GetSimVarValue: (name, unit) => mockSim.get(name), SetSimVarValue: (name, unit, value) => mockSim.set(name, value) };
  const hzToMhz = hz => (hz / 1e6).toFixed(3);
  const COM = { a: null, s: null };
  function pollCom() {
    const a = SimVar.GetSimVarValue('COM ACTIVE FREQUENCY:1', 'Hz'), s = SimVar.GetSimVarValue('COM STANDBY FREQUENCY:1', 'Hz');
    const okv = x => Number.isFinite(x) && x >= 118e6 && x <= 137e6;
    const ok = okv(a) && okv(s), tile = $('#c-com'), fa = $('#com-a'), fs = $('#com-s'), first = COM.a === null;
    tile.dataset.link = ok ? 'ok' : 'off';
    $('#com-u').textContent = ok ? 'MHz · active' : 'Waiting for the sim';
    const ta = ok ? hzToMhz(a) : '---.---', ts = ok ? hzToMhz(s) : '---.---';
    if (fa.textContent !== ta) { fa.textContent = ta; if (!first && ok && COM.a !== null) { fa.classList.remove('chg'); void fa.offsetWidth; fa.classList.add('chg'); } }
    if (fs.textContent !== ts) { fs.textContent = ts; if (!first && ok && COM.s !== null) { fs.classList.remove('chg'); void fs.offsetWidth; fs.classList.add('chg'); } }
    const sw = $('#com-swap'); sw.setAttribute('aria-label', ok ? `Swap active and standby frequencies. Active ${ta}, standby ${ts}` : 'Swap unavailable: no sim data'); sw.disabled = !ok;
    COM.a = ok ? a : null; COM.s = ok ? s : null; if (first) COM.a = COM.a, COM.s = COM.s;
  }
  $('#com-swap').addEventListener('click', () => {
    const a = SimVar.GetSimVarValue('COM ACTIVE FREQUENCY:1', 'Hz'), s = SimVar.GetSimVarValue('COM STANDBY FREQUENCY:1', 'Hz');
    const okv = x => Number.isFinite(x) && x >= 118e6 && x <= 137e6;
    if (!okv(a) || !okv(s)) return;
    SimVar.SetSimVarValue('COM ACTIVE FREQUENCY:1', 'Hz', s); SimVar.SetSimVarValue('COM STANDBY FREQUENCY:1', 'Hz', a);
    setTimeout(pollCom, 220);
  });
  pollCom(); setInterval(pollCom, 250);
  writeDisplay(); setInterval(writeDisplay, 3000);

  /* ---------- cabin: A320 seat map, 1 class or 2 class ---------- */
  const XS = []; for (let i = 0; i < 11; i++) XS.push(450 + i * 57); XS.push(1090); for (let i = 0; i < 17; i++) XS.push(1160 + i * 57);
  const YS = [157, 191, 225, 292, 326, 360], NCOL = XS.length, NSEAT = NCOL * 6;
  const BIZ_ROWS = 3;
  const seatInfo = (cfg, i) => { /* → null | {cls:'e'|'b', blocked:boolean} */
    const col = Math.floor(i / 6), k = i % 6;
    if (cfg === 2 && col < BIZ_ROWS) return { cls: 'b', blocked: k === 1 || k === 4 };
    return { cls: 'e', blocked: false };
  };
  const ORDER = (() => { const a = [...Array(NSEAT).keys()]; let s = 20261208; const r = () => (s = (s * 1664525 + 1013904223) >>> 0) / 4294967296; for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(r() * (i + 1));[a[i], a[j]] = [a[j], a[i]]; } return a; })();
  const capOf = cfg => [...Array(NSEAT).keys()].filter(i => !seatInfo(cfg, i).blocked).length;
  const half = `<g id="half"><path class="th" d="M890 130C940 128 975 120 992 108L1036 18H1078L1068 40H1380V130M1420 18V130M1426 18V130"/>
    <rect class="th" x="222" y="167" width="50" height="22" rx="6" transform="rotate(-22 247 178)"/><rect class="th" x="168" y="188" width="50" height="22" rx="6" transform="rotate(-32 193 199)"/><rect class="th" x="118" y="228" width="64" height="24" rx="7" transform="rotate(-62 150 240)"/>
    <path class="th" d="M292 142H358V250H292Z"/><path class="th" d="M425 134V250"/><rect class="dr" x="362" y="142" width="58" height="30" rx="9"/>
    <rect class="dr" x="1076" y="136" width="36" height="12" rx="4"/><rect class="dr" x="1138" y="136" width="36" height="12" rx="4"/>
    <path class="th" d="M2122 142H2192V252H2122Z"/><rect class="dr" x="2194" y="150" width="54" height="28" rx="10" transform="rotate(9 2221 164)"/></g>`;
  const frame = `<svg viewBox="0 0 2298 550" role="img" id="sm-svg"><defs>${half}</defs>
    <path class="fz" d="M360 130H2110C2170 130 2230 144 2278 158V392C2230 406 2170 420 2110 420H360C190 415 70 350 22 275C70 200 190 135 360 130Z"/>
    <use href="#half"/><use href="#half" transform="translate(0 550) scale(1 -1)"/><path class="th" d="M318 250V300"/>
    <g id="zone"></g><g id="seats"></g></svg>`;
  $('#seatmap').innerHTML = frame;
  function occupied(cfg, n) { const set = new Set(); for (const i of ORDER) { if (set.size >= n) break; if (!seatInfo(cfg, i).blocked) set.add(i); } return set; }
  function renderCabin(anim) {
    const cap = capOf(S.cfg); S.pax = Math.max(0, Math.min(cap, S.pax));
    const occ = occupied(S.cfg, S.pax);
    let svg = '';
    for (let i = 0; i < NSEAT; i++) {
      const info = seatInfo(S.cfg, i), col = Math.floor(i / 6), k = i % 6, w = col === 11 ? 42 : 44;
      svg += `<rect class="st${info.cls === 'b' ? ' b' : ''}${occ.has(i) ? ' o' : ''}${info.blocked ? ' x' : ''}" x="${XS[col]}" y="${YS[k]}" width="${w}" height="30" rx="7"/>`;
    }
    $('#seats').innerHTML = svg;
    $('#zone').innerHTML = S.cfg === 2 ? `<rect class="zone" x="436" y="146" width="${XS[BIZ_ROWS - 1] + 44 + 14 - 436}" height="258" rx="10"/><path class="cur" d="M${XS[BIZ_ROWS - 1] + 44 + 20} 148V402"/>` : '';
    $('#sm-svg').setAttribute('aria-label', `Seat map, ${S.cfg} class: ${S.pax} of ${cap} seats occupied`);
    $$('[data-cfg]').forEach(b => b.setAttribute('aria-checked', +b.dataset.cfg === S.cfg));
    $('#pax-n').textContent = S.pax; $('#pax-cap').textContent = cap;
    $('#pax-src').textContent = S.pax === plan.pax ? 'From plan' : 'Adjusted';
    $('#lf').textContent = Math.round(S.pax / cap * 100); $('#free').textContent = cap - S.pax; $('#plan-pax').textContent = plan.pax;
    const cnt = (cls) => [...occ].filter(i => seatInfo(S.cfg, i).cls === cls).length, capc = cls => [...Array(NSEAT).keys()].filter(i => !seatInfo(S.cfg, i).blocked && seatInfo(S.cfg, i).cls === cls).length;
    const row = (label, n, c, b) => `<div class="crow"><div class="cn"><span>${label}</span><b>${n}<small>/ ${c}</small></b></div><div class="cbar"><i class="${b ? 'b' : ''}" style="width:${c ? n / c * 100 : 0}%"></i></div></div>`;
    $('#cls').innerHTML = S.cfg === 1 ? row('All seats', S.pax, cap, false) : row('Business · 2-2', cnt('b'), capc('b'), true) + row('Economy · 3-3', cnt('e'), capc('e'), false);
    $('#lgd').innerHTML = `<span><i></i>Free</span><span><i class="o"></i>Occupied</span>` + (S.cfg === 2 ? `<span><i class="b"></i>Business</span>` : '') + `<span><i class="ex"></i>Doors and exits</span>`;
    setK('pax', `${S.pax}<small>›</small>`, anim);
  }
  document.addEventListener('click', e => {
    const c = e.target.closest('[data-cfg]'); if (c) { S.cfg = +c.dataset.cfg; renderCabin(); return; }
    const p = e.target.closest('[data-pax]'); if (!p) return;
    const v = p.dataset.pax, cap = capOf(S.cfg);
    if (v === 'plan') S.pax = plan.pax; else if (v === 'half') S.pax = Math.round(cap / 2); else if (v === 'full') S.pax = cap; else S.pax += +v;
    S.pax = Math.max(0, Math.min(cap, S.pax)); renderCabin();
  });

  /* ---------- checklists ---------- */
  const L = [
    { name: 'Cockpit preparation', items: [['Batteries', 'On'], ['External power', 'On'], ['ADIRS', 'Nav'], ['Parking brake', 'On'], ['Fuel quantity', '{fuel}'], ['Cockpit preparation', 'Completed']] },
    { name: 'Before start', items: [['Cockpit preparation', 'Completed'], ['Signs', 'On / Auto'], ['ADIRS', 'Nav'], ['Fuel quantity', '{fuel}'], ['Take-off data', 'Set'], ['Baro reference', '{qnh}'], ['Windows and doors', 'Closed'], ['Beacon', 'On'], ['Thrust levers', 'Idle'], ['Parking brake', 'As required']] },
    { name: 'Before take-off', items: [['Flight controls', 'Checked'], ['Flight instruments', 'Checked'], ['Briefing', 'Confirmed'], ['Flap setting', 'Confirmed'], ['V speeds', 'Set'], ['Transponder', 'On']] }
  ];
  L.forEach(l => l.done = l.items.map(() => false));
  let cur = 1;
  /* Auto-fill: which items the cockpit can answer. A rule returns true or false for the live switch positions; items without a rule stay manual.
     The variable names are the cockpit's own (the same ones the Godot start-up guide reads). A rule answers only while the sim link is up. */
  const AF = { on: store.get('efb-autofill') !== '0', auto: L.map(l => l.items.map(() => false)), hold: L.map(l => l.items.map(() => null)) };
  const sv = n => { const x = SimVar.GetSimVarValue(n, 'number'); return Number.isFinite(+x) ? +x : null; };
  const allOf = (names, f) => names.every(n => { const x = sv(n); return x !== null && f(x); });
  const IR = [1, 2, 3].map(i => `L:A32NX_OVHD_ADIRS_IR_${i}_MODE_SELECTOR_KNOB`);
  const adirs = () => allOf(IR, x => x === 1);
  const doneAllBut = (li, skip) => L[li].done.every((d, i) => d || i === skip);
  const RULE = {
    '0:0': () => allOf(['L:A32NX_OVHD_ELEC_BAT_1_PB_IS_AUTO', 'L:A32NX_OVHD_ELEC_BAT_2_PB_IS_AUTO'], x => x >= .5),
    '0:1': () => allOf(['L:A32NX_OVHD_ELEC_EXT_PWR_PB_IS_ON'], x => x >= .5),
    '0:2': adirs,
    '0:3': () => allOf(['L:A32NX_PARK_BRAKE_LEVER_POS'], x => x >= .5),
    '0:5': () => doneAllBut(0, 5),
    '1:0': () => L[0].done.every(Boolean),
    '1:1': () => allOf(['CABIN SEATBELTS ALERT SWITCH'], x => x >= .5),
    '1:2': adirs,
    '1:7': () => allOf(['LIGHT BEACON'], x => x >= .5),
    '1:8': () => allOf(['L:A32NX_AUTOTHRUST_TLA:1', 'L:A32NX_AUTOTHRUST_TLA:2'], x => x > -1 && x < 1.5),
    '2:5': () => allOf(['TRANSPONDER STATE:1'], x => x >= 3)
  };
  const linked = () => COM.a !== null;
  function afStatus() {
    const s = !AF.on ? 'off' : linked() ? 'live' : 'wait';
    $('#af').dataset.s = s; $('#af-t').setAttribute('aria-checked', AF.on);
    $('#af-s').textContent = s === 'live' ? 'Following the switches in the cockpit' : s === 'wait' ? 'Waiting for the sim. Tick items yourself for now' : 'Off. Tick items yourself';
  }
  function afPoll() {
    afStatus();
    if (!AF.on || !linked()) return;
    let changed = false;
    for (let pass = 0; pass < 2; pass++) /* a second pass lets "Cockpit preparation" follow the items it depends on */
      L.forEach((l, li) => l.items.forEach((_, i) => {
        const f = RULE[li + ':' + i]; if (!f) return;
        const now = f(), h = AF.hold[li][i];
        if (h !== null && h !== now) AF.hold[li][i] = null;           /* the switch moved since the person's own tap: the cockpit speaks again */
        if (AF.hold[li][i] !== null) return;
        if (now && !l.done[i]) { l.done[i] = true; AF.auto[li][i] = true; changed = true; }
        else if (!now && l.done[i] && AF.auto[li][i]) { l.done[i] = false; AF.auto[li][i] = false; changed = true; }
      }));
    if (changed) renderCL();
  }
  $('#af-t').addEventListener('click', () => { AF.on = !AF.on; store.set('efb-autofill', AF.on ? '1' : '0'); afPoll(); renderCL(); });

  const resp = s => s.replace('{fuel}', fmt(block(plan)) + ' kg').replace('{qnh}', plan.dep.qnh == null ? 'not given' : plan.dep.qnh + ' hPa');
  const doneCount = l => l.done.filter(Boolean).length;
  const check = '<svg viewBox="0 0 16 16"><path d="M3 8.5l3.2 3.2L13 4.5"/></svg>';
  function renderCL() {
    $('#lists').innerHTML = L.map((l, i) => `<button class="li" aria-selected="${i === cur}" data-i="${i}"><span class="nm"><span>${l.name}</span><span class="num">${doneCount(l)}/${l.items.length}</span></span><span class="pg"><i style="width:${doneCount(l) / l.items.length * 100}%"></i></span></button>`).join('');
    const l = L[cur], next = l.done.indexOf(false), all = next === -1;
    $('#items').innerHTML = `<div class="top"><h2>${l.name}</h2><button class="btn quiet sm" id="reset">Reset</button></div>
      <ol>${l.items.map((it, i) => `<li><button class="it" data-i="${i}" data-d="${l.done[i]}" data-cur="${i === next}" data-a="${AF.on && AF.auto[cur][i] && l.done[i]}"><span class="bx">${check}</span><span class="nm"><span>${it[0]}</span>${RULE[cur + ':' + i] && AF.on ? `<em class="src">${AF.auto[cur][i] ? 'From cockpit' : 'Auto'}</em>` : ''}</span><span class="rs num">${resp(it[1])}</span></button></li>`).join('')}</ol>
      <div class="fin ${all ? 'on' : ''}"><span>${l.name} complete</span>${cur < L.length - 1 ? '<button class="btn primary sm" id="nx">Next checklist</button>' : ''}</div>`;
    $('#cl-sum').textContent = `Checklists · ${L.filter(x => doneCount(x) === x.items.length).length} of ${L.length} complete`;
    $$('#lists .li').forEach(b => b.onclick = () => { cur = +b.dataset.i; renderCL(); });
    $$('#items .it').forEach(b => b.onclick = () => { const i = +b.dataset.i; l.done[i] = !l.done[i]; AF.auto[cur][i] = false; const f = RULE[cur + ':' + i]; AF.hold[cur][i] = f && AF.on && linked() ? f() : null; renderCL(); });
    $('#reset').onclick = () => { l.done = l.items.map(() => false); AF.auto[cur] = l.items.map(() => false); AF.hold[cur] = l.items.map((_, i) => { const f = RULE[cur + ':' + i]; return f && AF.on && linked() ? f() : null; }); renderCL(); };
    const nx = $('#nx'); if (nx) nx.onclick = () => { cur++; renderCL(); };
  }
  renderPlan(PLANS.A, false); renderCabin(); renderCL(); afPoll(); setInterval(afPoll, 400);

  /* ---------- prototype controls ---------- */
  $('#steps').addEventListener('click', e => {
    const j = e.target.closest('[data-j]')?.dataset.j; if (!j) return;
    if (j === 'forget') { store.set('efb-simbrief-id', null); store.set('efb-name', null); S.id = null; S.name = null; S.plan = false; S.booted = false; S.fail = false; resetFields(); go('off'); return; }
    S.fail = false;
    if (j === 'off') return go('off');
    if (j === 'boot') return go('boot');
    if (j === 'id') { S.booted = true; resetFields(); return go('id'); }
    if (j === 'import') { S.booted = true; S.demo = true; return go('import'); }
    if (j === 'welcome') { S.booted = true; S.plan = true; return go('welcome'); }
    if (j === 'error') { S.booted = true; S.fail = true; if (!S.id) S.id = '123456'; return go('import'); }
    S.booted = true; S.plan = true;
    if (j === 'cockpit') { mockSim.cockpit(); return; }
    if (j === 'cockreset') { mockSim.cockreset(); return; }
    if (j === 'simtune') { mockSim.tune(); if (S.screen !== 'app') { go('app'); tab('overview'); } return openCC(); }
    if (j === 'simlink') { mockSim.toggle(); if (S.screen !== 'app') { go('app'); tab('overview'); } return openCC(); }
    if (j === 'cc') { if (S.screen !== 'app') go('app'); tab('overview'); return openCC(); }
    if (j === 'referr') { S.failNext = true; if (S.screen !== 'app') go('app'); tab('overview'); return refreshPlan(); }
    go('app'); tab(j);
  });
  window.__efb = { SB, S, PLANS, plan: () => plan }; /* prototype test handle */
  go('off');
})();
