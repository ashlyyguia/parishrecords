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

async function tick({ db, env = process.env, now = new Date(), fetchImpl, projectId = null }) {
  if (!telegramConfigured(env)) return 'not_configured';
  const [settingsSnap, stateSnap] = await Promise.all([
    db.collection('settings').doc('app').get(),
    db.collection('settings').doc('backup_state').get(),
  ]);
  const settings = settingsSnap.exists ? settingsSnap.data() || {} : {};
  const state = stateSnap.exists ? stateSnap.data() || {} : {};
  const autoBackup = settings.auto_backup === true || settings.autoBackup === true;
  if (!isDue({ now, autoBackup, backupTime: settings.backup_time, claimedDate: state.claimed_date })) {
    return 'not_due';
  }
  if (!(await claimToday(db, manilaParts(now).date))) return 'already_claimed';
  await runTelegramBackup(db, { trigger: 'schedule', env, now, fetchImpl, projectId });
  return 'ran';
}

function startBackupScheduler({ getDb, env = process.env, intervalMs = 60000, projectId = null, logger = console }) {
  if (!telegramConfigured(env)) {
    logger.log('[backup] Telegram not configured; automatic backups are off');
    return null;
  }
  let running = false;
  const run = async () => {
    if (running) return;
    running = true;
    try {
      await tick({ db: getDb(), env, projectId });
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
