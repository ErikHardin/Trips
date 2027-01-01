// Narration, one clip per beat, saved in OUT/audio. Clips already made are kept, so after
// editing script.js only the changed lines are spoken again.
//   node speak.js OUT          Erik's own voice, made by the Hardin Games Worker (ElevenLabs credits)
// The Worker only answers the Hardin Games site, so this opens that site and asks from there.
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const { chromium } = require('playwright-core');
const scenes = require('./script');
const OUT = path.resolve(process.argv[2] || 'out'), DIR = path.join(OUT, 'audio');
const SITE = process.env.GAMES_SITE || 'https://ech-technicalsolutions.com/games/';
const VOICE = process.env.VOICE_WORKER || 'https://games.erikchardin.workers.dev';
const id = text => crypto.createHash('md5').update(text).digest('hex').slice(0, 12);
module.exports = { id };

if (require.main === module) (async () => {
  fs.mkdirSync(DIR, { recursive: true });
  const todo = scenes.flatMap(s => s.beats.map(b => b[0])).filter(t => !fs.existsSync(path.join(DIR, id(t) + '.mp3')));
  console.log(todo.length, 'lines to speak,', todo.join('').length, 'characters');
  if (!todo.length) return;
  const browser = await chromium.launch({ executablePath: process.env.CHROME_PATH || '/opt/pw-browsers/chromium' });
  const page = await browser.newPage();
  await page.goto(SITE, { waitUntil: 'domcontentloaded' });
  for (const text of todo) {
    const r = await page.evaluate(async ([url, text]) => {
      const r = await fetch(url + '/tts', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ text, take: 1, steady: true }) });
      if (!r.ok) return { error: r.status + ' ' + (await r.text()).slice(0, 300) };
      const b = new Uint8Array(await r.arrayBuffer()); let s = ''; for (const x of b) s += String.fromCharCode(x); return { b64: btoa(s) };
    }, [VOICE, text]);
    if (r.error) { console.error('Stopped: ' + r.error); process.exitCode = 1; break; }
    fs.writeFileSync(path.join(DIR, id(text) + '.mp3'), Buffer.from(r.b64, 'base64'));
    console.log('ok', text.slice(0, 60));
  }
  await browser.close();
})();
