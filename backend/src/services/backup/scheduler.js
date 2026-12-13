const { isDue } = require('./schedule');
const { manilaParts } = require('./time');
const { telegramConfigured } = require('./telegram');
const { runTelegramBackup } = require('./runner');

// Marks today as taken inside a transaction so only one run per Manila day
// happens, even across restarts or several server instances.
async function claimToday(db, today) {
  const ref = db.collection('settings').doc('backup_state');
  return db.runTransaction(async (t) => {
    const snap = await t.get(ref);
    if (snap.exists && (snap.data() || {}).claimed_date === today) return false;
    t.set(ref, { claimed_date: today }, { merge: true });
    return true;
  });
}

// Firestore reads count against a daily quota, so a tick reads as little as
// it can: nothing once this instance knows today's backup is taken (`memo`),
// otherwise settings/app first and backup_state only when the time has come.
async function tick({ db, env = process.env, now = new Date(), fetchImpl, projectId = null, memo = {} }) {
  if (!telegramConfigured(env)) return 'not_configured';
  const today = manilaParts(now).date;
  if (memo.doneDate === today) return 'not_due';

  const settingsSnap = await db.collection('settings').doc('app').get();
  const settings = settingsSnap.exists ? settingsSnap.data() || {} : {};
  const autoBackup = settings.auto_backup === true || settings.autoBackup === true;
  if (!isDue({ now, autoBackup, backupTime: settings.backup_time, claimedDate: null })) return 'not_due';

  const stateSnap = await db.collection('settings').doc('backup_state').get();
  const state = stateSnap.exists ? stateSnap.data() || {} : {};
  if (state.claimed_date === today) {
    memo.doneDate = today;
    return 'not_due';
  }
  if (!(await claimToday(db, today))) {
    memo.doneDate = today;
    return 'already_claimed';
  }
  memo.doneDate = today;
  await runTelegramBackup(db, { trigger: 'schedule', env, now, fetchImpl, projectId });
  return 'ran';
}

const DEFAULT_INTERVAL_MS = 5 * 60000;

function startBackupScheduler({ getDb, env = process.env, intervalMs = DEFAULT_INTERVAL_MS, projectId = null, logger = console }) {
  if (!telegramConfigured(env)) {
    logger.log('[backup] Telegram not configured; automatic backups are off');
    return null;
  }
  let running = false;
  const memo = {};
  const run = async () => {
    if (running) return;
    running = true;
    try {
      await tick({ db: getDb(), env, projectId, memo });
    } catch (err) {
      logger.error('[backup] scheduler tick failed:', err && err.message ? err.message : err);
    } finally {
      running = false;
    }
  };
  const handle = setInterval(run, intervalMs);
  if (handle.unref) handle.unref();
  logger.log('[backup] automatic Telegram backup scheduler started');
  run();
  return handle;
}

module.exports = { tick, startBackupScheduler };
