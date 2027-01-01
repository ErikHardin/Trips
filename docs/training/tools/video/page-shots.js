// Phone screenshots for the training page (/training/img), as a user who plans trips.
const path = require('path');
const { launch } = require('../lib');
const { ME, seed } = require('./alex');
const OUT = path.resolve(__dirname, '../../../../training/img');
const only = process.argv[2];

(async () => {
  const opts = { user: ME, seed: seed(), h: 740, scale: 1.4 };
  const { browser, page } = await launch(opts);
  const wait = ms => page.waitForTimeout(ms);
  const js = async (fn, arg, ms = 700) => { await page.evaluate(fn, arg); await wait(ms); };
  const shot = async name => { if (!only || only === name) { await page.screenshot({ path: `${OUT}/${name}.jpg`, type: 'jpeg', quality: 84 }); console.log(name); } };
  const top = (sel, off = 8) => js(([sel, off]) => { const sc = document.querySelector('.screen.active .scroll-content'); sc.scrollTop = sel ? document.querySelector(sel).getBoundingClientRect().top - sc.getBoundingClientRect().top + sc.scrollTop - off : 0; }, [sel, off], 300);
  const sheet = async (name, fn) => { await page.evaluate(() => { window.__kids = new Set(document.body.children); }); await js(fn); await shot(name); await js(() => [...document.body.children].forEach(e => { if (!window.__kids.has(e) && e.tagName !== 'SCRIPT') e.remove(); }), null, 100); };
  const tab = (name, trip) => js(([name, trip]) => { if (trip) { goHome(); openTrip(trip, 'itinerary'); } switchTripTab(name, document.querySelector(`#regularTabNav .tab-btn[onclick*="'${name}'"]`)); }, [name, trip], 1300);

  await js(() => goHome()); await shot('home');
  await sheet('account', () => openAccountSheet());
  await tab('itinerary', 'portugal'); await top(); await shot('itinerary');
  await js(() => document.getElementById('dc-d01').classList.add('open')); await top('#dc-d01'); await shot('day');
  await sheet('activity', () => openActivityDetail('d01', 2));
  await sheet('maps', () => openMapsChoice('Belcanto, Lisbon', 'd01', 'a2', 2));
  await js(() => openNotes('d01', 'a2', 'Dinner at Belcanto'), null, 900); await shot('memories');
  await js(() => showScreen('screen-trip'));
  await js(() => openQuickActivityEditor('d01')); await shot('edit'); await js(() => closeQuickActivityModalDirect());
  await tab('wishlist'); await shot('wishlist');
  await tab('changes'); await shot('changes');
  await tab('logistics'); await js(() => toggleLogiSection('bookings')); await shot('bookings');
  await tab('logistics', 'japan'); await js(() => { toggleLogiSection('immigration'); imCard('japan', 'jp'); }); await top('[data-logi-sec="immigration"]'); await shot('immigration');
  await js(() => { toggleLogiSection('immigration'); toggleLogiSection('recommendations'); }); await top('[data-logi-sec="recommendations"]'); await shot('recommendations');
  const settings = async (id, name, before) => { await js(id => { goHome(); showScreen('screen-admin'); toggleAdminSection(id); }, id); if (before) await js(before); await top(`#${id}Header`); await shot(name); await js(id => toggleAdminSection(id), id, 100); };
  await settings('addTripSection', 'create', () => { newTripName.value = 'Italy Spring 2027'; newTripEmoji.value = '🇮🇹'; newTripStart.value = '2027-05-10'; newTripEnd.value = '2027-05-20'; newTripEnd.dispatchEvent(new Event('change', { bubbles: true })); });
  await settings('bookingInbox', 'inbox');
  await settings('aiSection', 'assistant', () => { aiTripSelect.value = 'portugal'; aiTripSelect.dispatchEvent(new Event('change')); aiInput.value = 'Add dinner at Cantinho do Avillez at 8pm on Sep 30'; });
  await settings('notifySection', 'notifications');
  await js(() => { setThemePreference('dark'); }); await tab('itinerary', 'portugal'); await top(); await shot('dark');
  await browser.close();

  { const { browser, page } = await launch({ ...opts, seed: seed(), user: null, url: 'http://127.0.0.1:8901/index.html?trip=portugal' });
    await page.waitForTimeout(1500);
    await page.evaluate(() => switchShareTab('highlights', document.querySelector('#shareTabNav .tab-btn:nth-child(2)'))); await page.waitForTimeout(1000);
    if (!only || only === 'shared') await page.screenshot({ path: `${OUT}/shared.jpg`, type: 'jpeg', quality: 84 }); await browser.close(); }

})().catch(e => { console.error(e); process.exit(1); });
