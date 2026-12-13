const zlib = require('zlib');
const { encodeValue } = require('./codec');

const BACKUP_FORMAT = 'parishrecord-backup';
const BACKUP_VERSION = 1;

async function exportCollection(collectionRef, path, counts) {
  const snap = await collectionRef.get();
  counts[path] = snap.docs.length;
  const entries = [];
  for (const doc of snap.docs) {
    const entry = { id: doc.id, data: encodeValue(doc.data() || {}) };
    const subs = await doc.ref.listCollections();
    if (subs.length) {
      entry.subcollections = {};
      for (const sub of subs) {
        entry.subcollections[sub.id] = await exportCollection(sub, `${path}/${doc.id}/${sub.id}`, counts);
      }
    }
    entries.push(entry);
  }
  return entries;
}

/** Reads every collection (and subcollection) into one backup object. */
async function buildBackup(db, { projectId = null, now = new Date() } = {}) {
  const counts = {};
  const collections = {};
  const cols = await db.listCollections();
  cols.sort((a, b) => a.id.localeCompare(b.id));
  for (const col of cols) {
    collections[col.id] = await exportCollection(col, col.id, counts);
  }
  const total = Object.values(counts).reduce((sum, n) => sum + n, 0);
  return {
    format: BACKUP_FORMAT,
    version: BACKUP_VERSION,
    created_at: now.toISOString(),
    project_id: projectId,
    counts,
    total,
    collections,
  };
}

function toGzip(obj) {
  return zlib.gzipSync(Buffer.from(JSON.stringify(obj), 'utf8'));
}

module.exports = { buildBackup, toGzip, BACKUP_FORMAT, BACKUP_VERSION };
