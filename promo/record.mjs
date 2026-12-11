// Records the app clips. Usage: node record.mjs [clip...]   (no args = all)
// Coordinates are for the 1600x900 viewport against holyparish.web.app.
import { record } from './lib/rec.mjs';
import path from 'node:path';

export const clips = {
  async public() {
    await record('04-public', 'public', async (r) => {
      await r.boot('/', 10000);
      r.start();
      await r.wait(500);
      await r.move(560, 420, 600);
      await r.scroll(520, 1400);
      await r.click(1002, 40, 2000);           // MASS TIME
      await r.scroll(380, 1100);
      await r.click(1223, 40, 2200);           // ANNOUNCEMENT
    });
  },
  // Admin scans a baptismal register page. The OCR wait (~45s) is cut out.
  async ocr() {
    await record('05-ocr', 'admin', async (r) => {
      await r.boot('/admin/records/ocr-baptism', 9000);
      await r.page.mouse.move(900, 700);
      r.start();
      await r.wait(400);
      const fc = r.page.waitForEvent('filechooser', { timeout: 15000 });
      await r.click(940, 538, 200);                       // Choose image
      await (await fc).setFiles(path.resolve('../attachments/baptismal/IMG_3120.jpeg'));
      await r.blur([610, 222, 660, 378]);                // register photo preview
      await r.wait(1600);
      await r.click(940, 621, 0);                         // Scan / Process OCR -> scanning animation
      await r.blur([300, 212, 1262, 525]);               // photo inside the scan panel
      await r.wait(3800);
      r.cut();
      await r.wait(70000);
      await r.blur([438, 396, 1130, 332]);               // review table rows (header stays sharp)
      r.resume();
      await r.wait(900);
      await r.move(700, 640, 700);
      await r.scroll(260, 1200);
      await r.wait(1300);
    });
  },

  // Records list: show the volume, then search.
  async records() {
    await record('06-records', 'admin', async (r) => {
      await r.boot('/admin/records', 9000);
      await r.blur([560, 425, 495, 435]);                // Full Name column (covers every scroll position)
      await r.page.mouse.move(900, 650);
      r.start();
      await r.wait(500);
      await r.scroll(420, 1300);
      await r.scroll(-420, 900);
      await r.click(510, 327, 300);                       // search box
      await r.type('Arado', 110);
      await r.wait(1800);
      await r.move(700, 507, 700);
      await r.wait(1200);
    });
  },

  // Parishioner fills a certificate request (never submitted).
  async request() {
    await record('07-request', 'parishioner', async (r) => {
      await r.boot('/records/certificate-request', 9000);
      await r.page.mouse.move(1100, 500);
      r.start();
      await r.wait(400);
      await r.click(940, 366, 1500);                      // certificate type dropdown (fee visible)
      await r.page.keyboard.press('Escape');
      await r.wait(500);
      await r.click(760, 470, 200);                       // child's name
      await r.type('Maria Clara Santos', 45);
      await r.click(760, 678, 200);                       // father's name
      await r.type('Jose Santos', 45);
      await r.wait(800);
    });
  },

  // Certificate preview on the parish template (Print is only hovered).
  async certificate() {
    await record('08-certificate', 'admin', async (r) => {
      await r.boot('/admin/records/qAa5lf0DsCo6KeUkRtER/certificate', 9000);
      await r.page.mouse.move(1200, 600);
      r.start();
      await r.wait(600);
      await r.move(940, 420, 900);
      await r.click(942, 842, 700);                       // zoom in
      await r.click(942, 842, 900);
      await r.move(1508, 122, 900);                       // hover Print
      await r.wait(1400);
    });
  },

  async chapel() {
    await record('09-chapel', 'chapel', async (r) => {
      await r.boot('/chapel/dashboard', 9000);
      await r.page.mouse.move(1100, 600);
      r.start();
      await r.wait(400);
      await r.move(376, 530, 800);                         // household verification chart
      await r.wait(700);
      await r.click(72, 128, 1800);                       // Pending
      await r.wait(500);
    });
  },

  async finance() {
    await record('10-finance', 'finance', async (r) => {
      await r.boot('/finance/dashboard', 9000);
      await r.page.mouse.move(1000, 600);
      r.start();
      await r.wait(400);
      await r.click(1534, 62, 1400);                      // 90d
      await r.move(620, 320, 800);
      await r.wait(500);
      await r.click(72, 224, 1800);                       // Reports
      await r.move(934, 274, 700);                        // hover Run & Download (not clicked)
      await r.wait(1200);
    });
  },
};

const want = process.argv.slice(2);
for (const [name, fn] of Object.entries(clips)) {
  if (want.length && !want.includes(name)) continue;
  await fn();
}
