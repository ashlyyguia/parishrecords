const zlib = require('zlib');
const { decodeValue, BackupFormatError } = require('./codec');
const { BACKUP_FORMAT, BACKUP_VERSION } = require('./exporter');

// Scheduler bookkeeping must never be rolled back by a restore.
const SKIPPED_DOCS = new Set(['settings/backup_state']);

function parseBackup(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length === 0) {
    throw new BackupFormatError('The backup file is empty');
  }
  let text;
  try {
    const isGzip = buffer[0] === 0x1f && buffer[1] === 0x8b;
    text = (isGzip ? zlib.gunzipSync(buffer) : buffer).toString('utf8');
  } catch (_) {
    throw new BackupFormatError('The backup file could not be decompressed');
  }
  let obj;
  try {
    obj = JSON.parse(text);
  } catch (_) {
    throw new BackupFormatError('The backup file is not valid JSON');
  }
  if (!obj || obj.format !== BACKUP_FORMAT) {
    throw new BackupFormatError('This is not a Parish Record backup file');
  }
  if (obj.version !== BACKUP_VERSION) {
    throw new BackupFormatError(`Unsupported backup version ${obj.version}`);
  }
  if (!obj.collections || typeof obj.collections !== 'object' || Array.isArray(obj.collections)) {
    throw new BackupFormatError('The backup file has no collections');
  }
  return obj;
}

// Validates and decodes every document up front, so a bad file writes nothing.
function collectWrites(backup, db) {
  const writes = [];
  const counts = {};
  const walk = (collections, parentPath) => {
    for (const [colId, entries] of Object.entries(collections)) {
      const path = parentPath ? `${parentPath}/${colId}` : colId;
      if (!Array.isArray(entries)) throw new BackupFormatError(`Collection "${path}" is not a list`);
      for (const entry of entries) {
        const id = entry && entry.id;
        if (typeof id !== 'string' || id === '' || id.includes('/')) {
          throw new BackupFormatError(`A document in "${path}" has an invalid id`);
        }
        if (!entry.data || typeof entry.data !== 'object' || Array.isArray(entry.data)) {
          throw new BackupFormatError(`Document "${path}/${id}" has no data`);
        }
        if (!SKIPPED_DOCS.has(`${path}/${id}`)) {
          writes.push({ path, id, data: decodeValue(entry.data, db) });
          counts[path] = (counts[path] || 0) + 1;
        }
        if (entry.subcollections && typeof entry.subcollections === 'object') {
          walk(entry.subcollections, `${path}/${id}`);
        }
      }
    }
  };
  walk(backup.collections, '');
  return { writes, counts, total: writes.length };
}

/** Dry run: what an import would write, without writing. */
function planImport(backup, db) {
  const { counts, total } = collectWrites(backup, db);
  return { counts, total };
}

/** Upserts every document in the backup; never deletes. */
async function applyImport(db, backup, { batchSize = 400 } = {}) {
  const { writes, counts, total } = collectWrites(backup, db);
  let batch = db.batch();
  let pending = 0;
  for (const w of writes) {
    batch.set(db.collection(w.path).doc(w.id), w.data);
    pending += 1;
    if (pending === batchSize) {
      await batch.commit();
      batch = db.batch();
      pending = 0;
    }
  }
  if (pending > 0) await batch.commit();
  return { counts, total };
}

module.exports = { parseBackup, planImport, applyImport, SKIPPED_DOCS };
