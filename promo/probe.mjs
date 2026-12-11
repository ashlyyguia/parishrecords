// Usage: node probe.mjs <role|public> <hashRoute> <outName> [waitMs]
import { chromium } from 'playwright';
import { restoreSession } from './lib/rec.mjs';
const [role='public', route='/', name='probe', wait='7000'] = process.argv.slice(2);
const BASE = process.env.BASE_URL || 'https://holyparish.web.app';
const ctx = await chromium.launchPersistentContext(`profiles/${role}`, { headless: true, viewport: { width: 1600, height: 900 } });
await restoreSession(ctx, role);
const page = ctx.pages()[0] || await ctx.newPage();
await page.goto(BASE + '/');
await page.waitForTimeout(+wait);
if (route !== '/') { await page.evaluate(r => { location.hash = '#' + r; }, route); await page.waitForTimeout(+wait); }
await page.screenshot({ path: `out/${name}.png` });
console.log('url:', page.url());
await ctx.close();
