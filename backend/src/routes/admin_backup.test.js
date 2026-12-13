const express = require('express');
const request = require('supertest');
const { createBackupRouter } = require('./admin_backup');
const { FakeFirestore } = require('../services/backup/testing/fake_firestore');
const { toGzip } = require('../services/backup/exporter');
const { parseBackup } = require('../services/backup/importer');

const env = { TELEGRAM_BOT_TOKEN: '123:tok', TELEGRAM_CHAT_ID: '-100777' };
const fixedNow = () => new Date('2026-12-12T18:00:00Z');
const admin = { uid: 'a1', email: 'a@x', role: 'admin' };

function appWith(user, db, opts = {}) {
  const app = express();
  app.use((req, res, next) => { req.user = user; next(); });
  app.use('/api/admin/backup', createBackupRouter({
    getDb: () => db, env, now: fixedNow, getProjectId: () => 'holyparish', ...opts,
  }));
  return app;
}

const backupFile = (collections) => toGzip({
  format: 'parishrecord-backup', version: 1, created_at: 'x', project_id: 'p', counts: {}, total: 0, collections,
});

test('non-admins are refused', async () => {
  const res = await request(appWith({ uid: 's1', role: 'staff' }, new FakeFirestore())).get('/api/admin/backup/status');
  expect(res.status).toBe(403);
  expect(res.body).toEqual({ error: 'Admin access required' });
});

test('export downloads a gzip backup and audits it', async () => {
  const db = new FakeFirestore({ 'users/u1': { name: 'Ana' } });
  const res = await request(appWith(admin, db)).get('/api/admin/backup/export').buffer(true).parse((r, cb) => {
    const chunks = [];
    r.on('data', (c) => chunks.push(c));
    r.on('end', () => cb(null, Buffer.concat(chunks)));
  });
  expect(res.status).toBe(200);
  expect(res.headers['content-type']).toMatch(/application\/gzip/);
  expect(res.headers['content-disposition']).toBe('attachment; filename="parish-backup-2026-12-13-0200.json.gz"');
  expect(res.headers['access-control-expose-headers']).toBe('Content-Disposition');
  const backup = parseBackup(res.body);
  expect(backup.total).toBe(1);
  expect(backup.project_id).toBe('holyparish');
  expect(db.added.map((a) => a.data.action)).toEqual(['backup_export']);
});

test('import dry run counts without writing', async () => {
  const db = new FakeFirestore();
  const res = await request(appWith(admin, db))
    .post('/api/admin/backup/import?dryRun=true')
    .set('Content-Type', 'application/gzip')
    .send(backupFile({ users: [{ id: 'u9', data: { name: 'Z' } }] }));
  expect(res.status).toBe(200);
  expect(res.body).toEqual({ dryRun: true, counts: { users: 1 }, total: 1, skipped: {} });
  expect(db.docs.size).toBe(0);
});

test('import without dryRun=false is a dry run', async () => {
  const db = new FakeFirestore();
  const res = await request(appWith(admin, db))
    .post('/api/admin/backup/import')
    .set('Content-Type', 'application/octet-stream')
    .send(backupFile({ users: [{ id: 'u9', data: {} }] }));
  expect(res.body.dryRun).toBe(true);
  expect(db.docs.size).toBe(0);
});

test('import dryRun=false writes and audits', async () => {
  const db = new FakeFirestore();
  const res = await request(appWith(admin, db))
    .post('/api/admin/backup/import?dryRun=false')
    .set('Content-Type', 'application/gzip')
    .send(backupFile({ users: [{ id: 'u9', data: { name: 'Z' } }] }));
  expect(res.status).toBe(200);
  expect(res.body).toEqual({ dryRun: false, counts: { users: 1 }, total: 1, skipped: {} });
  expect(db.docs.get('users/u9')).toEqual({ name: 'Z' });
  expect(db.added.map((a) => a.data.action)).toEqual(['backup_import']);
});

test('import rejects a bad file with a readable message', async () => {
  const res = await request(appWith(admin, new FakeFirestore()))
    .post('/api/admin/backup/import?dryRun=false')
    .set('Content-Type', 'application/json')
    .send(Buffer.from(JSON.stringify({ hello: 1 })));
  expect(res.status).toBe(400);
  expect(res.body).toEqual({ error: 'This is not a Parish Record backup file' });
});

