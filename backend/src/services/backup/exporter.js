const zlib = require('zlib');
const { encodeValue } = require('./codec');

const BACKUP_FORMAT = 'parishrecord-backup';
const BACKUP_VERSION = 1;

// Each document needs its own listCollections() round trip (~0.5 s from far
// away), so run them side by side instead of one after another.
const SUBCOLLECTION_LOOKUP_CONCURRENCY = 32;

/** Like Promise.all(items.map(fn)), but with at most `limit` calls in flight. */
async function mapWithConcurrency(items, limit, fn) {
  const results = new Array(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next;
      next += 1;
      results[i] = await fn(items[i], i);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

/**
 * Key used in `counts`: the collection path with document IDs replaced by
 * "*", so "notifications/abc/user_state" and "notifications/xyz/user_state"
 * are counted together as "notifications/*\/user_state".
 */
function countKey(path) {
  return path.split('/').map((seg, i) => (i % 2 === 1 ? '*' : seg)).join('/');
}

async function exportCollection(collectionRef, path, counts) {
  const snap = await collectionRef.get();
  const key = countKey(path);
  counts[key] = (counts[key] || 0) + snap.docs.length;
  return mapWithConcurrency(snap.docs, SUBCOLLECTION_LOOKUP_CONCURRENCY, async (doc) => {
    const entry = { id: doc.id, data: encodeValue(doc.data() || {}) };
    const subs = await doc.ref.listCollections();
    if (subs.length) {
      subs.sort((a, b) => a.id.localeCompare(b.id));
      entry.subcollections = {};
      for (const sub of subs) {
        entry.subcollections[sub.id] = await exportCollection(sub, `${path}/${doc.id}/${sub.id}`, counts);
      }
    }
    return entry;
  });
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

module.exports = { buildBackup, toGzip, countKey, BACKUP_FORMAT, BACKUP_VERSION };
