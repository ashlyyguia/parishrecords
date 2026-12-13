const { FakeFirestore } = require('./testing/fake_firestore');
const { tick, startBackupScheduler } = require('./scheduler');

const env = { TELEGRAM_BOT_TOKEN: '123:tok', TELEGRAM_CHAT_ID: '-100' };
const at0200 = new Date('2026-12-12T18:00:00Z'); // 02:00 Manila, Dec 13
const okFetch = () => jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ ok: true }) }));

test('runs once when due, then is already claimed', async () => {
  const db = new FakeFirestore({ 'settings/app': { auto_backup: true, backup_time: '02:00' }, 'users/u1': {} });
  const fetchImpl = okFetch();

  expect(await tick({ db, env, now: at0200, fetchImpl })).toBe('ran');
  expect(db.docs.get('settings/backup_state')).toMatchObject({ claimed_date: '2026-12-13', last_status: 'success', last_trigger: 'schedule' });
  expect(await tick({ db, env, now: new Date(at0200.getTime() + 60000), fetchImpl })).toBe('not_due');
  expect(fetchImpl).toHaveBeenCalledTimes(1);
});

test('a second instance that lost the claim race does not send', async () => {
  const db = new FakeFirestore({ 'settings/app': { auto_backup: true, backup_time: '02:00' } });
  const fetchImpl = okFetch();
  const realGet = db.collection('settings').doc('backup_state');
  // Simulate: our read saw no claim, but another instance claimed before our transaction.
  const origRun = db.runTransaction.bind(db);
  db.runTransaction = async (fn) => {
    await realGet.set({ claimed_date: '2026-12-13' }, { merge: true });
    return origRun(fn);
  };
  expect(await tick({ db, env, now: at0200, fetchImpl })).toBe('already_claimed');
  expect(fetchImpl).not.toHaveBeenCalled();
});

test('idle when off, early, or Telegram missing', async () => {
  const fetchImpl = okFetch();
  const off = new FakeFirestore({ 'settings/app': { auto_backup: false, backup_time: '02:00' } });
  expect(await tick({ db: off, env, now: at0200, fetchImpl })).toBe('not_due');
  const early = new FakeFirestore({ 'settings/app': { auto_backup: true, backup_time: '03:00' } });
  expect(await tick({ db: early, env, now: at0200, fetchImpl })).toBe('not_due');
  const empty = new FakeFirestore();
  expect(await tick({ db: empty, env, now: at0200, fetchImpl })).toBe('not_due');
  expect(await tick({ db: off, env: {}, now: at0200, fetchImpl })).toBe('not_configured');
  expect(fetchImpl).not.toHaveBeenCalled();
});

test('a failed scheduled run keeps the claim (no retry storm)', async () => {
  const db = new FakeFirestore({ 'settings/app': { auto_backup: true, backup_time: '02:00' } });
  const fetchImpl = jest.fn(async () => ({ ok: false, status: 400, json: async () => ({ ok: false, description: 'nope' }) }));
  expect(await tick({ db, env, now: at0200, fetchImpl })).toBe('ran');
  expect(db.docs.get('settings/backup_state')).toMatchObject({ claimed_date: '2026-12-13', last_status: 'error' });
  expect(await tick({ db, env, now: at0200, fetchImpl })).toBe('not_due');
  expect(fetchImpl).toHaveBeenCalledTimes(1);
});

test('startBackupScheduler does nothing without Telegram config', () => {
  const logger = { log: jest.fn(), error: jest.fn() };
  expect(startBackupScheduler({ getDb: () => new FakeFirestore(), env: {}, logger })).toBeNull();
  expect(logger.log).toHaveBeenCalledWith('[backup] Telegram not configured; automatic backups are off');
});

test('startBackupScheduler ticks on an interval', () => {
  jest.useFakeTimers();
  try {
    const getDb = jest.fn(() => new FakeFirestore());
    const logger = { log: jest.fn(), error: jest.fn() };
    const handle = startBackupScheduler({ getDb, env, intervalMs: 1000, logger });
    expect(handle).not.toBeNull();
    expect(getDb).toHaveBeenCalledTimes(1); // immediate first tick
    jest.advanceTimersByTime(1000);
    clearInterval(handle);
  } finally {
    jest.useRealTimers();
  }
});

function countingDb(seed) {
  const db = new FakeFirestore(seed);
  db.reads = 0;
  const realCollection = db.collection.bind(db);
  db.collection = (name) => {
    const col = realCollection(name);
    const realDoc = col.doc.bind(col);
    col.doc = (id) => {
      const ref = realDoc(id);
      const realGet = ref.get.bind(ref);
      ref.get = async () => { db.reads += 1; return realGet(); };
      return ref;
    };
    return col;
  };
  return db;
}

test('before the backup time only settings/app is read', async () => {
  const db = countingDb({ 'settings/app': { auto_backup: true, backup_time: '03:00' } });
  expect(await tick({ db, env, now: at0200, fetchImpl: okFetch(), memo: {} })).toBe('not_due');
  expect(db.reads).toBe(1);
});

test('once today is done, later ticks that day read nothing', async () => {
  const db = countingDb({ 'settings/app': { auto_backup: true, backup_time: '02:00' } });
  const memo = {};
  const fetchImpl = okFetch();
  expect(await tick({ db, env, now: at0200, fetchImpl, memo })).toBe('ran');
  db.reads = 0;
  expect(await tick({ db, env, now: new Date(at0200.getTime() + 3600000), fetchImpl, memo })).toBe('not_due');
  expect(db.reads).toBe(0);
  // Next Manila day it checks again.
  const nextDay = new Date(at0200.getTime() + 24 * 3600000);
  expect(await tick({ db, env, now: nextDay, fetchImpl, memo })).toBe('ran');
  expect(fetchImpl).toHaveBeenCalledTimes(2);
});

test('the scheduler checks every 5 minutes by default', async () => {
  jest.useFakeTimers();
  try {
    const getDb = jest.fn(() => new FakeFirestore());
    const handle = startBackupScheduler({ getDb, env, logger: { log: jest.fn(), error: jest.fn() } });
    await jest.advanceTimersByTimeAsync(4 * 60000);
    expect(getDb).toHaveBeenCalledTimes(1);
    await jest.advanceTimersByTimeAsync(60000);
    expect(getDb).toHaveBeenCalledTimes(2);
    clearInterval(handle);
  } finally {
    jest.useRealTimers();
  }
});
