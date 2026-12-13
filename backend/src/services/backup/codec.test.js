const admin = require('firebase-admin');
const { encodeValue, decodeValue, BackupFormatError } = require('./codec');

const { Timestamp, GeoPoint } = admin.firestore;

// Stand-in with the same constructor name as the Admin SDK's reference class.
class DocumentReference {
  constructor(path) { this.path = path; }
}

const fakeDb = { doc: (path) => ({ refPath: path }) };

describe('encodeValue', () => {
  test('passes plain JSON values through', () => {
    expect(encodeValue({ a: 'x', n: 2, b: true, z: null, list: [1, 'two'] }))
      .toEqual({ a: 'x', n: 2, b: true, z: null, list: [1, 'two'] });
  });

  test('tags timestamps and dates', () => {
    const iso = '2026-12-13T01:02:03.456Z';
    expect(encodeValue(Timestamp.fromDate(new Date(iso))))
      .toEqual({ __type: 'timestamp', value: iso });
    expect(encodeValue(new Date(iso))).toEqual({ __type: 'timestamp', value: iso });
  });

  test('tags geopoints, references and bytes', () => {
    expect(encodeValue(new GeoPoint(10.5, 122.25)))
      .toEqual({ __type: 'geopoint', lat: 10.5, lng: 122.25 });
    expect(encodeValue(new DocumentReference('users/u1')))
      .toEqual({ __type: 'ref', path: 'users/u1' });
    expect(encodeValue(Buffer.from('hi')))
      .toEqual({ __type: 'bytes', base64: Buffer.from('hi').toString('base64') });
  });

  test('escapes a plain map that has its own __type key', () => {
    expect(encodeValue({ __type: 'note', x: 1 }))
      .toEqual({ __type: 'map', value: { __type: 'note', x: 1 } });
  });

  test('encodes nested values inside maps and arrays', () => {
    const iso = '2026-01-01T00:00:00.000Z';
    expect(encodeValue({ when: [new Date(iso)] }))
      .toEqual({ when: [{ __type: 'timestamp', value: iso }] });
  });
});

describe('decodeValue', () => {
  test('round-trips every typed value', () => {
    const iso = '2026-12-13T01:02:03.456Z';
    const original = {
      at: Timestamp.fromDate(new Date(iso)),
      geo: new GeoPoint(1, 2),
      raw: Buffer.from('abc'),
      odd: { __type: 'note', x: 1 },
      list: [new Date(iso), 'x'],
    };
    const decoded = decodeValue(JSON.parse(JSON.stringify(encodeValue(original))), fakeDb);
    expect(decoded.at).toBeInstanceOf(Timestamp);
    expect(decoded.at.toDate().toISOString()).toBe(iso);
    expect(decoded.geo).toBeInstanceOf(GeoPoint);
    expect(decoded.geo.latitude).toBe(1);
    expect(Buffer.isBuffer(decoded.raw)).toBe(true);
    expect(decoded.raw.toString()).toBe('abc');
    expect(decoded.odd).toEqual({ __type: 'note', x: 1 });
    expect(decoded.list[0]).toBeInstanceOf(Timestamp);
    expect(decoded.list[1]).toBe('x');
  });

  test('decodes references through db.doc', () => {
    expect(decodeValue({ __type: 'ref', path: 'users/u1' }, fakeDb)).toEqual({ refPath: 'users/u1' });
  });

  test('rejects unknown types and bad timestamps', () => {
    expect(() => decodeValue({ __type: 'weird' }, fakeDb)).toThrow(BackupFormatError);
    expect(() => decodeValue({ __type: 'timestamp', value: 'nope' }, fakeDb)).toThrow(BackupFormatError);
  });
});

describe('decodeValue validation', () => {
  test.each([
    [{ __type: 'geopoint', lat: NaN, lng: 1 }, 'Invalid geopoint'],
    [{ __type: 'geopoint', lat: null, lng: 1 }, 'Invalid geopoint'],
    [{ __type: 'geopoint', lat: 'x', lng: 1 }, 'Invalid geopoint'],
    [{ __type: 'geopoint', lat: 91, lng: 0 }, 'Invalid geopoint'],
    [{ __type: 'geopoint', lat: 0, lng: -181 }, 'Invalid geopoint'],
    [{ __type: 'ref' }, 'Invalid reference "undefined"'],
    [{ __type: 'ref', path: '' }, 'Invalid reference ""'],
    [{ __type: 'ref', path: 'users' }, 'Invalid reference "users"'],
    [{ __type: 'ref', path: 'a/b/c' }, 'Invalid reference "a/b/c"'],
    [{ __type: 'bytes' }, 'Invalid bytes value'],
    [{ __type: 'bytes', base64: 5 }, 'Invalid bytes value'],
  ])('rejects %j', (value, message) => {
    expect(() => decodeValue(value, fakeDb)).toThrow(new BackupFormatError(message));
  });

  test('accepts boundary geopoints and even-segment refs', () => {
    expect(decodeValue({ __type: 'geopoint', lat: -90, lng: 180 }, fakeDb).longitude).toBe(180);
    expect(decodeValue({ __type: 'ref', path: 'a/b/c/d' }, fakeDb)).toEqual({ refPath: 'a/b/c/d' });
  });
});
