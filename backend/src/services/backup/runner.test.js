const { FakeFirestore } = require('./testing/fake_firestore');
const { runTelegramBackup, toRunView } = require('./runner');

const env = { TELEGRAM_BOT_TOKEN: '123:tok', TELEGRAM_CHAT_ID: '-100' };
const now = new Date('2026-12-12T18:00:00Z');

test('sends the backup, records success and audits', async () => {
  const db = new FakeFirestore({ 'users/u1': { name: 'Ana' }, 'records/r1': { t: 'b' } });
  const fetchImpl = jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ ok: true, result: {} }) }));

  const state = await runTelegramBackup(db, { trigger: 'manual', env, now, fetchImpl, projectId: 'p', user: { uid: 'a1', email: 'a@x', role: 'admin' } });

  expect(state).toMatchObject({ last_status: 'success', last_error: null, last_total: 2, last_trigger: 'manual', last_run_at: '2026-12-12T18:00:00.000Z' });
  expect(state.last_size_bytes).toBeGreaterThan(0);
  const form = fetchImpl.mock.calls[0][1].body;
  expect(form.get('caption')).toBe('Parish backup 2026-12-13 02:00 (Manila) — 2 documents in 2 collections');
  expect(form.get('document').name).toBe('parish-backup-2026-12-13-0200.json.gz');
  expect(db.docs.get('settings/backup_state')).toMatchObject({ last_status: 'success', last_total: 2 });
  expect(db.added).toHaveLength(1);
  expect(db.added[0].path).toBe('audit_logs');
  expect(db.added[0].data).toMatchObject({ user_id: 'a1', action: 'backup_telegram', resource_type: 'backup' });
});

test('records a redacted error when Telegram fails', async () => {
  const db = new FakeFirestore({ 'users/u1': {} });
  const fetchImpl = jest.fn(async () => { throw new Error('boom /bot123:tok/'); });

  const state = await runTelegramBackup(db, { trigger: 'schedule', env, now, fetchImpl });

  expect(state.last_status).toBe('error');
  expect(state.last_error).toContain('Telegram request failed');
  expect(state.last_error).not.toContain('123:tok');
  expect(db.added[0].data.user_id).toBe('system');
});

test('keeps an existing claimed_date when recording', async () => {
  const db = new FakeFirestore({ 'settings/backup_state': { claimed_date: '2026-12-13' } });
  const fetchImpl = jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ ok: true }) }));
  await runTelegramBackup(db, { trigger: 'schedule', env, now, fetchImpl });
  expect(db.docs.get('settings/backup_state').claimed_date).toBe('2026-12-13');
});

test('toRunView maps stored state for the API', () => {
  expect(toRunView(null)).toBeNull();
  expect(toRunView({ claimed_date: 'x' })).toBeNull();
  expect(toRunView({ last_run_at: 'T', last_trigger: 'manual', last_status: 'error', last_error: 'e', last_total: null, last_size_bytes: null }))
    .toEqual({ at: 'T', trigger: 'manual', status: 'error', error: 'e', total: null, sizeBytes: null });
});

test('a Firestore quota error is recorded as a plain message', async () => {
  const db = new FakeFirestore();
  db.listCollections = async () => {
    throw Object.assign(new Error('Total timeout ... 8 RESOURCE_EXHAUSTED: Quota exceeded.'), { code: 4 });
  };
  const state = await runTelegramBackup(db, { trigger: 'manual', env, now, fetchImpl: jest.fn() });
  expect(state.last_status).toBe('error');
  expect(state.last_error).toMatch(/^Firestore's daily read limit has been reached/);
});
