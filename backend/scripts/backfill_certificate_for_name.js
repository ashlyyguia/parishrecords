// One-off backfill: copies the person named on the certificate from the
// linked request onto certificate-fee entries that predate the
// `certificate_for_name` field, so Finance's "Certificate For" column fills in.
//
// Only touches `donations` docs with a `request_id` and no
// `certificate_for_name`. Hand-entered fees (no request_id) are left alone.
//
//   node backend/scripts/backfill_certificate_for_name.js          # dry run
//   node backend/scripts/backfill_certificate_for_name.js --apply  # write
const { getAdmin } = require('../src/firebase_admin');

const APPLY = process.argv.includes('--apply');

function personOnCertificate(request) {
  return String(request.certificate_for_name ?? request.requester_name ?? '').trim();
}

async function main() {
  const admin = getAdmin();
  const db = admin.firestore();
  const projectId = admin.app().options.projectId || '(unknown)';
  console.log(`Project: ${projectId}  Mode: ${APPLY ? 'APPLY' : 'DRY RUN'}`);

  const snap = await db.collection('donations').where('campaign', '==', 'certificate').get();
  let alreadySet = 0;
  let noRequest = 0;
  let requestMissing = 0;
  let noName = 0;
  const updates = [];

  for (const doc of snap.docs) {
    const d = doc.data();
    if (String(d.certificate_for_name ?? '').trim()) { alreadySet++; continue; }
    const requestId = String(d.request_id ?? '').trim();
    if (!requestId) { noRequest++; continue; }
    const req = await db.collection('requests').doc(requestId).get();
    if (!req.exists) { requestMissing++; continue; }
    const name = personOnCertificate(req.data());
    if (!name) { noName++; continue; }
    updates.push({ ref: doc.ref, name, payer: d.donor_name ?? '—', type: d.certificate_type ?? '—' });
  }

  console.log(`Certificate fee entries: ${snap.size}`);
  console.log(`  already have a name:        ${alreadySet}`);
  console.log(`  hand-entered (no request):  ${noRequest}`);
  console.log(`  linked request not found:   ${requestMissing}`);
  console.log(`  request has no name:        ${noName}`);
  console.log(`  to fill in:                 ${updates.length}`);
  for (const u of updates) {
    console.log(`    ${u.ref.id}  ${u.type}  payer="${u.payer}"  -> "${u.name}"`);
  }

  if (!APPLY || updates.length === 0) return;
  for (let i = 0; i < updates.length; i += 400) {
    const batch = db.batch();
    for (const u of updates.slice(i, i + 400)) {
      batch.update(u.ref, { certificate_for_name: u.name });
    }
    await batch.commit();
  }
  console.log(`Updated ${updates.length} entries.`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e);
  process.exit(1);
});
