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
