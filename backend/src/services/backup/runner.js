const { buildBackup, toGzip } = require('./exporter');
const { backupFilename, manilaParts } = require('./time');
const { sendDocument, redact } = require('./telegram');
const { writeBackupAudit } = require('./audit');
const { QUOTA_MESSAGE, isQuotaError } = require('./quota');

/** Builds a backup, sends it to Telegram, and records the outcome in settings/backup_state. */
async function runTelegramBackup(db, { trigger, env = process.env, now = new Date(), fetchImpl, projectId = null, user = null }) {
  const token = env.TELEGRAM_BOT_TOKEN;
  let outcome;
  try {
    const backup = await buildBackup(db, { projectId, now });
    const buffer = toGzip(backup);
    const { date, time } = manilaParts(now);
    const collections = Object.keys(backup.collections).length;
    await sendDocument({
      token,
      chatId: env.TELEGRAM_CHAT_ID,
      filename: backupFilename(now),
      buffer,
      caption: `Parish backup ${date} ${time} (Manila) — ${backup.total} documents in ${collections} collections`,
      fetchImpl,
    });
    outcome = { last_status: 'success', last_error: null, last_total: backup.total, last_size_bytes: buffer.length };
  } catch (err) {
    outcome = {
      last_status: 'error',
      last_error: isQuotaError(err)
        ? QUOTA_MESSAGE
        : redact(err && err.message ? err.message : String(err), token),
      last_total: null,
      last_size_bytes: null,
    };
  }
  const state = { ...outcome, last_run_at: now.toISOString(), last_trigger: trigger };
  await db.collection('settings').doc('backup_state').set(state, { merge: true });
  await writeBackupAudit(db, {
    user,
    action: 'backup_telegram',
    details: `${trigger === 'schedule' ? 'Scheduled' : 'Manual'} Telegram backup: ${state.last_status}`,
    values: state,
  });
  return state;
}

/** The last run as the API shows it, or null if no run is recorded. */
function toRunView(state) {
  if (!state || !state.last_run_at) return null;
  return {
    at: state.last_run_at,
    trigger: state.last_trigger || null,
    status: state.last_status || null,
    error: state.last_error || null,
    total: state.last_total ?? null,
    sizeBytes: state.last_size_bytes ?? null,
  };
}

module.exports = { runTelegramBackup, toRunView };
