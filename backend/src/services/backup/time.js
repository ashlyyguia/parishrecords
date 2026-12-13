const MANILA_OFFSET_MS = 8 * 60 * 60 * 1000;

const pad = (n) => String(n).padStart(2, '0');

/** Manila (UTC+8, no DST) calendar date and HH:mm for an instant. */
function manilaParts(now) {
  const d = new Date(now.getTime() + MANILA_OFFSET_MS);
  return {
    date: `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`,
    time: `${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`,
  };
}

function backupFilename(now) {
  const { date, time } = manilaParts(now);
  return `parish-backup-${date}-${time.replace(':', '')}.json.gz`;
}

module.exports = { manilaParts, backupFilename };
