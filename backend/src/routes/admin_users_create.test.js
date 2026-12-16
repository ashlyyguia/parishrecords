jest.mock('../firebase_admin', () => ({ getAdmin: jest.fn() }));
jest.mock('../services/email', () => ({
  sendChapelPresidentWelcomeEmail: jest.fn(async () => ({ sent: true, transport: 'smtp' })),
}));
jest.mock('../middleware/auth', () => ({
  verifyFirebaseToken: (req, res, next) => { req.user = { uid: 'admin1', admin: true }; next(); },
  requireAdmin: (req, res, next) => next(),
}));

const express = require('express');
const request = require('supertest');
const { getAdmin } = require('../firebase_admin');
const router = require('./admin_firestore');
const emailService = require('../services/email');

// barangayNames: undefined -> settings/barangays doc missing; array -> doc with that list.
function fakeAdmin({ barangayNames, failMergeWrite } = {}) {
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
        set: async (data, opts) => {
          if (failMergeWrite && opts && opts.merge) throw new Error('write failed');
          const key = `${name}/${id}`;
          writes[key] = opts && opts.merge ? { ...(writes[key] || {}), ...data } : data;
        },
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

describe('POST /api/admin/users chapel president welcome email', () => {
  beforeEach(() => {
    emailService.sendChapelPresidentWelcomeEmail.mockReset();
    emailService.sendChapelPresidentWelcomeEmail.mockResolvedValue({ sent: true, transport: 'smtp' });
  });

  test('sends the welcome email with the barangay and records it', async () => {
    const fake = fakeAdmin();
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'chapel_president', assignedBarangays: ['Poblacion'] });
    expect(res.status).toBe(200);
    expect(emailService.sendChapelPresidentWelcomeEmail)
      .toHaveBeenCalledWith('new@example.com', 'New Person', 'Poblacion');
    expect(res.body.welcomeEmail).toEqual({ sent: true, transport: 'smtp' });
    expect(fake.writes['users/new1'].role).toBe('chapel_president');
    expect(typeof fake.writes['users/new1'].welcome_email_sent_at).toBe('string');
  });

  test('still creates the user when the email throws', async () => {
    emailService.sendChapelPresidentWelcomeEmail.mockRejectedValue(new Error('smtp down'));
    const spy = jest.spyOn(console, 'error').mockImplementation(() => {});
    try {
      const fake = fakeAdmin();
      const res = await request(appWith(fake))
        .post('/api/admin/users')
        .send({ ...base, role: 'chapel_president', assignedBarangays: ['Poblacion'] });
      expect(res.status).toBe(200);
      expect(res.body.success).toBe(true);
      expect(res.body.welcomeEmail).toEqual({ sent: false, transport: null });
      expect(fake.writes['users/new1']).not.toHaveProperty('welcome_email_sent_at');
    } finally {
      spy.mockRestore();
    }
  });

  test('gives up on a slow email send and reports a timeout', async () => {
    process.env.CHAPEL_WELCOME_TIMEOUT_MS = '50';
    emailService.sendChapelPresidentWelcomeEmail.mockReturnValue(new Promise(() => {}));
    const spy = jest.spyOn(console, 'warn').mockImplementation(() => {});
    try {
      const fake = fakeAdmin();
      const res = await request(appWith(fake))
        .post('/api/admin/users')
        .send({ ...base, role: 'chapel_president', assignedBarangays: ['Poblacion'] });
      expect(res.status).toBe(200);
      expect(res.body.welcomeEmail).toEqual({ sent: false, transport: 'timeout' });
      expect(fake.writes['users/new1']).not.toHaveProperty('welcome_email_sent_at');
      expect(spy).toHaveBeenCalled();
    } finally {
      spy.mockRestore();
      delete process.env.CHAPEL_WELCOME_TIMEOUT_MS;
    }
  });

  test('reports sent when the email went out but recording it failed', async () => {
    const spy = jest.spyOn(console, 'error').mockImplementation(() => {});
    try {
      const fake = fakeAdmin({ failMergeWrite: true });
      const res = await request(appWith(fake))
        .post('/api/admin/users')
        .send({ ...base, role: 'chapel_president', assignedBarangays: ['Poblacion'] });
      expect(res.status).toBe(200);
      expect(res.body.welcomeEmail).toEqual({ sent: true, transport: 'smtp' });
      expect(spy).toHaveBeenCalled();
    } finally {
      spy.mockRestore();
    }
  });

  test('does not record the email when no transport sent it', async () => {
    emailService.sendChapelPresidentWelcomeEmail.mockResolvedValue({ sent: false, transport: 'none' });
    const fake = fakeAdmin();
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'chapel_president', assignedBarangays: ['Poblacion'] });
    expect(res.status).toBe(200);
    expect(res.body.welcomeEmail).toEqual({ sent: false, transport: 'none' });
    expect(fake.writes['users/new1']).not.toHaveProperty('welcome_email_sent_at');
  });

  test('other roles get no welcome email and no welcomeEmail key', async () => {
    const fake = fakeAdmin();
    const res = await request(appWith(fake))
      .post('/api/admin/users')
      .send({ ...base, role: 'staff' });
    expect(res.status).toBe(200);
    expect(emailService.sendChapelPresidentWelcomeEmail).not.toHaveBeenCalled();
    expect(res.body).not.toHaveProperty('welcomeEmail');
  });
});
