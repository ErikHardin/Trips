// Records the pictures for the training video: drives the real app, on made-up trips and
// a fake database (see ../lib.js), inside the stage page. Frames go to OUT/frames, and
// OUT/timeline.json says how long each one lasts. Sessions record side by side.
const fs = require('fs'), path = require('path');
const { launch, finishSeed } = require('../lib');
const scenes = require('./script');
const OUT = path.resolve(process.argv[2] || 'out'), only = process.argv[3];
const FR = path.join(OUT, 'frames');
const ME = { email: 'alex@example.com', displayName: 'Alex', uid: 'u3' };

function seed() {
  delete require.cache[require.resolve('../seed')];
  const s = require('../seed')('erik@example.com');
  const J = s.trips.japan, L = J.logistics;
  // The narrator's view is a planner's: Alex owns both trips, and travels with Sam
  J.ownerId = s.trips.portugal.ownerId = ME.email;
  s.passports.users = { 'alex@example,com': { p1: { name: 'Alex', country: 'US', expiry: '2031-06-14', createdAt: 1 }, p2: { name: 'Sam', country: 'US', expiry: '2029-02-20', createdAt: 2 } } };
  L.immigration.travelers = [{ name: 'Alex', country: 'US' }, { name: 'Sam', country: 'US' }];
  L.immigration.countries[0].items[0].travelers = ['Alex', 'Sam'];
  L.immigrationChecks = { jp_vjw_alex: true };
  s.trips.portugal.logistics.packingList[0].person = 'Alex'; s.trips.portugal.logistics.packingList[1].person = 'Sam';
  s.access['alex@example,com'].trips = { portugal: true, japan: true };
  return s;
}

