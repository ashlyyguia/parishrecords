const { manilaParts } = require('./time');

const DEFAULT_BACKUP_TIME = '02:00';
const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;

function normalizeBackupTime(value) {
  return typeof value === 'string' && TIME_RE.test(value) ? value : DEFAULT_BACKUP_TIME;
}

/** True when today's (Manila) automatic backup should run now. */
function isDue({ now, autoBackup, backupTime, claimedDate }) {
  if (!autoBackup) return false;
  const { date, time } = manilaParts(now);
  if (claimedDate === date) return false;
  return time >= normalizeBackupTime(backupTime);
}

module.exports = { isDue, normalizeBackupTime, DEFAULT_BACKUP_TIME };
