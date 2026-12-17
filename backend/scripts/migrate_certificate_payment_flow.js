// One-off migration for the certificate payment flow
// (approved -> pending_payment -> paid -> printing -> ready -> completed).
//
// 1. Certificate fees recorded before the flow existed (no `payment_status`)
//    were already counted as collected, so they are marked `paid`.
// 2. Requests still at the old `approved` status are moved to `paid`
//    (Payment Received), so staff see the Print button on them.
//
//   node backend/scripts/migrate_certificate_payment_flow.js          # dry run
//   node backend/scripts/migrate_certificate_payment_flow.js --apply  # write
const { getAdmin } = require('../src/firebase_admin');

const APPLY = process.argv.includes('--apply');

async function commitInBatches(db, updates) {
  for (let i = 0; i < updates.length; i += 400) {
    const batch = db.batch();
    for (const u of updates.slice(i, i + 400)) batch.update(u.ref, u.patch);
    await batch.commit();
  }
}

async function main() {
  const admin = getAdmin();
  const db = admin.firestore();
  const { FieldValue } = admin.firestore;
  const projectId = admin.app().options.projectId || '(unknown)';
  console.log(`Project: ${projectId}  Mode: ${APPLY ? 'APPLY' : 'DRY RUN'}`);

  const fees = await db.collection('donations').where('campaign', '==', 'certificate').get();
  const feeUpdates = [];
  let feeAlready = 0;
  for (const doc of fees.docs) {
    const d = doc.data();
    if (d.payment_status) { feeAlready++; continue; }
    feeUpdates.push({
      ref: doc.ref,
      patch: { payment_status: 'paid' },
      line: `${doc.id}  ${d.certificate_type ?? '—'}  payer="${d.donor_name ?? '—'}"  ₱${d.amount ?? 0}`,
    });
  }

  const approved = await db.collection('requests').where('status', '==', 'approved').get();
  const requestUpdates = approved.docs.map((doc) => {
    const r = doc.data();
    const who = String(r.certificate_for_name ?? r.requester_name ?? '').trim() || '—';
    return {
      ref: doc.ref,
      patch: { status: 'paid', updated_at: FieldValue.serverTimestamp() },
      line: `${doc.id}  ${r.request_type ?? '—'}  for="${who}"`,
    };
  });

  console.log(`Certificate fees: ${fees.size}`);
  console.log(`  already have payment_status: ${feeAlready}`);
  console.log(`  to mark paid:                 ${feeUpdates.length}`);
  for (const u of feeUpdates) console.log(`    ${u.line}`);
  console.log(`Requests at "approved": ${requestUpdates.length} (to move to "paid")`);
  for (const u of requestUpdates) console.log(`    ${u.line}`);

  if (!APPLY) return;
  await commitInBatches(db, feeUpdates);
  await commitInBatches(db, requestUpdates);
  console.log(`Updated ${feeUpdates.length} fees and ${requestUpdates.length} requests.`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e);
  process.exit(1);
});