async function record(session) {
  const mine = scenes.map((s, i) => [s, i]).filter(([s]) => s.session === session);
  const { browser, page } = await launch({ user: session === 'login' ? null : ME, seed: seed(), url: 'http://127.0.0.1:8901/docs/training/tools/video/stage.html', w: 1920, h: 1080, scale: 1 });
  await page.waitForTimeout(1500);
  const app = page.frames().find(f => f.url().endsWith('/index.html'));
  await finishSeed(app).catch(() => {});
  if (session !== 'login') { await app.evaluate(() => goHome()); await page.waitForTimeout(600); }
  if (session === 'ready' || session === 'tabs') { await app.evaluate(() => openTrip('portugal', 'itinerary')); await page.waitForTimeout(1500); }
  await page.evaluate(() => document.fonts.ready);
  const result = {}; let n = 0, last = null, out = null;
  const snap = async (frames = 1) => {
    const f = `${session}-${String(n++).padStart(5, '0')}.jpg`, buf = await page.evaluate(() => syncBar()).then(() => page.screenshot({ type: 'jpeg', quality: 94 }));
    if (last && buf.equals(last.buf)) { out.push({ f: last.f, n: frames }); return; }
    fs.writeFileSync(path.join(FR, f), buf); last = { f, buf }; out.push({ f, n: frames });
  };
  const stage = (fn, a) => page.evaluate(fn, a);
  const ease = t => t < .5 ? 2 * t * t : 1 - (2 - 2 * t) ** 2 / 2;
  // 'css' or '=visible text' ('@last' takes the last match)
  const find = sel => app.evaluateHandle(sel => {
    const seen = e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; };
    if (sel[0] !== '=') return [...document.querySelectorAll(sel)].find(seen) || null;
    const lastOne = sel.endsWith('@last'), text = sel.slice(1).replace('@last', '');
    const hits = [...document.querySelectorAll('button,a,summary,div,span')].filter(e => seen(e) && e.textContent.trim().includes(text) && ![...e.children].some(c => c.textContent.includes(text)));
    const exact = hits.filter(e => e.textContent.trim() === text), list = exact.length ? exact : hits;
    return list[lastOne ? list.length - 1 : 0] || null;
  }, sel);
  let pos = [228, 700];
  const p = {
    hold: async (w = 1) => { await snap(0); out.at(-1).h = w; },
    settle: async k => { for (let i = 0; i < k; i++) await snap(); },
    js: async (fn, k = 8) => { await app.evaluate(fn); await p.settle(k); },
    point: async () => { await stage(() => { const li = [...document.querySelectorAll('#points li')].find(l => !l.dataset.on); if (li) li.dataset.on = 1; }); for (let i = 1; i <= 8; i++) { await stage(o => { const li = [...document.querySelectorAll('#points li[data-on]')].at(-1); li.style.opacity = o; li.style.transform = `translateY(${(1 - o) * 14}px)`; }, ease(i / 8)); await snap(); } },
    scroll: async (sel, off) => {
      const h = await find(sel); if (!h.asElement()) throw new Error('nothing to scroll to: ' + sel);
      const [from, to] = await h.evaluate((e, off) => { const s = e.closest('.scroll-content'); window.__sc = s; const t = e.getBoundingClientRect().top - s.getBoundingClientRect().top + s.scrollTop - off; return [s.scrollTop, Math.max(0, Math.min(t, s.scrollHeight - s.clientHeight))]; }, off);
      const k = Math.abs(to - from) < 2 ? 0 : 20;
      for (let i = 1; i <= k; i++) { await app.evaluate(y => { window.__sc.scrollTop = y; }, from + (to - from) * ease(i / k)); await snap(); }
    },
    tap: async (sel, { press = true, settle = 10 } = {}) => {
      const h = await find(sel); if (!h.asElement()) throw new Error('nothing to tap: ' + sel);
      const r = await h.evaluate(e => { const sc = e.closest('.scroll-content'); let b = e.getBoundingClientRect(); if (b.bottom > innerHeight - 20 || b.top < 60) { if (sc || b.bottom > innerHeight) e.scrollIntoView({ block: 'center' }); b = e.getBoundingClientRect(); } return [b.left + Math.min(b.width / 2, 200), b.top + Math.min(b.height / 2, 60)]; });
      const to = [r[0] * 1.16923, 46 + r[1] * 1.16923];
      const draw = (x, y, o, s) => stage(([x, y, o, s]) => { const t = document.getElementById('tap'); t.style.left = x + 'px'; t.style.top = y + 'px'; t.style.opacity = o; t.style.transform = `scale(${s})`; }, [x, y, o, s]);
      for (let i = 1; i <= 12; i++) { const e = ease(i / 12); await draw(pos[0] + (to[0] - pos[0]) * e, pos[1] + (to[1] - pos[1]) * e, Math.min(1, i / 4), 1); await snap(); }
      for (const s of [.9, .75, .7, .8, .95]) { await draw(...to, 1, s); await snap(); }
      if (press) await h.evaluate(e => e.click());
      pos = to;
      for (const o of [.7, .4, 0]) { await draw(...to, o, 1.2 - o * .2); await snap(press ? 1 : 2); }
      if (press) await p.settle(settle);
    },
    type: async (sel, text) => {
      for (let i = 2; i < text.length + 2; i += 2) { await app.evaluate(([s, v]) => { const e = document.querySelector(s); e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); }, [sel, text.slice(0, i)]); await snap(2); }
    },
  };
  for (const [s, i] of mine) {
    if (only && !s.beats.some(b => b[0].includes(only)) && session !== only) continue;
    await stage(([s, i, total]) => {
      const c = document.getElementById('card'); c.style.display = s.card ? 'flex' : 'none';
      if (s.card) { cardTitle.innerHTML = s.card[0]; cardText.textContent = s.card[1]; }
      else { title.textContent = s.title; points.innerHTML = s.points.map(t => `<li style="opacity:0">${t}</li>`).join(''); }
      bar.style.width = (i + 1) / total * 100 + '%';
    }, [{ card: s.card, title: s.title, points: s.points }, i, scenes.length]);
    for (const [b, [, act]] of s.beats.entries()) {
      out = [];
      await snap(6);
      try { if (act) await act(p); } catch (e) { throw new Error(`${s.title || s.card[0]}, beat ${b + 1}: ${e.message}`); }
      await p.hold();
      result[i + '.' + b] = out;
    }
  }
  await browser.close();
  return result;
}

(async () => {
  fs.mkdirSync(FR, { recursive: true });
  const file = path.join(OUT, 'timeline.json');
  const sessions = [...new Set(scenes.map(s => s.session))].filter(s => !only || s === only);
  const done = await Promise.allSettled(sessions.map(record));
  const all = only && fs.existsSync(file) ? JSON.parse(fs.readFileSync(file)) : {};
  done.forEach((d, i) => { if (d.status === 'fulfilled') Object.assign(all, d.value); else { console.error(sessions[i] + ' FAILED: ' + d.reason.message); process.exitCode = 1; } });
  fs.writeFileSync(file, JSON.stringify(all));
  console.log('recorded', Object.keys(all).length, 'beats');
})();
