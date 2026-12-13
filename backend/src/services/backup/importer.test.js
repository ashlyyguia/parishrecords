const admin = require('firebase-admin');
const { FakeFirestore } = require('./testing/fake_firestore');
const { toGzip } = require('./exporter');
const { parseBackup, planImport, applyImport } = require('./importer');
const { BackupFormatError } = require('./codec');

function backupWith(collections) {
  return { format: 'parishrecord-backup', version: 1, created_at: 'x', project_id: 'p', counts: {}, total: 0, collections };
}

describe('parseBackup', () => {
  const good = backupWith({ users: [] });

  test('reads gzip and plain JSON', () => {
    expect(parseBackup(toGzip(good)).format).toBe('parishrecord-backup');
    expect(parseBackup(Buffer.from(JSON.stringify(good))).version).toBe(1);
  });

  test.each([
    [Buffer.alloc(0), 'The backup file is empty'],
    [Buffer.from('not json'), 'The backup file is not valid JSON'],
    [Buffer.from(JSON.stringify({ format: 'other', version: 1, collections: {} })), 'This is not a Parish Record backup file'],
    [Buffer.from(JSON.stringify({ ...good, version: 2 })), 'Unsupported backup version 2'],
    [Buffer.from(JSON.stringify({ ...good, collections: [] })), 'The backup file has no collections'],
    [Buffer.from([0x1f, 0x8b, 0x00, 0x01]), 'The backup file could not be decompressed'],
  ])('rejects bad input %#', (buf, message) => {
    expect(() => parseBackup(buf)).toThrow(new BackupFormatError(message));
  });

  test('rejects a non-buffer body', () => {
    expect(() => parseBackup({})).toThrow('The backup file is empty');
  });
});

describe('planImport', () => {
  test('counts documents per collection path and skips scheduler state', () => {
    const backup = backupWith({
      users: [{ id: 'u1', data: {} }, { id: 'u2', data: {} }],
      settings: [{ id: 'app', data: {} }, { id: 'backup_state', data: { claimed_date: 'x' } }],
      households: [{ id: 'h1', data: {}, subcollections: { members: [{ id: 'm1', data: {} }] } }],
    });
    expect(planImport(backup, new FakeFirestore())).toEqual({
      counts: { users: 2, settings: 1, households: 1, 'households/h1/members': 1 },
      total: 5,
      skipped: { settings: 1 },
    });
  });

  test.each([
    [{ users: {} }, 'Collection "users" is not a list'],
    [{ users: [{ id: '', data: {} }] }, 'A document in "users" has an invalid id'],
    [{ users: [{ id: 'a/b', data: {} }] }, 'A document in "users" has an invalid id'],
    [{ users: [{ id: 'u1', data: 'x' }] }, 'Document "users/u1" has no data'],
    [{ users: [{ id: 'u1', data: { t: { __type: 'zzz' } } }] }, 'Unknown value type "zzz"'],
    [{ '': [] }, 'Invalid collection id ""'],
    [{ 'a/b': [] }, 'Invalid collection id "a/b"'],
    [{ __name__: [] }, 'Invalid collection id "__name__"'],
    [{ users: [{ id: '.', data: {} }] }, 'A document in "users" has an invalid id'],
    [{ users: [{ id: '..', data: {} }] }, 'A document in "users" has an invalid id'],
    [{ users: [{ id: '__x__', data: {} }] }, 'A document in "users" has an invalid id'],
    [{ users: [{ id: 'u1', data: {}, subcollections: [] }] }, 'Document "users/u1" has invalid subcollections'],
    [{ users: [{ id: 'u1', data: {}, subcollections: 'x' }] }, 'Document "users/u1" has invalid subcollections'],
    [{ users: [{ id: 'u1', data: { g: { __type: 'geopoint', lat: 'a', lng: 1 } } }] }, 'Invalid geopoint'],
  ])('rejects malformed content %#', (collections, message) => {
    expect(() => planImport(backupWith(collections), new FakeFirestore())).toThrow(new BackupFormatError(message));
  });
});

test('planImport skips the whole audit_logs collection and reports it', () => {
  const backup = backupWith({
    audit_logs: [{ id: 'a1', data: { x: 1 } }, { id: 'a2', data: { x: 2 } }],
    users: [{ id: 'u1', data: {} }],
  });
  expect(planImport(backup, new FakeFirestore())).toEqual({
    counts: { users: 1 }, total: 1, skipped: { audit_logs: 2 },
  });
});

describe('parseBackup size cap', () => {
  test('rejects a gzip that inflates past the cap', () => {
    const big = toGzip(backupWith({ users: [{ id: 'u', data: { pad: 'x'.repeat(5000) } }] }));
    expect(() => parseBackup(big, { maxBytes: 100 }))
      .toThrow(new BackupFormatError('The backup file is too large to restore'));
    expect(parseBackup(big).format).toBe('parishrecord-backup');
  });
});

describe('applyImport', () => {
  test('never writes audit_logs', async () => {
    const db = new FakeFirestore({ 'audit_logs/a1': { keep: true } });
    const backup = backupWith({ audit_logs: [{ id: 'a1', data: { keep: false } }], users: [{ id: 'u1', data: {} }] });
    const result = await applyImport(db, backup);
    expect(result.skipped).toEqual({ audit_logs: 1 });
    expect(db.docs.get('audit_logs/a1')).toEqual({ keep: true });
  });

  test('upserts in batches, keeps other docs, decodes values', async () => {
    const db = new FakeFirestore({
      'users/u1': { name: 'Old', extra: true },
      'users/keep': { name: 'Untouched' },
    });
    const backup = backupWith({
      users: [
        { id: 'u1', data: { name: 'New', at: { __type: 'timestamp', value: '2026-01-01T00:00:00.000Z' } } },
        { id: 'u2', data: { name: 'Two' } },
        { id: 'u3', data: { name: 'Three' } },
      ],
      households: [{ id: 'h1', data: { head: 'x' }, subcollections: { members: [{ id: 'm1', data: { n: 1 } }] } }],
      settings: [{ id: 'backup_state', data: { claimed_date: '1999-01-01' } }],
    });

    const result = await applyImport(db, backup, { batchSize: 2 });

    expect(result).toEqual({
      counts: { users: 3, households: 1, 'households/h1/members': 1 },
      total: 5,
      skipped: { settings: 1 },
    });
    expect(db.commits).toEqual([2, 2, 1]);
    expect(db.docs.get('users/u1').name).toBe('New');
    expect(db.docs.get('users/u1').extra).toBeUndefined();
    expect(db.docs.get('users/u1').at).toBeInstanceOf(admin.firestore.Timestamp);
    expect(db.docs.get('users/keep')).toEqual({ name: 'Untouched' });
    expect(db.docs.get('households/h1/members/m1')).toEqual({ n: 1 });
    expect(db.docs.has('settings/backup_state')).toBe(false);
  });

  test('writes nothing when any document is malformed', async () => {
    const db = new FakeFirestore();
    const backup = backupWith({ users: [{ id: 'u1', data: {} }, { id: 'u2', data: { t: { __type: 'zzz' } } }] });
    await expect(applyImport(db, backup)).rejects.toThrow(BackupFormatError);
    expect(db.commits).toEqual([]);
  });
});