test('telegram send is 409 when not configured', async () => {
  const res = await request(appWith(admin, new FakeFirestore(), { env: {} })).post('/api/admin/backup/telegram');
  expect(res.status).toBe(409);
  expect(res.body).toEqual({ error: 'Telegram is not configured' });
});

test('telegram send returns the run on success', async () => {
  const fetchImpl = jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ ok: true }) }));
  const res = await request(appWith(admin, new FakeFirestore({ 'users/u1': {} }), { fetchImpl })).post('/api/admin/backup/telegram');
  expect(res.status).toBe(200);
  expect(res.body).toMatchObject({ at: '2026-12-12T18:00:00.000Z', trigger: 'manual', status: 'success', total: 1 });
});

test('telegram send is 502 with the error on failure', async () => {
  const fetchImpl = jest.fn(async () => ({ ok: false, status: 400, json: async () => ({ ok: false, description: 'chat not found' }) }));
  const res = await request(appWith(admin, new FakeFirestore(), { fetchImpl })).post('/api/admin/backup/telegram');
  expect(res.status).toBe(502);
  expect(res.body.error).toBe('Telegram rejected the backup: chat not found');
  expect(res.body.run.status).toBe('error');
});

test('status reports settings and last run without secrets', async () => {
  const db = new FakeFirestore({
    'settings/app': { auto_backup: true, backup_time: '05:15' },
    'settings/backup_state': { claimed_date: '2026-12-13', last_run_at: 'T', last_trigger: 'schedule', last_status: 'success', last_error: null, last_total: 9, last_size_bytes: 100 },
  });
  const res = await request(appWith(admin, db)).get('/api/admin/backup/status');
  expect(res.status).toBe(200);
  expect(res.body).toEqual({
    telegramConfigured: true,
    autoBackup: true,
    backupTime: '05:15',
    lastRun: { at: 'T', trigger: 'schedule', status: 'success', error: null, total: 9, sizeBytes: 100 },
  });
  const text = JSON.stringify(res.body);
  expect(text).not.toContain('123:tok');
  expect(text).not.toContain('-100777');
});

test('status defaults when nothing is stored', async () => {
  const res = await request(appWith(admin, new FakeFirestore(), { env: {} })).get('/api/admin/backup/status');
  expect(res.body).toEqual({ telegramConfigured: false, autoBackup: false, backupTime: '02:00', lastRun: null });
});

test('import reports skipped audit_logs in dry run and real run', async () => {
  const db = new FakeFirestore({ 'audit_logs/a1': { keep: true } });
  const file = backupFile({ audit_logs: [{ id: 'a1', data: { keep: false } }], users: [{ id: 'u9', data: {} }] });
  const dry = await request(appWith(admin, db)).post('/api/admin/backup/import?dryRun=true')
    .set('Content-Type', 'application/gzip').send(file);
  expect(dry.body.skipped).toEqual({ audit_logs: 1 });
  const real = await request(appWith(admin, db)).post('/api/admin/backup/import?dryRun=false')
    .set('Content-Type', 'application/gzip').send(file);
  expect(real.body).toEqual({ dryRun: false, counts: { users: 1 }, total: 1, skipped: { audit_logs: 1 } });
  expect(db.docs.get('audit_logs/a1')).toEqual({ keep: true });
});

test('dry run rejects invalid ids with 400', async () => {
  const res = await request(appWith(admin, new FakeFirestore())).post('/api/admin/backup/import?dryRun=true')
    .set('Content-Type', 'application/gzip').send(backupFile({ users: [{ id: '..', data: {} }] }));
  expect(res.status).toBe(400);
});

test('a Firestore quota error is reported plainly as 503', async () => {
  const quota = Object.assign(new Error('8 RESOURCE_EXHAUSTED: Quota exceeded.'), { code: 8 });
  const db = new FakeFirestore();
  db.collection = () => { throw quota; };
  db.listCollections = async () => { throw quota; };
  const app = appWith(admin, db);
  for (const res of [
    await request(app).get('/api/admin/backup/status'),
    await request(app).get('/api/admin/backup/export'),
    await request(app).post('/api/admin/backup/telegram'),
  ]) {
    expect(res.status).toBe(503);
    expect(res.body.error).toMatch(/daily read limit/);
  }
});
