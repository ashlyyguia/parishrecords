// Fictional sample Good Moral and No Record certificates, Jan-Oct 2026.
//   node seed_letters.js           (re-runnable: same IDs, documents are overwritten)
//   node seed_letters.js --clean   (deletes them)
// Same seed_batch tag as the other seed scripts, so `node seed.js --clean`
// removes these too.
const f = require('./fs.js');
const BATCH = 'sample-2026-10';
const DOCS = 'projects/holyparish/databases/(default)/documents';
const GM = 'good_moral_records';
const NR = 'no_record_records';

// ---------- deterministic random ----------
let _s = 20261020;
const rnd = () => { _s = (_s * 1664525 + 1013904223) % 4294967296; return _s / 4294967296; };
const pick = (a) => a[Math.floor(rnd() * a.length)];
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const pad = (n, w = 2) => String(n).padStart(w, '0');
const d26 = () => { const m = int(1, 10); const day = m === 10 ? int(1, 19) : int(1, 28); return new Date(`2026-${pad(m)}-${pad(day)}T${pad(int(8, 16))}:${pad(int(0, 59))}:00+08:00`); };
const ymd = (d) => new Date(d.getTime() + 8 * 3600e3).toISOString().slice(0, 10);

// ---------- pools (fictional) ----------
const MALE = ['Jose', 'Juan', 'Mark', 'John Paul', 'Christian', 'Jerome', 'Rodel', 'Arnel', 'Alvin', 'Ramil', 'Noel', 'Ronald', 'Edgar', 'Felix', 'Vicente', 'Joel', 'Ryan', 'Kenneth', 'Paolo', 'Nathaniel', 'Gabriel', 'Lorenzo'];
const FEMALE = ['Maria', 'Ana', 'Rosalie', 'Jocelyn', 'Lorna', 'Cristina', 'Michelle', 'Jennifer', 'Rowena', 'Grace', 'Joy', 'Kimberly', 'Erlinda', 'Teresa', 'Divina', 'Hannah', 'Althea', 'Bea', 'Chloe', 'Trisha', 'Nicole', 'Liezel'];
const SURN = ['Abellana', 'Bacus', 'Cagas', 'Dumdum', 'Enriquez', 'Fuentes', 'Gonzaga', 'Hinayon', 'Ignacio', 'Jumawan', 'Labrador', 'Mendoza', 'Nacua', 'Ocampo', 'Pagaran', 'Quiamco', 'Rosales', 'Salazar', 'Tabanao', 'Ubaldo', 'Velasco', 'Zamora', 'Amper', 'Cuizon', 'Daligdig', 'Galagar', 'Lumapas', 'Navarro', 'Sumampong', 'Villarin'];
const BRGY = ['Villaflor', 'Lower Lamac', 'Upper Lamac', 'Mobod', 'Canubay', 'Talairon', 'Poblacion I', 'Poblacion II', 'Taboc Norte', 'Taboc Sur', 'Layawan', 'Pines', 'Bunga', 'Senote', 'Lower Lancangan', 'Upper Lancangan', 'Mialen', 'Buenavista'];
const GM_PURPOSES = [
  'apply for employment',
  'apply for a scholarship',
  'enroll in school',
  'secure a passport',
  'use for any legal purpose',
  'avail youth Internship Program for Organic Agriculture (YIPOA)',
  'apply for the Philippine National Police (PNP) recruitment',
  'apply as a volunteer catechist',
  'join the Parish Youth Ministry',
  'apply for a working visa abroad',
];
const NR_PURPOSES = ['any legal purposes', 'any legal purposes', 'any legal purposes', 'late registration of birth', 'marriage preparation', 'passport application', 'school requirements'];
const REGISTERS = ['baptism', 'baptism', 'baptism', 'baptism', 'marriage', 'confirmation', 'death'];
const PRIEST = { name: 'REV. MSGR. MAXIMINO A. NARON, JR.', position: 'Parish Priest' };
const VICAR = { name: 'REV. FR. DANILO B. RUDINAS', position: 'Parish Vicar' };
const STAFF_EMAIL = require('./accounts.js').staff;
const ADMIN_EMAIL = require('./accounts.js').admin;

