// Puts a finished video on the training page: /training/tour.mp4, its captions, its cover
// picture and its chapter times.   node publish.js OUT
const fs = require('fs'), path = require('path');
const { execFileSync } = require('child_process');
const OUT = path.resolve(process.argv[2] || 'out'), PAGE = path.resolve(__dirname, '../../../../training');
const mp4 = path.join(OUT, 'Hardin-Trips-Training.mp4');
const ff = a => execFileSync('ffmpeg', ['-v', 'error', '-y', ...a]);
// Captions come from the .vtt on the page, so the copy inside the file is left out
ff(['-i', mp4, '-map', '0:v', '-map', '0:a', '-map_chapters', '-1', '-c', 'copy', '-movflags', '+faststart', path.join(PAGE, 'tour.mp4')]);
fs.copyFileSync(path.join(OUT, 'Hardin-Trips-Training.vtt'), path.join(PAGE, 'training.vtt'));
const chapters = [...fs.readFileSync(path.join(OUT, 'chapters.txt'), 'utf8').matchAll(/START=(\d+)\nEND=\d+\ntitle=(.*)/g)].map(m => [m[1] / 1000, m[2]]);
chapters[0][1] = 'Welcome';
const day = chapters.find(c => c[1] === 'The itinerary');
ff(['-ss', String(day[0] + 12), '-i', mp4, '-frames:v', '1', '-vf', 'scale=1280:-1', '-q:v', '3', path.join(PAGE, 'img/poster.jpg')]);
// A new ?v= makes phones fetch the new video instead of the one they saved
const html = path.join(PAGE, 'index.html'), v = Number(/tour\.mp4\?v=(\d+)/.exec(fs.readFileSync(html, 'utf8'))[1]) + 1;
fs.writeFileSync(html, fs.readFileSync(html, 'utf8').replace(/const CHAPTERS = .*;/, `const CHAPTERS = ${JSON.stringify(chapters)};`).replace(/\.(mp4|vtt)\?v=\d+/g, `.$1?v=${v}`));
console.log(chapters.length, 'chapters, v' + v);
