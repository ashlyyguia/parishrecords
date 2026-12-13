const zlib = require('zlib');
const { FakeFirestore } = require('./testing/fake_firestore');
const { buildBackup, toGzip, BACKUP_FORMAT, BACKUP_VERSION } = require('./exporter');

const now = new Date('2026-12-12T18:00:00Z');

test('exports every collection, subcollections and counts', async () => {
  const db = new FakeFirestore({
    'users/u1': { name: 'Ana', created: new Date('2026-01-01T00:00:00.000Z') },
    'users/u2': { name: 'Ben' },
    'households/h1': { head: 'Ana' },
    'households/h1/members/m1': { name: 'Kid' },
  });

  const backup = await buildBackup(db, { projectId: 'holyparish', now });

  expect(backup.format).toBe(BACKUP_FORMAT);
  expect(backup.version).toBe(BACKUP_VERSION);
  expect(backup.created_at).toBe('2026-12-12T18:00:00.000Z');
  expect(backup.project_id).toBe('holyparish');
  expect(backup.counts).toEqual({ households: 1, 'households/h1/members': 1, users: 2 });
  expect(backup.total).toBe(4);
  expect(backup.collections.users).toEqual([
    { id: 'u1', data: { name: 'Ana', created: { __type: 'timestamp', value: '2026-01-01T00:00:00.000Z' } } },
    { id: 'u2', data: { name: 'Ben' } },
  ]);
  expect(backup.collections.households).toEqual([
    { id: 'h1', data: { head: 'Ana' }, subcollections: { members: [{ id: 'm1', data: { name: 'Kid' } }] } },
  ]);
});

test('toGzip produces gzip of the JSON', () => {
  const buf = toGzip({ a: 1 });
  expect(buf[0]).toBe(0x1f);
  expect(buf[1]).toBe(0x8b);
  expect(JSON.parse(zlib.gunzipSync(buf).toString('utf8'))).toEqual({ a: 1 });
});