function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(enc) } };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } };
}

function person() {
  const sex = rnd() < 0.5 ? 'son' : 'daughter';
  const last = pick(SURN);
  const motherMaiden = pick(SURN.filter((s) => s !== last));
  const first = pick(sex === 'son' ? MALE : FEMALE);
  return {
    fullName: `${first} ${motherMaiden[0]}. ${last}`,
    sex,
    father: `${pick(MALE)} ${last}`,
    mother: `${pick(FEMALE)} ${motherMaiden}`,
  };
}

async function seed() {
  const users = await f.lookupUsers([STAFF_EMAIL, ADMIN_EMAIL]);
  const staff = users.find((u) => u.email === STAFF_EMAIL)?.uid ?? null;
  const admin = users.find((u) => u.email === ADMIN_EMAIL)?.uid ?? null;
  const writes = [];
  const put = (col, id, data) => writes.push({ update: { name: `${DOCS}/${col}/${id}`, fields: Object.fromEntries(Object.entries({ ...data, seed_batch: BATCH }).map(([k, v]) => [k, enc(v)])) } });

  const record = (col, type, key, i, fields, issued) => {
    const id = `seed_x_${key === 'goodMoral' ? 'gm' : 'nr'}_${pad(i, 3)}`;
    const nowIso = new Date().toISOString();
    const notes = {
      [key]: { ...fields, dateIssued: ymd(issued) },
      remarks: rnd() < 0.25 ? 'Walk-in request; ID presented.' : '',
      meta: {
        createdAt: nowIso,
        dateEncoded: nowIso,
        recordId: `HRP-${key === 'goodMoral' ? 'GM' : 'NR'}-${ymd(issued).replace(/-/g, '')}-${id}`,
        staffName: 'Parish Staff',
      },
    };
    put(col, id, {
      text: fields.fullName,
      type,
      source: 'Holy Rosary Parish',
      image_ref: null,
      notes: JSON.stringify(notes),
      record_status: 'official',
      certificate_status: rnd() < 0.6 ? 'approved' : 'pending',
      created_by_uid: rnd() < 0.8 ? staff : admin,
      created_at: issued,
    });
  };

  // Good Moral: mostly signed by the Parish Priest.
  for (let i = 1; i <= 15; i++) {
    const p = person();
    const signer = rnd() < 0.75 ? PRIEST : VICAR;
    record(GM, 'goodMoral', 'goodMoral', i, {
      fullName: p.fullName,
      sex: p.sex,
      residentOf: `${pick(['P-1', 'P-2', 'P-3', 'P-4', 'P-5'])} ${pick(BRGY)}, Oroquieta City, Misamis Occidental`,
      father: p.father,
      mother: rnd() < 0.9 ? p.mother : '',
      purpose: pick(GM_PURPOSES),
      parishPriest: signer.name,
      priestPosition: signer.position,
    }, d26());
  }

  // No Record: mostly signed by the Parish Vicar, mostly baptismal.
  for (let i = 1; i <= 12; i++) {
    const p = person();
    const signer = rnd() < 0.75 ? VICAR : PRIEST;
    record(NR, 'noRecord', 'noRecord', i, {
      register: pick(REGISTERS),
      fullName: p.fullName,
      sex: p.sex,
      father: rnd() < 0.85 ? p.father : '',
      mother: p.mother,
      purpose: pick(NR_PURPOSES),
      parishPriest: signer.name,
      priestPosition: signer.position,
    }, d26());
  }

  await f.api(`https://firestore.googleapis.com/v1/${DOCS}:commit`, { method: 'POST', body: JSON.stringify({ writes }) });
  console.log(`seeded ${writes.length} documents (15 ${GM}, 12 ${NR})`);
}

async function clean() {
  let n = 0;
  for (const c of [GM, NR]) for (const d of await f.list(c)) if (d.seed_batch === BATCH) { await f.del(c, d.id); n++; }
  console.log('deleted', n);
}

(process.argv.includes('--clean') ? clean() : seed()).catch((e) => { console.error('FAILED', e.message); process.exit(1); });
