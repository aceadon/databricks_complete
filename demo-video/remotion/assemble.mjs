// Builds the finished videos: copies the narration into public/, then renders FullVideo-T1, -T2 and -T3
// to ../renders/final/. Screen scenes come from the recorder (public/capture/); any scene not recorded yet
// shows a placeholder, so you can check the edit before recording.
// Usage: npm run assemble            (all three)
//        npm run assemble -- T2      (one)
//        npm run assemble -- DQ DQ-Genie   (the data quality video: Slack take, Genie UI take)
//        npm run assemble -- DQ-Genie --name DQ-Genie_v3   (save under your own name)
import {execFileSync} from 'node:child_process';
import {cpSync, existsSync, mkdirSync, readdirSync, renameSync, statSync} from 'node:fs';

mkdirSync('public/audio', {recursive: true});
if (existsSync('../audio')) {
  for (const f of readdirSync('../audio').filter((f) => f.endsWith('.mp3') || f.endsWith('.srt'))) cpSync(`../audio/${f}`, `public/audio/${f}`);
} else console.warn('No ../audio folder yet: the videos will be silent. Run narration/generate_narration.py first.');
// The data quality video's narration (python narrate.py in ../data-quality).
if (existsSync('../data-quality/audio')) {
  for (const f of readdirSync('../data-quality/audio').filter((f) => f.endsWith('.mp3') || f.endsWith('.srt'))) cpSync(`../data-quality/audio/${f}`, `public/audio/${f}`);
}

// --name X saves the render as X.mp4 (one video at a time), e.g. npm run assemble -- DQ-Genie --name DQ-Genie_v3
const argv = process.argv.slice(2);
const ni = argv.indexOf('--name');
const name = ni >= 0 ? argv[ni + 1] : null;
const ids = ni >= 0 ? argv.filter((_, i) => i !== ni && i !== ni + 1) : argv;
const videos = ids.length ? ids : ['T1', 'T2', 'T3'];
if (name && videos.length !== 1) throw new Error('--name works with one video at a time.');
mkdirSync('../renders/final', {recursive: true});
for (const v of videos) {
  const out = `../renders/final/${name ?? v}.mp4`;
  // Never overwrite an earlier render: keep it under its own time stamp, e.g. DQ-Genie_2026-11-29_1942.mp4.
  if (existsSync(out)) {
    const t = statSync(out).mtime;
    const p = (n) => String(n).padStart(2, '0');
    const kept = `../renders/final/${name ?? v}_${t.getFullYear()}-${p(t.getMonth() + 1)}-${p(t.getDate())}_${p(t.getHours())}${p(t.getMinutes())}.mp4`;
    if (!existsSync(kept)) renameSync(out, kept);
    console.log(`Kept the previous ${name ?? v}.mp4 as ${kept}`);
  }
  console.log(`Rendering ${v} -> ${out}`);
  const args = ['remotion', 'render', 'src/index.ts', `FullVideo-${v}`, out, '--codec=h264', '--crf=18', '--log=error'];
  if (process.env.BROWSER) args.push(`--browser-executable=${process.env.BROWSER}`);
  execFileSync('npx', args, {stdio: 'inherit', shell: process.platform === 'win32'});
}
console.log('Done. Watch them in ../renders/final/.');
