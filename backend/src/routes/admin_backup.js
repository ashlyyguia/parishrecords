const express = require('express');

const { getAdmin } = require('../firebase_admin');
const { requireAdmin } = require('../middleware/auth');
const { BackupFormatError } = require('../services/backup/codec');
const { buildBackup, toGzip } = require('../services/backup/exporter');
const { parseBackup, planImport, applyImport } = require('../services/backup/importer');
const { backupFilename } = require('../services/backup/time');
const { telegramConfigured } = require('../services/backup/telegram');
const { normalizeBackupTime } = require('../services/backup/schedule');
const { runTelegramBackup, toRunView } = require('../services/backup/runner');
const { writeBackupAudit } = require('../services/backup/audit');
const { QUOTA_MESSAGE, isQuotaError } = require('../services/backup/quota');

function defaultProjectId() {
  try {
    return process.env.FIREBASE_PROJECT_ID || getAdmin().app().options.projectId || null;
  } catch (_) {
    return process.env.FIREBASE_PROJECT_ID || null;
  }
}

function sendFailure(res, err, label, fallback) {
  if (isQuotaError(err)) {
    console.error(`${label}: Firestore quota exceeded`);
    return res.status(503).json({ error: QUOTA_MESSAGE });
  }
  console.error(`${label}:`, err && err.message ? err.message : err);
  return res.status(500).json({ error: fallback });
}

/**
 * Admin-only full-database backup endpoints. Mount BEFORE the global JSON
 * parser: import reads the raw file bytes (up to 50 MB).
 */
function createBackupRouter({
  getDb = () => getAdmin().firestore(),
  env = process.env,
  fetchImpl,
  getProjectId = defaultProjectId,
  now = () => new Date(),
} = {}) {
  const router = express.Router();
  router.use(requireAdmin);

  router.get('/export', async (req, res) => {
    try {
      const db = getDb();
      const at = now();
      const backup = await buildBackup(db, { projectId: getProjectId(), now: at });
      const buffer = toGzip(backup);
      await writeBackupAudit(db, {
        user: req.user,
        action: 'backup_export',
        details: `Exported ${backup.total} documents`,
        values: { total: backup.total, counts: backup.counts },
        req,
      });
      res.set('Content-Type', 'application/gzip');
      res.set('Content-Disposition', `attachment; filename="${backupFilename(at)}"`);
      res.set('Access-Control-Expose-Headers', 'Content-Disposition');
      return res.send(buffer);
    } catch (err) {
      return sendFailure(res, err, 'Backup export error', 'Failed to export backup');
    }
  });

  router.post('/import', express.raw({ type: () => true, limit: '50mb' }), async (req, res) => {
    const dryRun = req.query.dryRun !== 'false';
    try {
      const backup = parseBackup(req.body);
      const db = getDb();
      if (dryRun) {
        const { counts, total, skipped } = planImport(backup, db);
        return res.json({ dryRun: true, counts, total, skipped });
      }
      const { counts, total, skipped } = await applyImport(db, backup);
      await writeBackupAudit(db, {
        user: req.user,
        action: 'backup_import',
        details: `Imported ${total} documents`,
        values: { total, counts, skipped },
        req,
      });
      return res.json({ dryRun: false, counts, total, skipped });
    } catch (err) {
      if (err instanceof BackupFormatError) return res.status(400).json({ error: err.message });
      return sendFailure(res, err, 'Backup import error', 'Failed to import backup');
    }
  });

  router.post('/telegram', async (req, res) => {
    if (!telegramConfigured(env)) return res.status(409).json({ error: 'Telegram is not configured' });
    try {
      const state = await runTelegramBackup(getDb(), {
        trigger: 'manual', env, now: now(), fetchImpl, projectId: getProjectId(), user: req.user,
      });
      const run = toRunView(state);
      if (state.last_status !== 'success') return res.status(502).json({ error: state.last_error, run });
      return res.json(run);
    } catch (err) {
      return sendFailure(res, err, 'Backup telegram error', 'Failed to send backup');
    }
  });

  router.get('/status', async (req, res) => {
    try {
      const db = getDb();
      const [settingsSnap, stateSnap] = await Promise.all([
        db.collection('settings').doc('app').get(),
        db.collection('settings').doc('backup_state').get(),
      ]);
      const settings = settingsSnap.exists ? settingsSnap.data() || {} : {};
      return res.json({
        telegramConfigured: telegramConfigured(env),
        autoBackup: settings.auto_backup === true || settings.autoBackup === true,
        backupTime: normalizeBackupTime(settings.backup_time),
        lastRun: toRunView(stateSnap.exists ? stateSnap.data() : null),
      });
    } catch (err) {
      return sendFailure(res, err, 'Backup status error', 'Failed to load backup status');
    }
  });

  return router;
}

module.exports = { createBackupRouter };
