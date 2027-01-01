// Puts the recorded frames and the narration together: OUT/Hardin-Trips-Training.mp4 and .vtt.
//   node build.js OUT [audio folder]
const fs = require('fs'), path = require('path');
const { execFileSync } = require('child_process');
const scenes = require('./script'), { id } = require('./speak');
const OUT = path.resolve(process.argv[2] || 'out'), AUD = path.resolve(process.argv[3] || path.join(OUT, 'audio'));
const FPS = 25, GAP = 0.45, END = 0.5, RATE = 44100; // pause after each line, and extra at the end of a scene
const timeline = JSON.parse(fs.readFileSync(path.join(OUT, 'timeline.json')));
const ff = a => execFileSync('ffmpeg', ['-v', 'error', '-y', ...a], { maxBuffer: 1 << 28 });
const stamp = t => new Date(t * 1000).toISOString().slice(11, 23);
// Wraps captions to short lines, splitting long lines into timed parts
const parts = t => { const o = []; for (const s of t.match(/[^.!?,]+[.!?,]+|[^.!?,]+$/g)) { if (o.length && (o.at(-1) + s).length <= 84) o[o.length - 1] += s; else o.push(s.trim()); } return o; };

const list = [], pcm = [], chapters = []; let at = 0, vtt = 'WEBVTT\n\n', lastFile;
scenes.forEach((s, i) => {
  chapters.push([at, s.title || s.card[0].replace(/<[^>]+>/g, '')]);
  s.beats.forEach(([text], b) => {
    const key = i + '.' + b, tl = timeline[key]; if (!tl) throw new Error('Not recorded: ' + text);
    const src = ['.mp3', '.wav'].map(e => path.join(AUD, id(text) + e)).find(f => fs.existsSync(f)); if (!src) throw new Error('Not spoken: ' + text);
    const clip = ff(['-i', src, '-af', 'silenceremove=start_periods=1:start_threshold=-50dB,loudnorm=I=-16:TP=-1.5:LRA=11', '-ar', String(RATE), '-ac', '1', '-f', 's16le', '-']);
    const spoken = clip.length / 2 / RATE, lead = b ? 0 : 0.35;
    const acted = tl.reduce((n, x) => n + x.n, 0);
    const total = Math.max(acted + 8, Math.ceil((lead + spoken + GAP + (b === s.beats.length - 1 ? END : 0)) * FPS));
    const weight = tl.reduce((n, x) => n + (x.h || 0), 0); let slack = total - acted, w = weight;
    for (const x of tl) { let n = x.n; if (x.h) { const k = Math.round(slack * x.h / w); n += k; slack -= k; w -= x.h; } if (n) { list.push(`file 'frames/${x.f}'\nduration ${n / FPS}`); lastFile = x.f; } }
    const buf = Buffer.alloc(Math.round(total / FPS * RATE) * 2); clip.copy(buf, Math.round(lead * RATE) * 2); pcm.push(buf);
    let t = at + lead; for (const q of parts(text)) { const d = spoken * q.length / text.length; vtt += `${stamp(t)} --> ${stamp(t + d)}\n${q}\n\n`; t += d; }
    at += total / FPS;
  });
});
fs.writeFileSync(path.join(OUT, 'frames.txt'), list.join('\n') + `\nfile 'frames/${lastFile}'\n`);
fs.writeFileSync(path.join(OUT, 'voice.pcm'), Buffer.concat(pcm));
fs.writeFileSync(path.join(OUT, 'Hardin-Trips-Training.vtt'), vtt);
fs.writeFileSync(path.join(OUT, 'chapters.txt'), ';FFMETADATA1\ntitle=Hardin Trips training\n' + chapters.map(([t, n], i) => `[CHAPTER]\nTIMEBASE=1/1000\nSTART=${Math.round(t * 1000)}\nEND=${Math.round((chapters[i + 1]?.[0] ?? at) * 1000)}\ntitle=${n}\n`).join(''));
const o = f => path.join(OUT, f);
ff(['-f', 'concat', '-safe', '0', '-i', o('frames.txt'), '-f', 's16le', '-ar', String(RATE), '-ac', '1', '-i', o('voice.pcm'), '-i', o('Hardin-Trips-Training.vtt'), '-i', o('chapters.txt'),
  '-map', '0:v', '-map', '1:a', '-map', '2:s', '-map_metadata', '3', '-map_chapters', '3', '-vf', `fps=${FPS},format=yuv420p`, '-c:v', 'libx264', '-preset', 'veryfast', '-tune', 'animation', '-crf', '21', '-c:a', 'aac', '-b:a', '128k', '-c:s', 'mov_text', '-metadata:s:s:0', 'language=eng', '-t', String(at), '-movflags', '+faststart', o('Hardin-Trips-Training.mp4')]);
console.log(`${Math.floor(at / 60)}:${String(Math.round(at % 60)).padStart(2, '0')}`, (fs.statSync(o('Hardin-Trips-Training.mp4')).size / 1e6).toFixed(1) + ' MB');
