// Certificate-fee seeder, aligned with Finance > Certificate Records >
// "Record certificate fee" (DonationsRepository.create with campaign
// 'certificate'):
//   certificate type  Baptism / Confirmation / Marriage / Death
//   payment date      created_at (weekdays, office hours, Jan 1 -> today)
//   payer name        always named
//   fee amount        the configured fee in settings/certificate_fees
//   payment method    always cash
// Names are fictional. Auth comes from `firebase login` (see fs.js).
//
//   node seed_certificate_fees.js --dry-run       preview, write nothing
//   node seed_certificate_fees.js [--count 90]    write (same IDs -> overwrite, not duplicate)
//   node seed_certificate_fees.js --clean         delete only the fees this script wrote
const f = require('./fs.js');

const TAG = 'certificate-fees-cash-2026';
const DOCS = 'projects/holyparish/databases/(default)/documents';
const FINANCE_EMAIL = require('./accounts.js').finance;
const DEFAULT_FEES = { Baptism: 150, Confirmation: 150, Marriage: 300, Death: 150 };

const args = process.argv.slice(2);
const has = (a) => args.includes(a);
const COUNT = Number(args[args.indexOf('--count') + 1]) || 90;

let _s = 20261010;
const rnd = () => { _s = (_s * 1664525 + 1013904223) % 4294967296; return _s / 4294967296; };
const pick = (a) => a[Math.floor(rnd() * a.length)];
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1));
const pad = (n, w = 2) => String(n).padStart(w, '0');
const weighted = (pairs) => { let r = rnd() * pairs.reduce((t, [, w]) => t + w, 0); for (const [v, w] of pairs) { if ((r -= w) < 0) return v; } return pairs[0][0]; };

// How often each certificate is requested (baptismal certificates are by far
// the most common: school enrolment, confirmation and marriage requirements).
const TYPE_SHARE = [['Baptism', 50], ['Confirmation', 20], ['Marriage', 20], ['Death', 10]];
const FIRST = ['Jose', 'Juan', 'Mark', 'Christian', 'Rodel', 'Arnel', 'Ramil', 'Noel', 'Edgar', 'Vicente', 'Joel', 'Paolo', 'Gabriel', 'Dante', 'Kenneth', 'Maria', 'Ana', 'Rosalie', 'Marites', 'Jocelyn', 'Lorna', 'Cristina', 'Michelle', 'Rowena', 'Grace', 'Erlinda', 'Teresa', 'Divina', 'Liezel', 'Mylene', 'Hannah', 'Althea'];
const LAST = ['Abellana', 'Bacus', 'Cagas', 'Dumdum', 'Enriquez', 'Fuentes', 'Gonzaga', 'Hinayon', 'Jumawan', 'Labrador', 'Mendoza', 'Nacua', 'Ocampo', 'Pagaran', 'Quiamco', 'Rosales', 'Salazar', 'Tabanao', 'Ubaldo', 'Velasco', 'Yap', 'Zamora', 'Amper', 'Cuizon', 'Estrada', 'Flores', 'Lumapas', 'Navarro', 'Villarin', 'Ybañez'];

function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return { doubleValue: v };
  return { stringValue: String(v) };
}
async function commit(writes) {
  const url = `https://firestore.googleapis.com/v1/${DOCS}:commit`;
  for (let i = 0; i < writes.length; i += 400) {
    await f.api(url, { method: 'POST', body: JSON.stringify({ writes: writes.slice(i, i + 400) }) });
  }
}

(async () => {
  if (has('--clean')) {
    const all = await f.list('donations', 300);
    const ids = all.filter((d) => d.seed_batch === TAG).map((d) => d.id);
    await commit(ids.map((id) => ({ delete: `${DOCS}/donations/${id}` })));
    console.log(`Deleted ${ids.length} certificate fees written by this seeder.`);
    return;
  }

  // Use the fees configured in the app (Admin > Certificate Fees settings).
  const settings = (await f.list('settings', 50)).find((d) => d.id === 'certificate_fees') || {};
  const FEES = Object.fromEntries(Object.keys(DEFAULT_FEES).map((k) => [k, Number(settings[k]) > 0 ? Number(settings[k]) : DEFAULT_FEES[k]]));
  const finance = (await f.lookupUsers([FINANCE_EMAIL]))[0];
  if (!finance && !has('--dry-run')) throw new Error(`Finance account ${FINANCE_EMAIL} not found`);

  const start = new Date('2026-01-02T00:00:00+08:00').getTime();
  const end = Date.now();
  const docs = [];
  for (let i = 1; i <= COUNT; i++) {
    // Parish office: Monday-Saturday, 8:00-16:59.
    let t = new Date(start + rnd() * (end - start));
    if (t.getDay() === 0) t = new Date(t.getTime() + 864e5);
    if (t.getTime() > end) t = new Date(end - 864e5);
    t.setHours(int(8, 16), int(0, 59), 0, 0);

    const type = weighted(TYPE_SHARE);
    const ageDays = (end - t.getTime()) / 864e5;
    const reconciled = ageDays > 14 ? rnd() < 0.95 : rnd() < 0.3;
    docs.push({
      id: `seed_cash_fee_${pad(i, 3)}`,
      data: {
        // the fields DonationsRepository.create() writes for a certificate fee
        amount: FEES[type],
        method: 'cash',
        campaign: 'certificate',
        certificate_type: type,
        donor_name: `${pick(FIRST)} ${pick(LAST)}`,
        anonymous: false,
        donor_id: finance ? finance.uid : 'DRY_RUN',
        reconciled,
        online: false,
        created_at: t,
        finance_notified: true,
        ...(reconciled ? { updated_at: new Date(Math.min(end, t.getTime() + int(1, 5) * 864e5)) } : {}),
        seed_batch: TAG,
      },
    });
  }

  const by = {};
  for (const { data } of docs) { const b = (by[data.certificate_type] ||= { n: 0, total: 0 }); b.n++; b.total += data.amount; }
  const total = docs.reduce((t, d) => t + d.data.amount, 0);
  console.log(`Fees used: ${Object.entries(FEES).map(([k, v]) => `${k} ₱${v}`).join(', ')}`);
  console.log(`${docs.length} cash certificate fees, ₱${total.toLocaleString('en-PH')} total, ${docs.filter((d) => d.data.reconciled).length} reconciled`);
  for (const [k, { n, total: tt }] of Object.entries(by)) console.log(`  ${k.padEnd(13)} ${String(n).padStart(3)}  ₱${tt.toLocaleString('en-PH')}`);
  const months = {};
  for (const { data } of docs) { const m = data.created_at.toISOString().slice(5, 7); months[m] = (months[m] || 0) + 1; }
  console.log('  by month:', Object.entries(months).sort().map(([m, n]) => `${m}:${n}`).join(' '));

  if (has('--dry-run')) { console.log('Dry run: nothing written.'); return; }
  await commit(docs.map(({ id, data }) => ({
    update: { name: `${DOCS}/donations/${id}`, fields: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, enc(v)])) },
  })));
  console.log(`Wrote ${docs.length} certificate fees (tag ${TAG}).`);
})().catch((e) => { console.error(e.message || e); process.exit(1); });
