// Launches the app against an in-memory fake of Firebase so screenshots never touch
// the production database. Only static assets (Leaflet, fonts, map tiles, weather) are
// allowed out; everything else (Firebase, the AI worker, ntfy, geocoders) is blocked.
// External assets are fetched via curl so they go through the system CA store.
const { chromium } = require('playwright-core');
const fs = require('fs'), path = require('path');
const FAKE = fs.readFileSync(path.join(__dirname, 'fakefb.js'), 'utf8');
const ALLOW = /^https?:\/\/(127\.0\.0\.1|fonts\.googleapis\.com|fonts\.gstatic\.com|unpkg\.com|[a-d]\.basemaps\.cartocdn\.com|api\.open-meteo\.com|archive-api\.open-meteo\.com)(\/|:|$)/;
const NOW = '2026-09-28T12:10:00+01:00'; // day 5 of the sample Portugal trip
const blocked = new Set();
const { execFile } = require('child_process');
// Leaflet comes from the npm package, so the map code runs without unpkg.com
const LEAFLET = /^https:\/\/unpkg\.com\/leaflet@[\d.]+\/dist\/([\w./-]+)$/;
function leafletFile(u) {
  const m = LEAFLET.exec(u); if (!m) return null;
  try { return path.join(path.dirname(require.resolve('leaflet/package.json')), 'dist', m[1]); } catch (e) { return null; }
}
// Sample weather for the made-up trips: the same pleasant days on every run
function sampleWeather(u) {
  const q = new URL(u).searchParams, one = lat => {
    const a = q.get('start_date') || new Date().toISOString().slice(0, 10);
    const b = q.get('end_date') || new Date(Date.parse(a) + 15 * 864e5).toISOString().slice(0, 10);
    const time = []; for (let t = Date.parse(a); t <= Date.parse(b) && time.length < 400; t += 864e5) time.push(new Date(t).toISOString().slice(0, 10));
    const f = q.get('temperature_unit') === 'fahrenheit', daily = { time };
    for (const k of (q.get('daily') || '').split(',').filter(Boolean)) daily[k] = time.map((d, i) => {
      const hi = 73 + (Number(d.slice(8)) * 3) % 8, lo = hi - 14, c = x => f ? x : Math.round((x - 32) / 1.8);
      return /max/.test(k) && /temp/.test(k) ? c(hi) : /min/.test(k) && /temp/.test(k) ? c(lo) : /mean/.test(k) ? c(hi - 7) : /code/.test(k) ? [0, 1, 2, 1, 3][i % 5] : /sunrise/.test(k) ? d + 'T07:25' : /sunset/.test(k) ? d + 'T19:21' : /prob/.test(k) ? 5 : 0;
    });
    return { latitude: lat, longitude: 0, timezone: 'Europe/Lisbon', utc_offset_seconds: 3600, daily };
  };
  const lats = (q.get('latitude') || '0').split(',').map(Number);
  return JSON.stringify(lats.length > 1 ? lats.map(one) : one(lats[0]));
}
const crypto = require('crypto');
const CACHE = process.env.SHOOT_CACHE || path.join(require('os').tmpdir(), 'trips-shoot-cache');
fs.mkdirSync(CACHE, { recursive: true });
const inflight = new Map();
function curl(u) { if (!inflight.has(u)) inflight.set(u, curl0(u).finally(() => inflight.delete(u))); return inflight.get(u); }
function curl0(u) {
  const f = path.join(CACHE, crypto.createHash('md5').update(u).digest('hex'));
  if (fs.existsSync(f + '.json')) return Promise.resolve({ body: fs.readFileSync(f + '.body'), meta: JSON.parse(fs.readFileSync(f + '.json')) });
  return new Promise(res => execFile('curl', ['-sSL', '--max-time', '20', '-A', 'Mozilla/5.0 TripsTrainingGuide', '-o', f + '.tmp', '-w', '%{http_code} %{content_type}', u], (err, out) => {
    const [code, ...ct] = String(out).split(' ');
    const meta = { status: Number(code) || 502, contentType: ct.join(' ') || 'application/octet-stream' };
    const body = fs.existsSync(f + '.tmp') ? fs.readFileSync(f + '.tmp') : Buffer.alloc(0);
    if (!err && meta.status === 200) { fs.renameSync(f + '.tmp', f + '.body'); fs.writeFileSync(f + '.json', JSON.stringify(meta)); } else try { fs.unlinkSync(f + '.tmp'); } catch (e) {}
    res({ body, meta });
  }));
}
// Answers the app expects from its Worker, for the made-up trips. Anything else stays blocked.
const ZONES = { DEN: 'America/Denver', LIS: 'Europe/Lisbon', EWR: 'America/New_York', HND: 'Asia/Tokyo', KIX: 'Asia/Tokyo' };
function sampleService(u, req) {
  if (u.startsWith('https://open.er-api.com/')) return { rates: { EUR: 0.86, JPY: 150, USD: 1 } };
  if (!u.startsWith('https://hardin-trips-ai.')) return null;
  const p = new URL(u).pathname;
  if (p === '/trip-guests/list') return { guests: [{ name: 'Grandma', email: 'grandma@example.com', emailKey: 'grandma@example,com', role: 'guest' }] };
  if (p === '/airport-tz') { const codes = (req.postDataJSON() || {}).codes || []; return { zones: Object.fromEntries(codes.filter(c => ZONES[c]).map(c => [c, ZONES[c]])) }; }
  return null;
}
// Logistics lookups carry a fingerprint of the itinerary, so work it out in the app itself
const finishSeed = w => w.evaluate(() => {
  const t = allTrips.japan, root = window.__fake.root.trips.japan; if (!t || !root || !root.logistics) return;
  const sig = _imSig(_imStays(t)), d = root.sampleDetails, L = root.logistics, s = d && L.recommendations.stops[d.stop];
  L.immigration.sig = L.recommendations.sig = sig;
  if (d) L.recommendationDetails = { [_recId(s, s.todo[d.item])]: d };
  delete root.sampleDetails;
});
async function launch({ user, seed, url = 'http://127.0.0.1:8901/index.html', w = 390, h = 844, now, dark, scale = 2 }) {
  const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/opt/pw-browsers/chromium' });
  const ctx = await browser.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: scale, timezoneId: 'Europe/Lisbon', locale: 'en-US', serviceWorkers: 'block', colorScheme: dark ? 'dark' : 'light' });
  await ctx.route('**/*', route => {
    const u = route.request().url();
    if (u.startsWith('https://www.gstatic.com/firebasejs/')) return route.fulfill({ status: 200, contentType: 'text/javascript', body: FAKE });
    if (u.startsWith('http://127.0.0.1') || u.startsWith('data:')) return route.continue();
    const lf = leafletFile(u);
    if (lf) return route.fulfill({ path: lf, headers: { 'access-control-allow-origin': '*' } });
    if (/^https:\/\/(archive-)?api\.open-meteo\.com\//.test(u)) return route.fulfill({ status: 200, contentType: 'application/json', body: sampleWeather(u), headers: { 'access-control-allow-origin': '*' } });
    const svc = sampleService(u, route.request());
    if (svc) return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(svc), headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' } });
    if (ALLOW.test(u) && route.request().method() === 'GET') return curl(u).then(({ body, meta }) => route.fulfill({ status: meta.status, contentType: meta.contentType, body, headers: { 'access-control-allow-origin': '*' } }));
    blocked.add(new URL(u).host);
    return route.abort();
  });
  // Start the clock on the sample trip's dates, so it's always in progress. Time still runs.
  await ctx.clock.install({ time: new Date(now || NOW) });
  await ctx.addInitScript(({ user, seed }) => {
    window.__fakeUser = user;
    window.__fake = { root: seed, listeners: [], keyN: 0 };
  }, { user, seed });
  const page = await ctx.newPage();
  page.on('pageerror', e => console.log('PAGEERR', e.message));
  await page.goto(url);
  await page.waitForTimeout(2500);
  await finishSeed(page).catch(() => {}); // signed-out screens have no trips
  return { browser, ctx, page, blocked };
}
module.exports = { launch, finishSeed, blocked, curl, ALLOW };
