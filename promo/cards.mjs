// Records each title card (cards/card.html) to out/clips/<scene>.webm.
// The card runs for (narration length + PAD) seconds. out/clips/<scene>.json stores
// where the real content starts, because Playwright's video begins before the page is ready.
import { chromium } from 'playwright';
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
const PAD = 1.2;
const only = process.argv.slice(2);
const script = JSON.parse(readFileSync('script.json', 'utf8'));
const dur = (id) => +execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', `out/vo/${id}.mp3`]).toString();
mkdirSync('out/clips', { recursive: true });
const browser = await chromium.launch();
for (const s of script.scenes.filter((s) => s.type === 'card' && (!only.length || only.includes(s.id)))) {
  const d = dur(s.id) + PAD;
  const ctx = await browser.newContext({ viewport: { width: 1920, height: 1080 }, recordVideo: { dir: 'out/tmp', size: { width: 1920, height: 1080 } } });
  const page = await ctx.newPage();
  const t0 = Date.now();
  await page.goto(pathToFileURL(path.resolve('cards/card.html')).href + `?card=${s.card}&d=${d}`);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(400);
  const start = (Date.now() - t0) / 1000;
  await page.evaluate(() => window.start());
  await page.waitForTimeout(d * 1000 + 300);
  await ctx.close();
  renameSync(await page.video().path(), `out/clips/${s.id}.webm`);
  writeFileSync(`out/clips/${s.id}.json`, JSON.stringify({ start, duration: d }));
  console.log(`${s.id}: ${d.toFixed(1)}s (content starts at ${start.toFixed(2)}s)`);
}
await browser.close();
