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
  expect(backup.counts).toEqual({ households: 1, 'households/*/members': 1, users: 2 });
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

test('looks up subcollections for many documents in parallel, keeping order', async () => {
  const initial = {};
  for (let i = 0; i < 40; i++) initial[`users/u${String(i).padStart(2, '0')}`] = { n: i };
  const db = new FakeFirestore(initial);

  // Slow down each per-document subcollection lookup and record overlap.
  let inFlight = 0;
  let maxInFlight = 0;
  const realChild = db.childCollections.bind(db);
  db.childCollections = (prefix) => {
    if (!prefix) return realChild(prefix);
    inFlight += 1;
    maxInFlight = Math.max(maxInFlight, inFlight);
    return new Promise((resolve) => setTimeout(() => {
      inFlight -= 1;
      resolve(realChild(prefix));
    }, 5));
  };

  const backup = await buildBackup(db, { now });

  expect(maxInFlight).toBeGreaterThan(1);
  expect(maxInFlight).toBeLessThanOrEqual(32);
  expect(backup.collections.users.map((e) => e.id)).toEqual(
    Object.keys(initial).map((p) => p.split('/')[1]),
  );
  expect(backup.total).toBe(40);
});

test('counts subcollections per collection group, not per parent document', async () => {
  const db = new FakeFirestore({
    'notifications/n1': {},
    'notifications/n2': {},
    'notifications/n1/user_state/a': {},
    'notifications/n1/user_state/b': {},
    'notifications/n2/user_state/c': {},
  });
  const backup = await buildBackup(db, { now });
  expect(backup.counts).toEqual({ notifications: 2, 'notifications/*/user_state': 3 });
  expect(backup.total).toBe(5);
});
