const zlib = require('zlib');
const { decodeValue, BackupFormatError } = require('./codec');
const { BACKUP_FORMAT, BACKUP_VERSION, countKey } = require('./exporter');

// Scheduler bookkeeping must never be rolled back by a restore.
const SKIPPED_DOCS = new Set(['settings/backup_state']);
// Append-only history: a restore must never overwrite it.
const SKIPPED_COLLECTIONS = new Set(['audit_logs']);

const MAX_UNCOMPRESSED_BYTES = 512 * 1024 * 1024;
const RESERVED_ID = /^__.*__$/;

function parseBackup(buffer, { maxBytes = MAX_UNCOMPRESSED_BYTES } = {}) {
  if (!Buffer.isBuffer(buffer) || buffer.length === 0) {
    throw new BackupFormatError('The backup file is empty');
  }
  let text;
  try {
    const isGzip = buffer[0] === 0x1f && buffer[1] === 0x8b;
    text = (isGzip ? zlib.gunzipSync(buffer, { maxOutputLength: maxBytes }) : buffer).toString('utf8');
  } catch (err) {
    if (err && err.code === 'ERR_BUFFER_TOO_LARGE') {
      throw new BackupFormatError('The backup file is too large to restore');
    }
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
  const skipped = {};
  const skip = (key) => { skipped[key] = (skipped[key] || 0) + 1; };
  const walk = (collections, parentPath) => {
    for (const [colId, entries] of Object.entries(collections)) {
      const path = parentPath ? `${parentPath}/${colId}` : colId;
      if (colId === '' || colId.includes('/') || RESERVED_ID.test(colId)) {
        throw new BackupFormatError(`Invalid collection id "${colId}"`);
      }
      if (!Array.isArray(entries)) throw new BackupFormatError(`Collection "${path}" is not a list`);
      for (const entry of entries) {
        const id = entry && entry.id;
        if (typeof id !== 'string' || id === '' || id.includes('/')
          || id === '.' || id === '..' || RESERVED_ID.test(id)) {
          throw new BackupFormatError(`A document in "${path}" has an invalid id`);
        }
        if (!entry.data || typeof entry.data !== 'object' || Array.isArray(entry.data)) {
          throw new BackupFormatError(`Document "${path}/${id}" has no data`);
        }
        const subs = entry.subcollections;
        if (subs !== undefined && subs !== null
          && (typeof subs !== 'object' || Array.isArray(subs))) {
          throw new BackupFormatError(`Document "${path}/${id}" has invalid subcollections`);
        }
        // Decode even skipped docs so a malformed file is rejected up front.
        const data = decodeValue(entry.data, db);
        if (!parentPath && SKIPPED_COLLECTIONS.has(path)) {
          skip(path);
          continue;
        }
        if (SKIPPED_DOCS.has(`${path}/${id}`)) {
          skip(path);
        } else {
          writes.push({ path, id, data });
          const key = countKey(path);
          counts[key] = (counts[key] || 0) + 1;
        }
        if (subs) walk(subs, `${path}/${id}`);
      }
    }
  };
  walk(backup.collections, '');
  return { writes, counts, skipped, total: writes.length };
}

/** Dry run: what an import would write, without writing. */
function planImport(backup, db) {
  const { counts, total, skipped } = collectWrites(backup, db);
  return { counts, total, skipped };
}

/** Upserts every document in the backup; never deletes. */
async function applyImport(db, backup, { batchSize = 400 } = {}) {
  const { writes, counts, total, skipped } = collectWrites(backup, db);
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
  return { counts, total, skipped };
}

module.exports = { parseBackup, planImport, applyImport, SKIPPED_DOCS, SKIPPED_COLLECTIONS, MAX_UNCOMPRESSED_BYTES };
