const express = require('express');
const request = require('supertest');
const { createParishionerSearchRouter } = require('./parishioner_search');

function fakeDb(docs) {
  const where = jest.fn(() => ({
    get: async () => ({ docs: docs.map((d) => ({ id: d.id, data: () => d })) }),
  }));
  return { collection: jest.fn(() => ({ where })), where };
}

function appWith(user, db, opts = {}) {
  const app = express();
  app.use((req, res, next) => { req.user = user; next(); });
  app.use('/api/finance/parishioners', createParishionerSearchRouter({ getDb: () => db, ...opts }));
  return app;
}

const docs = [
  { id: 'u1', displayName: 'Maria Santos', email: 'maria@example.com', role: 'parishioner' },
  { id: 'u2', displayName: 'Pedro Cruz', email: 'pedro@example.com', role: 'parishioner' },
];

describe('GET /api/finance/parishioners', () => {
  test('finance gets matches with minimal fields', async () => {
    const db = fakeDb(docs);
    const res = await request(appWith({ uid: 'f1', role: 'finance' }, db))
      .get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(200);
    expect(res.body).toEqual([
      { id: 'u1', displayName: 'Maria Santos', email: 'maria@example.com' },
    ]);
    expect(db.where).toHaveBeenCalledWith('role', '==', 'parishioner');
  });

  test('admin (claim) is allowed', async () => {
    const res = await request(appWith({ uid: 'a1', admin: true }, fakeDb(docs)))
      .get('/api/finance/parishioners?q=pedro');
    expect(res.status).toBe(200);
    expect(res.body.map((u) => u.id)).toEqual(['u2']);
  });

  test('parishioner is forbidden', async () => {
    const res = await request(appWith({ uid: 'p1', role: 'parishioner' }, fakeDb(docs)))
      .get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(403);
    expect(res.body).toEqual({ error: 'Finance access required' });
  });

  test('short query is rejected without reading Firestore', async () => {
    const db = fakeDb(docs);
    const res = await request(appWith({ uid: 'f1', role: 'finance' }, db))
      .get('/api/finance/parishioners?q=%20m%20');
    expect(res.status).toBe(400);
    expect(db.collection).not.toHaveBeenCalled();
  });

  test('Firestore failure returns 500', async () => {
    const db = { collection: () => ({ where: () => ({ get: async () => { throw new Error('boom'); } }) }) };
    const res = await request(appWith({ uid: 'f1', role: 'finance' }, db))
      .get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(500);
    expect(res.body).toEqual({ error: 'Failed to search parishioners' });
  });

  const quotaErr = () => Object.assign(new Error('8 RESOURCE_EXHAUSTED: Quota exceeded.'), { code: 8 });

  test('Firestore quota exhaustion returns 503 with the reset time', async () => {
    const db = { collection: () => ({ where: () => ({ get: async () => { throw quotaErr(); } }) }) };
    const res = await request(appWith({ uid: 'f1', role: 'finance' }, db))
      .get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(503);
    expect(res.body.error).toMatch(/daily read limit/);
  });

  test('role lookup lost to quota returns 503, not 403', async () => {
    const res = await request(appWith({ uid: 'f1', role: null, roleLookupError: 'quota' }, fakeDb(docs)))
      .get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(503);
    expect(res.body.error).toMatch(/daily read limit/);
  });

  test('repeat searches reuse the cached list until it expires', async () => {
    let t = 0;
    const db = fakeDb(docs);
    const app = appWith({ uid: 'f1', role: 'finance' }, db, { cacheTtlMs: 1000, now: () => t });

    await request(app).get('/api/finance/parishioners?q=mar');
    const second = await request(app).get('/api/finance/parishioners?q=pedro');
    expect(second.body.map((u) => u.id)).toEqual(['u2']);
    expect(db.where).toHaveBeenCalledTimes(1);

    t = 1001;
    await request(app).get('/api/finance/parishioners?q=mar');
    expect(db.where).toHaveBeenCalledTimes(2);
  });

  test('a failed load is not cached', async () => {
    let fail = true;
    const where = jest.fn(() => ({
      get: async () => {
        if (fail) throw new Error('boom');
        return { docs: docs.map((d) => ({ id: d.id, data: () => d })) };
      },
    }));
    const app = appWith({ uid: 'f1', role: 'finance' }, { collection: () => ({ where }) });

    expect((await request(app).get('/api/finance/parishioners?q=mar')).status).toBe(500);
    fail = false;
    const res = await request(app).get('/api/finance/parishioners?q=mar');
    expect(res.status).toBe(200);
    expect(res.body.map((u) => u.id)).toEqual(['u1']);
  });
});
