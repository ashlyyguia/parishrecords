// Opens a headed browser window for each role in turn so YOU can sign in by hand.
// As soon as the app lands on a dashboard the sign-in is saved to profiles/<role>
// and the window closes by itself; the next role's window then opens.
// Usage: node login.mjs admin parishioner finance chapel
import { chromium } from 'playwright';
import { writeFileSync } from 'node:fs';
const BASE = process.env.BASE_URL || 'https://holyparish.web.app';
const roles = process.argv.slice(2);
if (!roles.length) { console.log('usage: node login.mjs <role> [role...]'); process.exit(1); }

for (const role of roles) {
  const ctx = await chromium.launchPersistentContext(`profiles/${role}`, {
    headless: false,
    viewport: { width: 1280, height: 800 },
    args: ['--window-position=80,60', '--window-size=1300,900'],
  });
  await ctx.addInitScript((r) => {
    const add = () => {
      if (document.getElementById('__banner')) return;
      const b = document.createElement('div');
      b.id = '__banner';
      b.textContent = `PROMO RECORDER: sign in as ${r.toUpperCase()}. This window closes by itself after the dashboard loads.`;
      b.style.cssText = 'position:fixed;top:0;left:0;right:0;z-index:2147483647;background:#d97706;color:#fff;font:700 16px sans-serif;padding:10px;text-align:center;pointer-events:none';
      document.documentElement.appendChild(b);
    };
    if (document.readyState === 'loading') addEventListener('DOMContentLoaded', add); else add();
  }, role);
  const page = ctx.pages()[0] || (await ctx.newPage());
  await page.bringToFront();
  await page.goto(BASE + '/#/login');
  console.log(`[${role}] window open, sign in now`);
  let seen = 0;
  for (;;) {
    await page.waitForTimeout(1000).catch(() => {});
    if (page.isClosed()) { console.log(`[${role}] window closed before sign-in finished`); break; }
    const hash = await page.evaluate(() => location.hash).catch(() => '');
    seen = /dashboard/.test(hash) ? seen + 1 : 0;
    if (seen >= 4) {
      // The app uses Firebase SESSION persistence, so the sign-in lives in sessionStorage
      // and dies with the window. Save it so record.mjs can restore it.
      const ss = await page.evaluate(() => Object.fromEntries(Object.entries(sessionStorage)));
      const keys = Object.keys(ss).filter((k) => k.startsWith('firebase:authUser'));
      writeFileSync(`profiles/${role}.session.json`, JSON.stringify(ss));
      console.log(`[${role}] signed in (${hash}), saved ${keys.length} auth entr${keys.length === 1 ? 'y' : 'ies'}`);
      break;
    }
  }
  await page.waitForTimeout(1500).catch(() => {});
  await ctx.close().catch(() => {});
}
console.log('all done');
