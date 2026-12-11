// Generates one narration MP3 per scene from script.json using edge-tts.
// Usage: node voice.mjs            (skips scenes already generated)
//        FORCE=1 node voice.mjs    (regenerate all, e.g. after editing narration)
//        VOICE=en-PH-JamesNeural FORCE=1 node voice.mjs
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
const script = JSON.parse(readFileSync('script.json', 'utf8'));
const voice = process.env.VOICE || script.voice;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
mkdirSync('out/vo', { recursive: true });
for (const s of script.scenes) {
  const out = `out/vo/${s.id}.mp3`;
  if (!existsSync(out) || statSync(out).size < 2048 || process.env.FORCE) {
    for (let attempt = 1; ; attempt++) {
      try {
        execFileSync('.venv/Scripts/edge-tts.exe', ['--voice', voice, `--rate=${script.rate}`, '--text', s.narration, '--write-media', out], { stdio: 'pipe' });
        break;
      } catch (e) {
        if (attempt >= 6) throw new Error(`edge-tts failed for ${s.id}: ${e.stderr?.toString().split('\n').at(-2)}`);
        console.log(`  ${s.id}: service busy, retry ${attempt} in ${attempt * 5}s`);
        await sleep(attempt * 5000);
      }
    }
    await sleep(1500);
  }
  const d = execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', out]).toString().trim();
  console.log(s.id.padEnd(16), (+d).toFixed(2) + 's');
}
