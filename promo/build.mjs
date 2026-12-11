// Assembles out/promo.mp4 (1920x1080, 30fps) from script.json:
//   cards  -> out/clips/<id>.webm (from cards.mjs)
//   clips  -> out/clips/<id>.webm (from record.mjs), framed on a branded background with a caption
//   voice  -> out/vo/<id>.mp3     (from voice.mjs)
//   music  -> assets/music.mp3 if you drop one in, else assets/music.wav (from music.py)
// Also writes out/promo.srt (subtitles) and out/promo_captioned.mp4 (subtitles burned in).
import { chromium } from 'playwright';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import path from 'node:path';

const PAD = { card: 1.2, clip: 1.0 };
const FADE = 0.3;
const script = JSON.parse(readFileSync('script.json', 'utf8'));
const run = (args) => execFileSync('ffmpeg', ['-v', 'error', '-y', ...args], { stdio: 'inherit' });
const probe = (f) => +execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', f]).toString();
mkdirSync('out/seg', { recursive: true });
mkdirSync('out/frames', { recursive: true });

// 1. branded background + caption for each app clip
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
let n = 0;
for (const s of script.scenes.filter((s) => s.type === 'clip')) {
  n++;
  await page.goto(pathToFileURL(path.resolve('cards/frame.html')).href + `?caption=${encodeURIComponent(s.caption)}&n=${n}`);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: `out/frames/${s.id}.png` });
}
await browser.close();

// 2. one segment per scene, each with its own narration track
const segs = [];
let t = 0;
const srt = [];
const ts = (x) => new Date(x * 1000).toISOString().slice(11, 23).replace('.', ',');
for (const s of script.scenes) {
  const vo = `out/vo/${s.id}.mp3`, src = `out/clips/${s.id}.webm`, meta = `out/clips/${s.id}.json`;
  if (!existsSync(src)) { console.log(`!! missing ${src}, skipping scene`); continue; }
  const { start, duration: total0, cuts = [] } = JSON.parse(readFileSync(meta, 'utf8'));
  const have = total0 - cuts.reduce((a, [x, y]) => a + (y - x), 0);
  const sel = cuts.length ? `,select='${cuts.map(([x, y]) => `not(between(t,${x.toFixed(2)},${y.toFixed(2)}))`).join('*')}',setpts=N/30/TB` : '';
  const voLen = probe(vo);
  const d = +(voLen + PAD[s.type]).toFixed(2);
  const clipSpeed = s.type === 'clip' ? Math.min(Math.max(have / d, 1), 1.5) : 1; // fit long clips by speeding up to 1.5x
  const used = d * clipSpeed;
  const fit = `trim=start=${start}:duration=${total0},setpts=PTS-STARTPTS,fps=30${sel},trim=duration=${Math.min(used, have)},setpts=(PTS-STARTPTS)/${clipSpeed},tpad=stop_mode=clone:stop_duration=${d},trim=duration=${d},fps=30`;
  const fades = `fade=t=in:st=0:d=${FADE},fade=t=out:st=${d - FADE}:d=${FADE}`;
  const out = `out/seg/${s.id}.mp4`;
  const vf = s.type === 'clip'
    ? `[0:v]${fit},setpts=PTS-STARTPTS[app];[2:v][app]overlay=160:34,${fades},format=yuv420p[v]`
    : `[0:v]${fit},scale=1920:1080,${fades},format=yuv420p[v]`;
  const inputs = ['-i', src, '-i', vo];
  if (s.type === 'clip') inputs.push('-loop', '1', '-t', String(d), '-i', `out/frames/${s.id}.png`);
  run([...inputs, '-filter_complex', `${vf};[1:a]adelay=250|250,apad,atrim=duration=${d},aresample=48000[a]`,
    '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-preset', 'medium', '-crf', '18', '-r', '30', '-c:a', 'aac', '-b:a', '192k', '-ac', '2', out]);
  if (s.subtitle !== false) srt.push(`${srt.length + 1}\n${ts(t + 0.25)} --> ${ts(t + 0.25 + voLen)}\n${s.narration}\n`);
  segs.push(out);
  console.log(`${s.id.padEnd(16)} ${d.toFixed(1)}s${clipSpeed > 1 ? ` (clip sped up ${clipSpeed.toFixed(2)}x)` : ''}`);
  t += d;
}
writeFileSync('out/promo.srt', srt.join('\n'));
writeFileSync('out/seg/list.txt', segs.map((f) => `file '${path.resolve(f).replace(/\\/g, '/')}'`).join('\n'));
run(['-f', 'concat', '-safe', '0', '-i', 'out/seg/list.txt', '-c', 'copy', 'out/voice_only.mp4']);

// 3. optional background music, ducked under the narration
const total = probe('out/voice_only.mp4');
const music = ['assets/music.mp3', 'assets/music.wav'].find((f) => existsSync(f));
if (music) {
  console.log(`music: ${music}`);
  run(['-i', 'out/voice_only.mp4', '-stream_loop', '-1', '-i', music, '-filter_complex',
    `[1:a]volume=0.4,afade=t=in:d=1.5,afade=t=out:st=${total - 3}:d=3,atrim=duration=${total}[m];` +
    `[m][0:a]sidechaincompress=threshold=0.015:ratio=10:attack=25:release=450[duck];[duck][0:a]amix=inputs=2:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000[a]`,
    '-map', '0:v', '-map', '[a]', '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k', 'out/promo.mp4']);
} else {
  run(['-i', 'out/voice_only.mp4', '-c', 'copy', 'out/promo.mp4']);
  console.log('(no music found, so the video has narration only)');
}
// 4. captioned copy for social media (most people watch muted)
run(['-i', 'out/promo.mp4', '-vf', "subtitles=out/promo.srt:force_style='FontName=Roboto,FontSize=12,PrimaryColour=&H00FFFFFF,OutlineColour=&H80000000,BorderStyle=3,Outline=6,Shadow=0,MarginV=42'",
  '-c:v', 'libx264', '-crf', '19', '-preset', 'medium', '-c:a', 'copy', 'out/promo_captioned.mp4']);
console.log(`\nout/promo.mp4  ${total.toFixed(1)}s\nout/promo_captioned.mp4\nout/promo.srt`);
