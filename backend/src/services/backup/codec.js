const admin = require('firebase-admin');

const { Timestamp, GeoPoint } = admin.firestore;

/** A backup file (or a value inside it) that can't be read back. */
class BackupFormatError extends Error {
  constructor(message) {
    super(message);
    this.name = 'BackupFormatError';
  }
}

function isDocumentReference(v) {
  return !!v && typeof v === 'object' && typeof v.path === 'string'
    && v.constructor && v.constructor.name === 'DocumentReference';
}

/** Turns a Firestore value into JSON-safe data, tagging special types. */
function encodeValue(v) {
  if (v === null || v === undefined) return null;
  if (v instanceof Timestamp) return { __type: 'timestamp', value: v.toDate().toISOString() };
  if (v instanceof Date) return { __type: 'timestamp', value: v.toISOString() };
  if (v instanceof GeoPoint) return { __type: 'geopoint', lat: v.latitude, lng: v.longitude };
  if (isDocumentReference(v)) return { __type: 'ref', path: v.path };
  if (Buffer.isBuffer(v) || v instanceof Uint8Array) {
    return { __type: 'bytes', base64: Buffer.from(v).toString('base64') };
  }
  if (Array.isArray(v)) return v.map(encodeValue);
  if (typeof v === 'object') {
    const out = {};
    for (const [k, val] of Object.entries(v)) out[k] = encodeValue(val);
    return Object.prototype.hasOwnProperty.call(v, '__type') ? { __type: 'map', value: out } : out;
  }
  return v;
}

function decodeMap(m, db) {
  const out = {};
  for (const [k, val] of Object.entries(m || {})) out[k] = decodeValue(val, db);
  return out;
}

/** Reverses encodeValue. `db` builds document references. */
function decodeValue(v, db) {
  if (v === null || typeof v !== 'object') return v;
  if (Array.isArray(v)) return v.map((x) => decodeValue(x, db));
  if (typeof v.__type === 'string') {
    switch (v.__type) {
      case 'timestamp': {
        const d = new Date(v.value);
        if (Number.isNaN(d.getTime())) throw new BackupFormatError(`Invalid timestamp "${v.value}"`);
        return Timestamp.fromDate(d);
      }
      case 'geopoint': {
        const lat = typeof v.lat === 'number' ? v.lat : NaN;
        const lng = typeof v.lng === 'number' ? v.lng : NaN;
        if (!Number.isFinite(lat) || !Number.isFinite(lng)
          || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
          throw new BackupFormatError('Invalid geopoint');
        }
        return new GeoPoint(lat, lng);
      }
      case 'ref': {
        const path = v.path;
        if (typeof path !== 'string' || path === '') {
          throw new BackupFormatError(`Invalid reference "${path}"`);
        }
        const segments = path.split('/');
        if (segments.length % 2 !== 0 || segments.some((s) => s === '')) {
          throw new BackupFormatError(`Invalid reference "${path}"`);
        }
        return db.doc(path);
      }
      case 'bytes':
        if (typeof v.base64 !== 'string') throw new BackupFormatError('Invalid bytes value');
        return Buffer.from(v.base64, 'base64');
      case 'map':
        return decodeMap(v.value, db);
      default:
        throw new BackupFormatError(`Unknown value type "${v.__type}"`);
    }
  }
  return decodeMap(v, db);
}

module.exports = { encodeValue, decodeValue, BackupFormatError };
