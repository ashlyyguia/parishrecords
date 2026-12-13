const express = require('express');
const request = require('supertest');
const { createParishionerSearchRouter } = require('./parishioner_search');

function fakeDb(docs) {
  const where = jest.fn(() => ({
    get: async () => ({ docs: docs.map((d) => ({ id: d.id, data: () => d })) }),
  }));
  return { collection: jest.fn(() => ({ where })), where };
}

function appWith(user, db) {
  const app = express();
  app.use((req, res, next) => { req.user = user; next(); });
  app.use('/api/finance/parishioners', createParishionerSearchRouter({ getDb: () => db }));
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
});
