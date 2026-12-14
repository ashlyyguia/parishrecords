jest.mock('../firebase_admin', () => ({ getAdmin: jest.fn() }));
jest.mock('../middleware/auth', () => ({
  verifyFirebaseToken: (req, res, next) => { req.user = { uid: 'admin1', admin: true }; next(); },
  requireAdmin: (req, res, next) => next(),
}));

const express = require('express');
const request = require('supertest');
const { getAdmin } = require('../firebase_admin');
const router = require('./admin_firestore');

// barangayNames: undefined -> settings/barangays doc missing; array -> doc with that list.
function fakeAdmin({ barangayNames } = {}) {
  const writes = {};
  const auth = {
    getUserByEmail: jest.fn(async () => {
      const e = new Error('not found');
      e.code = 'auth/user-not-found';
      throw e;
    }),
    createUser: jest.fn(async () => ({ uid: 'new1' })),
    setCustomUserClaims: jest.fn(async () => {}),
  };
  const db = {
    collection: jest.fn((name) => ({
      doc: (id) => ({
        get: async () => {
          if (name === 'settings' && id === 'barangays' && barangayNames !== undefined) {
            return { exists: true, data: () => ({ names: barangayNames }) };
          }
          return { exists: false, data: () => undefined };
        },
        set: async (data) => { writes[`${name}/${id}`] = data; },
      }),
      where: () => ({ get: async () => ({ docs: [] }) }),
    })),
  };
  return { admin: { firestore: () => db, auth: () => auth }, auth, writes };
}

function appWith(fake) {
  getAdmin.mockReturnValue(fake.admin);
  const app = express();
  app.use(express.json());
  app.use('/api/admin', router);
  return app;
}

const base = { email: 'new@example.com', displayName: 'New Person', password: 'secret1' };

describe('POST /api/admin/users barangay', () => {
  test('parishioner without barangay is rejected before any account is made', async () => {
    const fake = fakeAdmin({ barangayNames: ['Poblacion'] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: '   ' });
    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: 'Barangay is required' });
    expect(fake.auth.createUser).not.toHaveBeenCalled();
  });

  test('parishioner barangay longer than 100 characters is rejected', async () => {
    const fake = fakeAdmin({ barangayNames: [] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: 'x'.repeat(101) });
    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: 'Barangay is too long' });
    expect(fake.auth.createUser).not.toHaveBeenCalled();
  });

  test('parishioner barangay not on a non-empty list is rejected', async () => {
    const fake = fakeAdmin({ barangayNames: ['Poblacion', 'San Isidro'] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: 'Elsewhere' });
    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: 'Barangay is not on the parish list' });
    expect(fake.auth.createUser).not.toHaveBeenCalled();
  });

  test('parishioner with a listed barangay is created with it', async () => {
    const fake = fakeAdmin({ barangayNames: ['Poblacion', 'San Isidro'] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: ' San Isidro ' });
    expect(res.status).toBe(200);
    expect(fake.writes['users/new1'].barangay).toBe('San Isidro');
    expect(fake.writes['users/new1'].role).toBe('parishioner');
  });

  test('any barangay is accepted when the list is empty', async () => {
    const fake = fakeAdmin({ barangayNames: [] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: 'Typed Barangay' });
    expect(res.status).toBe(200);
    expect(fake.writes['users/new1'].barangay).toBe('Typed Barangay');
  });

  test('any barangay is accepted when settings/barangays is missing', async () => {
    const fake = fakeAdmin();
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'parishioner', barangay: 'Typed Barangay' });
    expect(res.status).toBe(200);
    expect(fake.writes['users/new1'].barangay).toBe('Typed Barangay');
  });

  test('staff never gets a barangay written, even if sent', async () => {
    const fake = fakeAdmin({ barangayNames: ['Poblacion'] });
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'staff', barangay: 'Poblacion' });
    expect(res.status).toBe(200);
    expect(fake.writes['users/new1']).not.toHaveProperty('barangay');
  });
});
