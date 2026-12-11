// Shared recording helpers: a visible animated cursor, smooth moves/clicks, and
// a recorder that marks where the usable footage begins (after the app has booted).
import { chromium } from 'playwright';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';

export const BASE = process.env.BASE_URL || 'https://holyparish.web.app';
export const W = 1600, H = 900;

/** Restore a saved sign-in (sessionStorage) before the app boots. */
export async function restoreSession(ctx, role) {
  const f = `profiles/${role}.session.json`;
  if (!existsSync(f)) return;
  await ctx.addInitScript((ss) => {
    if (location.hostname.endsWith('web.app') || location.hostname === 'localhost')
      for (const [k, v] of Object.entries(ss)) if (sessionStorage.getItem(k) === null) sessionStorage.setItem(k, v);
  }, JSON.parse(readFileSync(f, 'utf8')));
}

const CURSOR = () => {
  const install = () => {
    if (document.getElementById('__cur')) return;
    const c = document.createElement('div');
    c.id = '__cur';
    c.innerHTML = '<svg width="30" height="30" viewBox="0 0 24 24"><path d="M4 2l15 11-6.5 1 3.8 7.2-2.6 1.3-3.8-7.3L4 19z" fill="#111" stroke="#fff" stroke-width="1.6" stroke-linejoin="round"/></svg>';
    c.style.cssText = 'position:fixed;left:0;top:0;z-index:2147483647;pointer-events:none;transform:translate(-200px,-200px);filter:drop-shadow(0 2px 3px rgba(0,0,0,.35))';
    document.documentElement.appendChild(c);
    const st = document.createElement('style');
    st.textContent = '@keyframes __rip{from{opacity:.55;transform:translate(-50%,-50%) scale(.2)}to{opacity:0;transform:translate(-50%,-50%) scale(1)}}';
    document.documentElement.appendChild(st);
    addEventListener('pointermove', (e) => { c.style.transform = `translate(${e.clientX - 4}px,${e.clientY - 2}px)`; }, true);
    addEventListener('pointerdown', (e) => {
      const r = document.createElement('div');
      r.style.cssText = `position:fixed;left:${e.clientX}px;top:${e.clientY}px;width:70px;height:70px;border-radius:50%;background:rgba(46,144,229,.45);z-index:2147483646;pointer-events:none;animation:__rip .55s ease-out forwards`;
      document.documentElement.appendChild(r);
      setTimeout(() => r.remove(), 600);
    }, true);
  };
  if (document.readyState === 'loading') addEventListener('DOMContentLoaded', install); else install();
};

export async function record(name, role, fn) {
  mkdirSync('out/clips', { recursive: true });
  const ctx = await chromium.launchPersistentContext(`profiles/${role}`, {
    headless: true,
    viewport: { width: W, height: H },
    recordVideo: { dir: 'out/tmp', size: { width: W, height: H } },
  });
  await ctx.addInitScript(CURSOR);
  await restoreSession(ctx, role);
  const page = ctx.pages()[0] || (await ctx.newPage());
  const t0 = Date.now();
  let mark = 0;
  const cuts = [];
  const now = () => (Date.now() - t0) / 1000;
  const pos = { x: W / 2, y: H / 2 };
  const api = {
    page,
    /** Load the app and wait for it to boot. */
    async boot(route = '/', wait = 9000) {
      await page.goto(BASE + '/');
      await page.waitForTimeout(wait);
      if (route !== '/') await api.go(route, 5000);
      await page.mouse.move(pos.x, pos.y);
    },
    /** Navigate inside the SPA (hash routing) without reloading. */
    async go(route, wait = 3500) {
      await page.evaluate((r) => { location.hash = '#' + r; }, route);
      await page.waitForTimeout(wait);
    },
    /** Usable footage starts here. */
    start() { mark = now(); },
    /** Drop the footage between cut() and resume() (e.g. waiting for OCR). */
    cut() { cuts.push([now() - mark, null]); },
    resume() { cuts[cuts.length - 1][1] = now() - mark; },
    async move(x, y, ms = 700) {
      const steps = Math.max(8, Math.round(ms / 16));
      const sx = pos.x, sy = pos.y;
      for (let i = 1; i <= steps; i++) {
        const t = i / steps, e = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2;
        await page.mouse.move(sx + (x - sx) * e, sy + (y - sy) * e);
        await page.waitForTimeout(ms / steps);
      }
      pos.x = x; pos.y = y;
    },
    async click(x, y, after = 1200) { await api.move(x, y); await page.waitForTimeout(150); await page.mouse.click(x, y); await page.waitForTimeout(after); },
    async type(text, delay = 55) { await page.keyboard.type(text, { delay }); },
    async scroll(dy, ms = 1500) {
      const steps = Math.round(ms / 40);
      for (let i = 0; i < steps; i++) { await page.mouse.wheel(0, dy / steps); await page.waitForTimeout(40); }
    },
    /** Frost the given [x, y, w, h] areas (privacy blur over names). blur() with no args clears it. */
    async blur(...rects) {
      await page.evaluate((rs) => {
        document.querySelectorAll('.__blur').forEach((e) => e.remove());
        for (const [x, y, w, h] of rs) {
          const d = document.createElement('div');
          d.className = '__blur';
          d.style.cssText = `position:fixed;left:${x}px;top:${y}px;width:${w}px;height:${h}px;z-index:2147483640;pointer-events:none;border-radius:8px;backdrop-filter:blur(9px);-webkit-backdrop-filter:blur(9px);background:rgba(234,244,253,.25)`;
          document.documentElement.appendChild(d);
        }
      }, rects);
    },
    wait: (ms) => page.waitForTimeout(ms),
    shot: (file) => page.screenshot({ path: `out/shots/${file}.png` }),
  };
  mkdirSync('out/shots', { recursive: true });
  try { await fn(api); } finally {
    const end = (Date.now() - t0) / 1000;
    await ctx.close();
    renameSync(await page.video().path(), `out/clips/${name}.webm`);
    writeFileSync(`out/clips/${name}.json`, JSON.stringify({ start: mark, duration: end - mark, cuts }));
    console.log(`${name}: ${(end - mark).toFixed(1)}s usable (starts at ${mark.toFixed(1)}s)`);
  }
}
